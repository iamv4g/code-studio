import './browserStandIns.js';
import { Event } from '../../upstream/src/vs/base/common/event.js';
import { NavigationCommandRevealType } from '../../upstream/src/vs/editor/browser/coreCommands.js';
import { ViewController } from '../../upstream/src/vs/editor/browser/view/viewController.js';
import { ViewUserInputEvents } from '../../upstream/src/vs/editor/browser/view/viewUserInputEvents.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { EncodedTokenizationResult, ITokenizationSupport, TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { NullState } from '../../upstream/src/vs/editor/common/languages/nullTokenize.js';
import { ViewEventHandler } from '../../upstream/src/vs/editor/common/viewEventHandler.js';
import { ViewCursorStateChangedEvent, ViewRevealRangeRequestEvent } from '../../upstream/src/vs/editor/common/viewEvents.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { IThemeService } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { describeSelection, describeState } from './cursors.js';
import { computeOptions, createConfigurations, createModel } from './cursorSetup.js';

interface Click {
	position: [number, number];
	mouseColumn: number;
	reveals: boolean;
	startedOnLineNumbers: boolean;
	inSelectionMode: boolean;
	mouseDownCount: number;
	altKey: boolean;
	ctrlKey: boolean;
	metaKey: boolean;
	shiftKey: boolean;
	middleButton: boolean;
	onInjectedText: boolean;
}

interface Input {
	text: string;
	settings: Record<string, unknown>;
	/** A click, or the selection that the keyboard sets. */
	steps: (Click | [number, number, number, number])[];
}

/** A text between two of the same quotes is a string, with the quotes. */
const tokenizer: ITokenizationSupport = {
	getInitialState: () => NullState,
	tokenize: undefined!,
	tokenizeEncoded: (line, _, state) => {
		const tokens = [0, 0];
		for (const { index, 0: { length } } of line.matchAll(/(["'`]).*?(\1|$)/g)) {
			tokens.push(index, 2 << 8, index + length, 0);
		}
		return new EncodedTokenizationResult(new Uint32Array(tokens), [], state);
	},
};

class Log extends ViewEventHandler {
	entries: unknown[] = [];

	override onCursorStateChanged(event: ViewCursorStateChangedEvent): boolean {
		this.entries.push(['cursors', event.modelSelections.map(describeSelection), event.reason]);
		return false;
	}

	override onRevealRangeRequest(event: ViewRevealRangeRequestEvent): boolean {
		this.entries.push(['reveal', event.source ?? 'keyboard', event.minimalReveal, event.revealHorizontal, event.verticalType]);
		return false;
	}
}

// A single quote is both ends of the string for upstream, which then selects it backwards; see port/notes/view.md.
const statics = ViewController as unknown as { _trySelectStringContent(...args: unknown[]): Selection | undefined };
const trySelectStringContent = statics._trySelectStringContent;
statics._trySelectStringContent = (...args) => {
	const selection = trySelectStringContent(...args);
	return selection && selection.selectionStartColumn > selection.positionColumn ? undefined : selection;
};

export function viewController(input: Input): unknown {
	const registration = TokenizationRegistry.register('plaintext', tokenizer);
	const configurations = createConfigurations({ brackets: [['{', '}'], ['(', ')']] });
	const model = createModel(input.text, configurations);
	const configuration = {
		options: computeOptions(input.settings), onDidChange: Event.None, onDidChangeFast: Event.None, setModelLineCount() { }, setViewLineCount() { },
	} as unknown as IEditorConfiguration;
	const factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
	const viewModel = new ViewModel(
		1, configuration, model, factory, factory, () => { throw new Error('No animation'); }, configurations,
		{ onDidColorThemeChange: Event.None } as unknown as IThemeService, { setVisibleLines() { } }, { batchChanges: callback => callback() },
	);
	const log = new Log();
	viewModel.addViewEventHandler(log);
	const controller = new ViewController(configuration, viewModel, new ViewUserInputEvents(viewModel.coordinatesConverter), undefined!);
	try {
		return input.steps.map(step => {
			log.entries = [];
			if (Array.isArray(step)) {
				controller.setSelection(new Selection(...step));
			} else {
				const { position: [line, column], reveals, ...data } = step;
				controller.dispatchMouse({
					...data, leftButton: !data.middleButton,
					position: new Position(1 + line % viewModel.getLineCount(), column),
					revealType: reveals ? NavigationCommandRevealType.Minimal : NavigationCommandRevealType.None,
				});
			}
			const columns = viewModel.getCursorColumnSelectData();
			return [
				log.entries,
				viewModel.getCursorStates().map(state => [describeState(state.modelState), describeState(state.viewState)]),
				viewModel.getLastAddedCursorIndex(),
				[columns.isReal, columns.fromViewLineNumber, columns.fromViewVisualColumn, columns.toViewLineNumber, columns.toViewVisualColumn],
			];
		});
	} finally {
		viewModel.dispose();
		log.dispose();
		model.dispose();
		registration.dispose();
	}
}
