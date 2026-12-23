import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { DefaultEndOfLine, ValidAnnotatedEditOperation } from '../../upstream/src/vs/editor/common/model.js';
import { PieceTreeTextBuffer } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.js';
import { PieceTreeTextBufferBuilder } from '../../upstream/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js';
import { check, measure } from './measure.js';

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

	const edit = (buffer: PieceTreeTextBuffer, range: Range, text: string) => {
		const result = buffer.applyEdits([new ValidAnnotatedEditOperation(null, range, text, false, false, false)], false, true);
		add(result.changes[0].rangeOffset);
	};

	const scattered = () => {
		const buffer = create();
		let random = 1;
		for (let i = 0; i < count; i++) {
			random = random * 48271 % 2147483647;
			const line = 1 + random % lines;
			edit(buffer, new Range(line, 3, line, i % 2 === 0 ? 3 : 8), i % 2 === 0 ? 'abcde' : '');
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
			edit(buffer, new Range(middle, i, middle, i), 'x');
		}
	});
	measure(`${lines} lines: type and read the line`, 100, () => {
		const buffer = create();
		for (let i = 1; i <= 100; i++) {
			edit(buffer, new Range(middle, i, middle, i), 'x');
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
			const content = buffer.getLineContent(line);
			let hash = 0;
			for (let i = 0; i < content.length; i++) {
				hash = (hash + content.charCodeAt(i)) & 0xffff;
			}
			add(hash);
		}
	});
	measure(`${lines} lines: read scattered lines`, count, () => {
		let random = 1;
		for (let i = 0; i < count; i++) {
			random = random * 48271 % 2147483647;
			add(buffer.getLineContent(1 + random % lines).length);
		}
	});
	measure(`${lines} lines: offset to position and back`, count, () => {
		let random = 1;
		for (let i = 0; i < count; i++) {
			random = random * 48271 % 2147483647;
			const position = buffer.getPositionAt(random % buffer.getLength());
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

measureFile(100);
measureFile(100000);
