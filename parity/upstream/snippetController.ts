import './browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { IActiveCodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { SnippetController2 } from '../../upstream/src/vs/editor/contrib/snippet/browser/snippetController2.js';
import { createCodeEditorServices, instantiateTestCodeEditor, TestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { ServiceCollection } from '../../upstream/src/vs/platform/instantiation/common/serviceCollection.js';
import { IContextKeyService } from '../../upstream/src/vs/platform/contextkey/common/contextkey.js';
import { MockContextKeyService } from '../../upstream/src/vs/platform/keybinding/test/common/mockKeybindingService.js';
import { ILabelService } from '../../upstream/src/vs/platform/label/common/label.js';
import { ILogService, NullLogService } from '../../upstream/src/vs/platform/log/common/log.js';
import { IWorkspaceContextService } from '../../upstream/src/vs/platform/workspace/common/workspace.js';
import { followBeforeTelling } from './editsWithinEdits.js';
import './snippetSession.js';
import { endQuietly } from './textModel.js';
import { correct } from './viewModel.js';

interface Input {
	text: string;
	steps: [string, any?, any?][];
}

const controllerType = SnippetController2.prototype as any;

/** Upstream shows the options of a choice in a list, for which there is no widget here. */
controllerType._handleChoice = function () {
	const choice = this._session?.activeChoice?.choice;
	this._currentChoice = choice;
	this._inSnippetChoice.set(!!choice);
};

/** While the text is transformed the cursors are not yet where they belong. Upstream can end the snippet then. */
const updateState = controllerType._updateState;
controllerType._updateState = function () {
	if (!this._isMoving) {
		updateState.call(this);
	}
};
for (const name of ['next', 'prev']) {
	const move = controllerType[name];
	controllerType[name] = function () {
		const session = this._session;
		if (session) {
			this._isMoving = true;
			session[name]();
			this._isMoving = false;
			this._updateState();
		}
	};
}

/** Nobody tells upstream that the snippet is undone when the cursors stay where they are, as before an empty first placeholder. */
const doInsert = controllerType._doInsert;
controllerType._doInsert = function (template: unknown, options: unknown) {
	doInsert.call(this, template, options);
	if (this._session) {
		const text = this._editor.getModel();
		this._snippetListener.add(text.onDidChangeContent(() => {
			if (this._session && this._modelVersionId === text.getAlternativeVersionId()) {
				this.cancel();
			}
		}));
	}
};

export function snippetController(input: Input): unknown {
	const store = new DisposableStore();
	const keys = store.add(new MockContextKeyService());
	const services = createCodeEditorServices(store, new ServiceCollection(
		[ILabelService, { getUriLabel: (uri: URI) => uri.fsPath } as any],
		[IWorkspaceContextService, { getWorkspace: () => ({ id: '', folders: [] }) } as any],
		[ILogService, new NullLogService()],
		[IContextKeyService, keys],
	));
	const text = store.add(instantiateTextModel(services, input.text, null, {
		bracketColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
	}, URI.file('/foo/bar.baz.txt')));
	endQuietly(text);
	followBeforeTelling(text);
	const editor = store.add(instantiateTestCodeEditor(services, text, {})) as unknown as TestCodeEditor & IActiveCodeEditor;
	correct(editor.getViewModel()! as any);
	const controller = store.add(services.createInstance(SnippetController2, editor));
	try {
		return input.steps.map(([name, first, second]) => {
			switch (name) {
				case 'select': editor.setSelections((first as [number, number, number, number][]).map(selection => new Selection(...selection))); break;
				case 'type': editor.trigger('keyboard', 'type', { text: first }); break;
				case 'cut': editor.trigger('keyboard', 'cut', {}); break;
				case 'undo': text.undo(); break;
				case 'redo': text.redo(); break;
				case 'setValue': text.setValue(first); break;
				case 'insert': controller.insert(first, second); break;
				case 'apply': controller.apply(first.map(([line, template]: [number, string]) => ({ range: text.validateRange(new Range(line, 2, line, 2)), template })), second); break;
				case 'next': if (SnippetController2.HasNextTabstop.getValue(keys)) { controller.next(); } break;
				case 'previous': if (SnippetController2.HasPrevTabstop.getValue(keys)) { controller.prev(); } break;
				case 'leave': if (controller.isInSnippet()) { controller.cancel(true); } break;
				case 'accept': if (controller.isInSnippet()) { controller.finish(); } break;
			}
			return [
				text.getValue(),
				editor.getSelections()!.map(String),
				text.getAllDecorations().filter(({ options }) => options.className?.endsWith('snippet-placeholder')).length,
				controller.isInSnippet(), controller.isInSnippetObservable.get(),
				!!SnippetController2.HasNextTabstop.getValue(keys), !!SnippetController2.HasPrevTabstop.getValue(keys), !!SnippetController2.InSnippetChoice.getValue(keys),
				String((controller.isInSnippet() && controller.getSessionEnclosingRange()) || null),
			];
		});
	} finally {
		store.dispose();
	}
}
