import './browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { PartialCursorState } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import '../../upstream/src/vs/editor/contrib/multicursor/browser/multicursor.js';
import { createCodeEditorServices, instantiateTestCodeEditor, TestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { followBeforeTelling } from './editsWithinEdits.js';
import { endQuietly } from './textModel.js';
import { correct } from './viewModel.js';

interface Input {
	text: string;
	settings: Record<string, unknown>;
	steps: [string, any?, any?][];
}

const above = 'editor.action.insertCursorAbove';
const below = 'editor.action.insertCursorBelow';

export function addCursors(input: Input): unknown {
	const store = new DisposableStore();
	const services = createCodeEditorServices(store);
	const text = store.add(instantiateTextModel(services, input.text, null, {
		bracketColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
	}));
	endQuietly(text);
	followBeforeTelling(text);
	const editor = store.add(instantiateTestCodeEditor(services, text, input.settings)) as unknown as TestCodeEditor;
	const viewModel = editor.getViewModel()! as any;
	correct(viewModel);
	const actions = new Map([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action]));
	const run = (id: string, args: any) => {
		const { multiCursorLimit, multiCursorMergeOverlapping } = viewModel.cursorConfig;
		const { setCursorStates } = viewModel;
		if ((id === above || id === below) && multiCursorMergeOverlapping) {
			// Upstream counts a cursor twice that is added where one is, and leaves out as many others.
			viewModel.setCursorStates = (source: string, reason: number, states: PartialCursorState[]) => {
				const places = states.map(({ modelState, viewState }) => String((args?.logicalLine === false ? viewState : modelState)!.selection));
				setCursorStates.call(viewModel, source, reason, states.length > multiCursorLimit ? states.filter((_, i) => places.indexOf(places[i]) === i) : states);
			};
		}
		services.invokeFunction(accessor => actions.get(id)!.run(accessor, editor as any, args ?? {}));
		viewModel.setCursorStates = setCursorStates;
	};
	try {
		return input.steps.map(([name, first, second]) => {
			switch (name) {
				case 'select': editor.setSelections((first as [number, number, number, number][]).map(selection => new Selection(...selection))); break;
				case 'type': editor.trigger('keyboard', 'type', { text: first }); break;
				case 'undo': text.undo(); break;
				case 'run': run(first, second); break;
			}
			return [
				...viewModel.getCursorStates().map(({ modelState, viewState }: any) => `${modelState.selection} ${modelState.leftoverVisibleColumns} ${viewState.selection} ${viewState.leftoverVisibleColumns}`),
				viewModel.getLastAddedCursorIndex(),
				text.getValue(),
			];
		});
	} finally {
		store.dispose();
	}
}
