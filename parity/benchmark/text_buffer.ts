import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { DefaultEndOfLine, ValidAnnotatedEditOperation } from '../../upstream/src/vs/editor/common/model.js';
import { PieceTreeTextBuffer } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { check, keep, measure } from './measure.js';

function measureTyping(characters: number): void {
	let sum = 0;
	measure(`type ${characters} characters and read`, characters, () => {
		const builder = new PieceTreeTextBufferBuilder();
		builder.acceptChunk('');
		const buffer = builder.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
		let line = 1;
		let column = 1;
		for (let i = 1; i <= characters; i++) {
			const isLineEnd = i % 50 === 0;
			edit(buffer, new Range(line, column, line, column), isLineEnd ? '\n' : 'x');
			if (isLineEnd) {
				line++;
				column = 1;
			} else {
				column++;
			}
			sum = (sum + buffer.getLineContent(line).length) % 1000003;
		}
	});
	keep(sum);
}

/** Returns the offset of the edit. */
function edit(buffer: PieceTreeTextBuffer, range: Range, text: string): number {
	return buffer.applyEdits([new ValidAnnotatedEditOperation(null, range, text, false, false, false)], false, true).changes[0].rangeOffset;
}

function measureFile(lines: number): void {
	const count = 1000;
	const text = Array.from({ length: lines }, (_, i) => `${' '.repeat(i % 5 * 2)}const value${i} = compute(${i * 7919 % 10007}, "text");`).join('\n');
	const size = 65536;
	const chunks: string[] = [];
	for (let i = 0; i < text.length; i += size) {
		chunks.push(text.substring(i, i + size));
	}
	const read = () => {
		const builder = new PieceTreeTextBufferBuilder();
		chunks.forEach(chunk => builder.acceptChunk(chunk));
		return builder.finish();
	};
	const factory = read();
	const create = (from = factory) => from.create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
	let sum = 0;
	const add = (value: number) => { sum = (sum + value) % 1000003; };

	let random = 1;
	const randoms = Array.from({ length: 2 * count }, () => random = random * 48271 % 2147483647);
	const editedLines = randoms.slice(0, count).map(random => 1 + random % lines);
	const randomLines = randoms.slice(count).map(random => 1 + random % lines);
	const randomOffsets = randoms.slice(count).map(random => random % text.length);

	const addCharacters = (text: string) => {
		let hash = 0;
		for (let i = 0; i < text.length; i++) {
			hash = (hash + text.charCodeAt(i)) & 0xffff;
		}
		add(hash);
	};

	const scattered = () => {
		const buffer = create();
		for (let i = 0; i < count; i++) {
			const line = editedLines[i];
			add(edit(buffer, new Range(line, 3, line, i % 2 === 0 ? 3 : 8), i % 2 === 0 ? 'abcde' : ''));
		}
		return buffer;
	};

	const middle = lines / 2;
	measure(`${lines} lines: open, for each line`, lines, () => {
		add(create(read()).getLineCount());
	});
	measure(`${lines} lines: type in one place`, count, () => {
		const buffer = create();
		for (let i = 1; i <= count; i++) {
			add(edit(buffer, new Range(middle, i, middle, i), 'x'));
		}
	});
	measure(`${lines} lines: type and read the line`, 100, () => {
		const buffer = create();
		for (let i = 1; i <= 100; i++) {
			add(edit(buffer, new Range(middle, i, middle, i), 'x'));
			add(buffer.getLineContent(middle).charCodeAt(i));
		}
	});
	measure(`${lines} lines: edit in scattered places`, count, () => { scattered(); });
	const buffer = scattered();
	measure(`${lines} lines: read all lines`, lines, () => {
		for (let line = 1; line <= lines; line++) {
			add(buffer.getLineContent(line).length);
		}
	});
	measure(`${lines} lines: read all characters`, lines, () => {
		for (let line = 1; line <= lines; line++) {
			addCharacters(buffer.getLineContent(line));
		}
	});
	measure(`${lines} lines: read scattered lines`, count, () => {
		for (const line of randomLines) {
			add(buffer.getLineContent(line).length);
		}
	});
	measure(`${lines} lines: read the edited lines`, count, () => {
		for (const line of editedLines) {
			add(buffer.getLineContent(line).length);
		}
	});
	measure(`${lines} lines: read scattered characters`, count, () => {
		for (const line of randomLines) {
			addCharacters(buffer.getLineContent(line));
		}
	});
	measure(`${lines} lines: offset to position and back`, count, () => {
		for (const offset of randomOffsets) {
			const position = buffer.getPositionAt(offset);
			add(buffer.getOffsetAt(position.lineNumber, position.column));
		}
	});

	sum = 0;
	const last = scattered();
	for (let line = 1; line <= lines; line++) {
		add(last.getLineContent(line).length * line);
	}
	check(`${lines} lines`, `${sum} ${last.getLength()}`);
}

measureTyping(100000);
measureFile(100);
measureFile(100000);
