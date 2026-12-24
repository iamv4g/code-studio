import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { USUAL_WORD_SEPARATORS } from '../../upstream/src/vs/editor/common/core/wordHelper.js';
import { DefaultEndOfLine, SearchData } from '../../upstream/src/vs/editor/common/model.js';
import { PieceTreeTextBuffer } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { SearchParams } from '../../upstream/src/vs/editor/common/model/textModelSearch.js';
import { check, measure } from './measure.js';

function measureText(lines: number, pieces: string, edits: number): void {
	const text = Array.from({ length: lines }, (_, i) => `${' '.repeat(i % 5 * 2)}const value${i} = compute(${i * 7919 % 10007}, "text");`).join('\n');
	const builder = new PieceTreeTextBufferBuilder();
	builder.acceptChunk(text);
	const tree = (builder.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer).getPieceTree();
	let random = 1;
	const below = (max: number) => (random = random * 48271 % 2147483647) % max;
	for (let i = 0; i < edits; i++) {
		tree.insert(tree.getOffsetAt(1 + below(lines), 3), 'abcde');
	}

	const count = 100;
	const end = tree.getPositionAt(tree.getLength());
	const ranges = Array.from({ length: count }, () => Range.fromPositions(new Position(1 + below(lines), 2), end));
	const all = Range.fromPositions(new Position(1, 1), end);
	let sum = 0;

	const find = (range: Range, searchData: SearchData, limit: number) => {
		for (const match of tree.findMatchesLineByLine(range, searchData, false, limit)) {
			sum = (sum + match.range.startLineNumber + match.range.endColumn) % 1000003;
		}
	};
	const dataFor = (search: string, isRegex: boolean, matchCase: boolean, wholeWord: boolean) =>
		new SearchParams(search, isRegex, matchCase, wholeWord ? USUAL_WORD_SEPARATORS : null).parseSearchRequest()!;

	const searches: [string, SearchData][] = [
		['a text', dataFor('compute(', false, true, false)],
		['a text without its case', dataFor('COMPUTE(', false, false, false)],
		['a whole word', dataFor('compute', false, true, true)],
		['an expression', dataFor('compute\\(\\d', true, true, false)],
	];
	for (const [name, searchData] of searches) {
		measure(`${lines} lines, ${pieces}: next match of ${name}`, count, () => {
			for (const range of ranges) {
				find(range, searchData, 1);
			}
		});
	}
	const fromLine2 = Range.fromPositions(new Position(2, 1), end);
	const searchesForAll: [string, string, Range][] = [
		['a text', 'compute(', all],
		['a rare text', 'value77 ', all],
		['a text that is not there', 'nowhere', all],
		['a text from line 2', 'compute(', fromLine2],
		['a text that is not there from line 2', 'nowhere', fromLine2],
	];
	for (const [name, search, range] of searchesForAll) {
		const searchData = dataFor(search, false, true, false);
		measure(`${lines} lines, ${pieces}: all matches of ${name}, for each line`, lines, () => {
			find(range, searchData, 2 ** 30);
		});
	}

	sum = 0;
	for (const range of ranges) {
		find(range, dataFor('compute', false, true, true), 3);
	}
	find(all, dataFor('COMPUTE(', false, false, false), 2 ** 30);
	check(`${lines} lines, ${pieces}`, `${sum} ${tree.getLength()}`);
}

for (const lines of [100, 10000, 100000]) {
	measureText(lines, 'one piece', 0);
	measureText(lines, 'many pieces', 1000);
}
