import './browserStandIns.js';
import { DisposableStore, MutableDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { IActiveCodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { IModelContentChangedEvent } from '../../upstream/src/vs/editor/common/textModelEvents.js';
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

/** While the text is transformed, or an undo is not complete, the cursors are not yet where they belong. Upstream can end the snippet then. */
const updateState = controllerType._updateState;
controllerType._updateState = function () {
	const text = this._editor.getModel();
	if (!this._isMoving && !text?._isUndoing && !text?._isRedoing) {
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

/**
 * Nobody tells upstream that the snippet is undone when the cursors stay where they are, as before an empty first placeholder.
 * It goes on in it, and after a redo too, but its places are then no longer where the placeholders are.
 */
function endWhenUndone(controller: any): void {
	const text = controller._editor.getModel();
	controller._snippetListener.add(text.onDidChangeContent((event: IModelContentChangedEvent) => {
		const session = controller._session;
		if (session && controller._modelVersionId === text.getAlternativeVersionId()) {
			const versionBefore = controller._modelVersionId;
			controller.cancel();
			controller._resting.value = text.onDidChangeContent((event: IModelContentChangedEvent) => {
				if (event.isRedoing && session._versionInserted === text.getAlternativeVersionId()) {
					controller._resting.clear();
					controller._session = session;
					session.restore();
					controller._snippetListener.add(controller._editor.onDidChangeModelContent((e: IModelContentChangedEvent) => e.isFlush && controller.cancel()));
					controller._snippetListener.add(controller._editor.onDidChangeCursorSelection(() => controller._updateState()));
					controller._modelVersionId = versionBefore;
					endWhenUndone(controller);
					controller._updateState();
				} else if (!event.isUndoing && !event.isRedoing) {
					controller._resting.clear();
				}
			});
		} else if (session && (event.isUndoing || event.isRedoing)) {
			controller._updateState();
		}
	}));
}
const doInsert = controllerType._doInsert;
const cancel = controllerType.cancel;
controllerType.cancel = function (...args: unknown[]) {
	this._resting?.clear();
	cancel.apply(this, args);
};
controllerType._doInsert = function (template: unknown, options: unknown) {
	this._resting ??= new MutableDisposable();
	this._resting.clear();
	doInsert.call(this, template, options);
	if (this._session) {
		endWhenUndone(this);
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
				case 'leave': if (controller.isInSnippet() || (controller as any)._resting?.value) { controller.cancel(true); } break;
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
