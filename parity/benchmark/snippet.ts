import '../upstream/browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { SnippetController2 } from '../../upstream/src/vs/editor/contrib/snippet/browser/snippetController2.js';
import { createCodeEditorServices, instantiateTestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { ServiceCollection } from '../../upstream/src/vs/platform/instantiation/common/serviceCollection.js';
import { ILabelService } from '../../upstream/src/vs/platform/label/common/label.js';
import { ILogService, NullLogService } from '../../upstream/src/vs/platform/log/common/log.js';
import { IWorkspaceContextService } from '../../upstream/src/vs/platform/workspace/common/workspace.js';
import { check, measure } from './measure.js';

const loop = 'for (var ${1:i} = 0; $1 < ${2:list}.length; $1++) {\n\t$0\n}';
for (const lines of [100, 100000]) {
	const store = new DisposableStore();
	const services = createCodeEditorServices(store, new ServiceCollection(
		[ILabelService, { getUriLabel: () => '' } as any],
		[IWorkspaceContextService, { getWorkspace: () => ({ id: '', folders: [] }) } as any],
		[ILogService, new NullLogService()],
	));
	const content = Array.from({ length: lines }, (_, i) => `    value${i} = compute(${i}, "text");`);
	const text = store.add(instantiateTextModel(services, content.join('\n'), null, { bracketColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false } }));
	const editor = store.add(instantiateTestCodeEditor(services, text)) as any;
	const controller = store.add(services.createInstance(SnippetController2, editor));
	const row = (name: string, run: () => void) => {
		measure(`${lines} lines: ${name}`, 1, run);
		check(`${lines} lines: ${name}`, text.getValueLength());
	};
	const placeCursors = (count: number) => editor.setSelections(Array.from({ length: count }, (_, i) => {
		const line = i * Math.floor(lines / count) + 1;
		return new Selection(line, 5, line, 5);
	}));
	const undoAll = () => {
		while (text.canUndo()) {
			text.undo();
		}
	};

	for (const cursors of [1, lines === 100 ? 100 : 1000]) {
		row(`insert at ${cursors} cursors, and undo`, () => {
			placeCursors(cursors);
			controller.insert(loop);
			text.undo();
		});
		row(`go through it at ${cursors} cursors`, () => {
			placeCursors(cursors);
			controller.insert(loop);
			controller.next();
			controller.prev();
			controller.next();
			controller.next();
			text.undo();
		});
		placeCursors(cursors);
		controller.insert(loop);
		row(`a letter in the placeholder at ${cursors} cursors, and undo`, () => {
			editor.trigger('keyboard', 'type', { text: 'x' });
			text.undo();
		});
		controller.cancel();
		undoAll();
	}

	const mirrors = Array.from({ length: 1000 }, () => '$1').join(' ');
	placeCursors(1);
	controller.insert(`${mirrors}$0`);
	row('a letter in 1000 mirrors in a line, and undo', () => {
		editor.trigger('keyboard', 'type', { text: 'x' });
		text.undo();
	});
	controller.cancel();
	undoAll();
	const transforms = Array.from({ length: 1000 }, () => '${1/(.*)/${1:/upcase}/}').join(' ');
	row('1000 transforms', () => {
		placeCursors(1);
		controller.insert(`\${1:name} ${transforms}$0`);
		controller.next();
		undoAll();
	});
	store.dispose();
}
