import { Event } from '../../upstream/src/vs/base/common/event.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { WrappingIndent } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { ModelDecorationOptions } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { HorizontalGuidesState } from '../../upstream/src/vs/editor/common/textModelGuides.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { ViewModelDecorations } from '../../upstream/src/vs/editor/common/viewModel/viewModelDecorations.js';
import { ViewModelLinesFromProjectedModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelLines.js';
import { computeOptions, createConfigurations, createModel, EditorOption, EditorOptions } from '../upstream/cursorSetup.js';
import { check, isWanted, keep, measure } from './measure.js';

const code = 'if (isVisible && !element.hidden) { return element.getBoundingClientRect().width + padding; }';
const vietnamese = '// Tính tổng số lượng dòng có thể nhìn thấy, trừ các dòng đã được gập lại, rồi làm tròn kết quả.';

for (const [name, count, line, column] of [
	['100 lines', 100, code, -1],
	['100000 lines', 100000, code, -1],
	['100 wrapped lines', 100, code, 60],
	['100000 wrapped lines', 100000, code, 60],
	['10000 wrapped lines in Vietnamese', 10000, vietnamese, 60],
] as const) {
	if (isWanted(name)) {
		measureLines(name, count, line, column);
	}
}

function measureLines(name: string, count: number, line: string, column: number): void {
	const model = createModel(
		Array.from({ length: count }, (_, i) => '  '.repeat(i % 5) + line).join('\n'),
		createConfigurations({ brackets: [['{', '}'], ['(', ')']] }),
	);
	const factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
	const options = computeOptions({});
	const fontInfo = options.get(EditorOption.fontInfo);
	const create = () => new ViewModelLinesFromProjectedModel(1, model, factory, factory, fontInfo, 4, 'simple', column, WrappingIndent.Same, 'normal', false, false);
	const wrapAt = (column: number) => lines.setWrappingSettings(fontInfo, 'simple', column, WrappingIndent.Same, 'normal', false);
	const lines = create();
	const converter = lines.createCoordinatesConverter();
	let sum = 0;
	const run = (part: string, operations: number, body: (i: number) => number) => {
		check(`${name}: ${part}`, body(0));
		measure(`${name}: ${part}`, operations, i => { sum += body(i); });
	};

	run('open', 1, () => create().getViewLineCount());
	if (column !== -1) {
		run('another width', 1, i => {
			wrapAt(column - 1 - i % 2);
			wrapAt(column);
			return lines.getViewLineCount();
		});
	}

	const middle = Math.floor(count / 2);
	let version = model.getVersionId();
	run('a letter', 1, () => {
		const computer = lines.createLineBreaksComputer();
		computer.addRequest(middle, null);
		lines.onModelLineChanged(++version, middle, computer.finalize()[0]);
		lines.acceptVersionId(version);
		return converter.convertModelPositionToViewPosition(new Position(middle, 7)).lineNumber;
	});
	run('a new line and back', 1, () => {
		const computer = lines.createLineBreaksComputer();
		computer.addRequest(middle, null);
		lines.onModelLinesInserted(++version, middle, middle, computer.finalize());
		lines.acceptVersionId(version);
		const result = lines.getViewLineCount();
		lines.onModelLinesDeleted(++version, middle, middle);
		lines.acceptVersionId(version);
		return result + lines.getViewLineCount();
	});

	const startOf = (i: number) => 1 + i * 7919 % (lines.getViewLineCount() - 49);
	const needed = new Array(50).fill(true);
	run('the data of 50 lines', 50, i => {
		const start = startOf(i);
		let result = 0;
		for (const line of lines.getViewLinesData(start, start + 49, needed)) {
			result += line!.maxColumn + line!.tokens.getCount();
		}
		return result;
	});
	run('the guides of 50 lines', 50, i => {
		const start = startOf(i);
		return lines.getViewLinesBracketGuides(start, start + 49, new Position(start, 1), {
			includeInactive: true, horizontalGuides: HorizontalGuidesState.EnabledForActive, highlightActive: true,
		}).length + lines.getViewLinesIndentGuides(start, start + 49).length;
	});
	run('100 places there and back', 100, i => {
		let result = 0;
		for (let j = 0; j < 100; j++) {
			const view = converter.convertModelPositionToViewPosition(new Position(1 + (i + j) * 7919 % count, 1 + j % 90));
			result += view.lineNumber + converter.convertViewPositionToModelPosition(view).column;
		}
		return result;
	});

	const folds: Range[] = [];
	for (let line = 5; line + 3 < count; line += Math.max(10, Math.floor(count / 2000))) {
		folds.push(new Range(line, 1, line + 2, 1));
	}
	for (const [part, ranges] of [['fold and unfold', [new Range(5, 1, 7, 1)]], ['fold and unfold many', folds]] as const) {
		run(part, 1, () => {
			lines.setHiddenAreas([...ranges]);
			const result = lines.getViewLineCount();
			lines.setHiddenAreas([]);
			return result;
		});
	}
	lines.setHiddenAreas(folds);
	run('the same folds again', 1, () => lines.setHiddenAreas([...folds]) ? 1 : lines.getViewLineCount());
	lines.setHiddenAreas([]);

	for (const density of [0, 1, 2, 20]) {
		const ids = model.deltaDecorations([], Array.from({ length: Math.min(count, 5000) * density }, (_, index) => {
			const line = 1 + Math.floor(index / density);
			const i = index % density;
			return {
				range: new Range(line, 3 + i, line, 10 + i * 2),
				options: ModelDecorationOptions.createDynamic({ description: 'test', inlineClassName: i % 2 === 0 ? 'inline' : null, className: 'other' }),
			};
		}));
		const configuration = { options, onDidChange: Event.None } as unknown as IEditorConfiguration;
		const decorations = new ViewModelDecorations(1, model, configuration, lines, converter);
		const read = (start: number) => decorations.getDecorationsViewportData(new Range(start, 1, start + 49, 1)).decorations.length;
		const limit = Math.min(lines.getViewLineCount(), 5000) - 50;
		const part = `decorations of 50 lines, ${density} in each: `;
		// The view goes down line by line.
		run(`${part}scroll`, 1, i => read(1 + i % limit));
		run(`${part}after an edit`, 1, i => {
			decorations.reset();
			return read(1 + i % limit);
		});
		model.deltaDecorations(ids, []);
	}
	keep(sum);
	lines.dispose();
	model.dispose();
}
