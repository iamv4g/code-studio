import { Event } from '../../upstream/src/vs/base/common/event.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { ViewEventHandler } from '../../upstream/src/vs/editor/common/viewEventHandler.js';
import { ViewEvent } from '../../upstream/src/vs/editor/common/viewEvents.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { IThemeService } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { computeOptions, createConfigurations, createModel, EditorOptions } from '../upstream/cursorSetup.js';
import { check, isWanted, keep, measure } from './measure.js';

const code = 'if (isVisible && !element.hidden) { return element.getBoundingClientRect().width + padding; }';
const vietnamese = '// Tính tổng số lượng dòng có thể nhìn thấy, trừ các dòng đã được gập lại, rồi làm tròn kết quả.';

for (const [name, count, line, wraps] of [
	['100 lines', 100, code, false],
	['100000 lines', 100000, code, false],
	['100000 wrapped lines', 100000, code, true],
	['10000 wrapped lines in Vietnamese', 10000, vietnamese, true],
] as const) {
	if (isWanted(name)) {
		measureViewModel(name, count, line, wraps);
	}
}

function measureViewModel(name: string, count: number, line: string, wraps: boolean): void {
	const languages = createConfigurations({ brackets: [['{', '}'], ['(', ')']] });
	const model = createModel(Array.from({ length: count }, (_, i) => '  '.repeat(i % 5) + line).join('\n'), languages);
	const factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
	// 50 lines high
	const configuration = {
		options: computeOptions(wraps ? { wordWrap: 'wordWrapColumn', wordWrapColumn: 60 } : {}, { height: 950 }),
		onDidChange: Event.None, onDidChangeFast: Event.None, setModelLineCount: () => { }, setViewLineCount: () => { },
	} as unknown as IEditorConfiguration;
	const attached = model.onBeforeAttached();
	const create = (editorId: number) => new ViewModel(
		editorId, configuration, model, factory, factory, () => { throw new Error('No animation'); }, languages,
		{ onDidColorThemeChange: Event.None } as unknown as IThemeService, attached, { batchChanges: callback => callback() },
	);
	let sum = 0;
	const run = (part: string, operations: number, body: (i: number) => number) => {
		check(`${name}: ${part}`, body(0));
		measure(`${name}: ${part}`, operations, i => { sum += body(i); });
	};

	run('open', 1, () => {
		const viewModel = create(2);
		const result = viewModel.getLineCount();
		viewModel.dispose();
		return result;
	});

	const viewModel = create(1);
	const view = new class extends ViewEventHandler {
		count = 0;

		override handleEvents(events: ViewEvent[]): void {
			this.count += events.length;
		}
	}();
	viewModel.addViewEventHandler(view);
	const layout = viewModel.viewLayout;

	const draw = (drawnUpTo = 0) => {
		const { startLineNumber: from, endLineNumber: to, centeredLineNumber } = layout.getLinesViewportData();
		viewModel.setViewport(from, to, centeredLineNumber);
		const range = new Range(from, 1, to, viewModel.getLineMaxColumn(to));
		let result = viewModel.getDecorationsInViewport(range).length;
		for (let line = Math.max(from, drawnUpTo + 1); line <= to; line++) {
			const { content, inlineDecorations } = viewModel.getViewportViewLineRenderingData(range, line);
			for (let i = 0; i < content.length; i++) {
				result += content.charCodeAt(i) & 1;
			}
			result += inlineDecorations.length;
		}
		return result;
	};
	const moveTo = (lines: number[]) => viewModel.setSelections('test', lines.map(line => new Selection(line, 9, line, 9)));

	const steps = layout.getContentHeight() - 950;
	run('scroll by a line and draw', 1, i => {
		const scrollTop = i * 19 % steps;
		layout.setScrollPosition({ scrollTop }, ScrollType.Immediate);
		return draw(Math.floor(scrollTop / 19) + 49);
	});
	run('scroll far and draw', 1, i => {
		layout.setScrollPosition({ scrollTop: i * 7919 * 19 % steps }, ScrollType.Immediate);
		return draw();
	});
	layout.setScrollPosition({ scrollTop: 0 }, ScrollType.Immediate);

	const folds: Range[] = [];
	for (let line = 5; line + 3 < count; line += count < 10000 ? 10 : Math.floor(count / 2000)) {
		folds.push(new Range(line, 1, line + 2, 1));
	}
	for (const [part, ranges] of [['fold and unfold', [new Range(5, 1, 7, 1)]], ['fold and unfold many', folds]] as const) {
		run(part, 1, () => {
			viewModel.setHiddenAreas([...ranges]);
			const result = viewModel.getLineCount();
			viewModel.setHiddenAreas([]);
			return result;
		});
	}
	// Folding does so after a pause that follows an edit of whole lines.
	viewModel.setHiddenAreas([...folds]);
	run('the same folds again', 1, () => {
		viewModel.setHiddenAreas([...folds]);
		return viewModel.getLineCount();
	});
	viewModel.setHiddenAreas([]);

	const middle = Math.floor(count / 2);
	for (const [part, lines] of [['', [middle]], [' at 50 cursors', Array.from({ length: 50 }, (_, i) => middle - 49 + i)]] as const) {
		moveTo([...lines]);
		run(`a letter and undo${part}`, 1, () => {
			model.pushStackElement();
			viewModel.type('x', 'keyboard');
			const result = viewModel.getSelections()[0].startColumn;
			model.undo();
			return result + viewModel.getLineCount();
		});
		run(`a new line and undo${part}`, 1, () => {
			model.pushStackElement();
			viewModel.type('\n', 'keyboard');
			const result = viewModel.getLineCount();
			model.undo();
			return result + viewModel.getLineCount();
		});
		run(`move${part}`, 1, i => {
			moveTo(lines.map(line => line + i % 2));
			return viewModel.getCursorStates()[0].viewState.position.lineNumber;
		});
	}
	keep(sum + view.count);
	viewModel.dispose();
	model.dispose();
}
