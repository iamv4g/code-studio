import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { WordCharacterClassifier } from '../../upstream/src/vs/editor/common/core/wordCharacterClassifier.js';
import { USUAL_WORD_SEPARATORS } from '../../upstream/src/vs/editor/common/core/wordHelper.js';
import { DefaultEndOfLine, ITextSnapshot, SearchData } from '../../upstream/src/vs/editor/common/model.js';
import { PieceTreeBase } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeBase.js';
import { PieceTreeTextBuffer } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { SENTINEL } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/rbTreeBase.js';

interface Input {
	chunks: [string, number][];
	bom: number;
	normalize: boolean;
	crlf: boolean;
	operations: [number, number, number, string, number, number][];
	pattern: number;
	wholeWord: boolean;
	capture: boolean;
	limit: number;
	range: [number, number];
}

const patterns: [RegExp, string | null][] = [
	[/a/g, null],
	[/ab/gu, 'ab'],
	[/b/gimu, null],
	[/\ba/giu, null],
	[/^a|b$/gmu, null],
	[/^a/g, null],
	[/(?<=a)b/gu, null],
	[/(?<!a)b/g, null],
	[/(?:)/gu, null],
	[/(?:)/g, null],
	[/a*/gu, null],
	[/(a)|(b)/gu, null],
	[/[^a]/gu, null],
	[/\W/g, null],
	[/\n/gu, null],
	[/./giu, null],
	[/(?<=a.b)a/gsu, null],
	[/(?<=(b|\n)a)[^]/g, null],
	[/(a|b)\1/giu, null],
	[/b.+a/gs, null],
];

function short(text: string): string {
	if (text.length <= 200) {
		return text;
	}
	let hash = 0;
	for (let i = 0; i < text.length; i++) {
		hash = (hash * 31 + text.charCodeAt(i)) & 0xffffff;
	}
	return `${text.length} ${hash}`;
}

/** `NaN`, which it gives before an empty piece, is -1 in the port. */
function charCode(code: number): number {
	return Number.isNaN(code) ? -1 : code;
}

function read(snapshot: ITextSnapshot): string {
	const parts: string[] = [];
	for (let part = snapshot.read(); part !== null; part = snapshot.read()) {
		parts.push(part);
	}
	return parts.map(short).join('|');
}

function describe(tree: PieceTreeBase): unknown[] {
	const nodes: string[] = [];
	tree.iterate(tree.root, node => {
		if (node !== SENTINEL) {
			const { bufferIndex, start, end, lineFeedCnt, length } = node.piece;
			nodes.push([node.color, node.size_left, node.lf_left, bufferIndex, start.line, start.column, end.line, end.column, lineFeedCnt, length].join(' '));
		}
		return true;
	});
	return [tree.getEOL(), tree.getLength(), tree.getLineCount(), nodes, short(tree.getLinesRawContent())];
}

function treeOf(text: string): PieceTreeBase {
	const builder = new PieceTreeTextBufferBuilder();
	builder.acceptChunk(text);
	return (builder.finish(false).create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer).getPieceTree();
}

export function pieceTree(input: Input): unknown {
	const builder = new PieceTreeTextBufferBuilder();
	if (input.bom === 1) {
		builder.acceptChunk('\ufeff');
	}
	for (const [i, [text, count]] of input.chunks.entries()) {
		builder.acceptChunk((input.bom === 2 && i === 0 ? '\ufeff' : '') + text.repeat(count));
	}
	const factory = builder.finish(input.normalize);
	const buffer = factory.create(input.crlf ? DefaultEndOfLine.CRLF : DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
	const tree = buffer.getPieceTree();
	const results: unknown[] = [
		buffer.getBOM(),
		buffer.mightContainRTL(),
		buffer.mightContainUnusualLineTerminators(),
		!buffer.mightContainNonBasicASCII(),
		factory.getFirstLineText(5),
		describe(tree),
	];

	let snapshot: ITextSnapshot | null = null;
	for (const [kind, place, length, text, count, pad] of input.operations) {
		const offset = place % (tree.getLength() + 1);
		const value = 'x'.repeat(pad) + text.repeat(count);
		if (kind === 0) {
			tree.setEOL(length % 2 === 0 ? '\n' : '\r\n');
			snapshot = null;
		} else if (kind === 1) {
			snapshot = tree.createSnapshot('');
		} else if (kind < 12) {
			tree.insert(offset, value, value.replace(/\r\n|\r|\n/g, tree.getEOL()) === value);
		} else {
			tree.delete(offset, Math.min(length, tree.getLength() - offset));
		}
		results.push([
			tree.getLength(),
			tree.getLineCount(),
			short(tree.getLineContent(1 + place % tree.getLineCount())),
			tree.getLength() === 0 ? 0 : tree.getNearestChunk(place % (tree.getLength() + 1)).length,
		]);
	}

	results.push(describe(tree), snapshot && read(snapshot), read(tree.createSnapshot('bom')));
	const length = tree.getLength();
	const content = tree.getLinesRawContent();
	results.push([
		...(length > 0 ? [tree.equal(treeOf(content))] : []),
		tree.equal(treeOf(content + 'a')),
		...(length > 0 ? [tree.equal(treeOf('b' + content.substring(1)))] : []),
	]);
	if (length > 200) {
		return results;
	}

	const [regex, simple] = patterns[input.pattern];
	const searchData = new SearchData(regex, input.wholeWord ? new WordCharacterClassifier(USUAL_WORD_SEPARATORS, []) : null, simple);
	const [first, second] = input.range.map(place => place % (length + 1)).sort((a, b) => a - b);
	const validPositionAt = (offset: number) => {
		const { lineNumber, column } = tree.getPositionAt(offset);
		return new Position(lineNumber, Math.min(column, tree.getLineContent(lineNumber).length + 1));
	};
	const range = Range.fromPositions(validPositionAt(first), validPositionAt(second));
	const findMatches = () => {
		try {
			return tree.findMatchesLineByLine(range, searchData, input.capture, input.limit).map(match => [`${match.range}`, match.matches && match.matches.map(text => text ?? null)]);
		} catch {
			return 'throws';
		}
	};
	const upTo = (count: number) => Array.from({ length: count }, (_, i) => i);
	results.push(
		findMatches(),
		`${range}`,
		tree.getValueInRange(range),
		tree.getValueInRange(range, '\n'),
		tree.getValueInRange(range, '\r\n'),
		upTo(length + 3).map(i => `${tree.getPositionAt(i)}`).join(''),
		upTo(length).map(i => charCode(tree.getCharCode(i))).join(' '),
		upTo(length + 1).map(i => length === 0 ? 0 : tree.getNearestChunk(i).length).join(' '),
		tree.getLinesContent(),
		upTo(tree.getLineCount()).map(i => [
			tree.getLineContent(i + 1),
			tree.getLineRawContent(i + 1),
			tree.getLineLength(i + 1),
			tree.getOffsetAt(i + 1, 1),
			tree.getOffsetAt(i + 1, 3),
			...(tree.getLineLength(i + 1) > 0 ? [charCode(tree.getLineCharCode(i + 1, 0))] : []),
		]),
	);
	return results;
}
