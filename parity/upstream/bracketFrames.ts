import './browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { OverviewRulerLane } from '../../upstream/src/vs/editor/common/model.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { BracketMatchingController } from '../../upstream/src/vs/editor/contrib/bracketMatching/browser/bracketMatching.js';
import { createCodeEditorServices, instantiateTestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';

interface Input {
	texts: string[];
	options: Record<string, unknown>;
	steps: [string, any?, any?][];
}

/** Upstream's own controller in an editor, asked after each step for the frames that it shows when the pause is over. */
export function bracketFrames(input: Input): unknown {
	const store = new DisposableStore();
	const services = createCodeEditorServices(store);
	store.add(services.get(ILanguageService).registerLanguage({ id: 'brackets' }));
	store.add(services.get(ILanguageConfigurationService).register('brackets', { brackets: [['(', ')'], ['{', '}'], ['begin', 'end']] }));
	const texts = input.texts.map(text => store.add(instantiateTextModel(services, text, 'brackets')));
	const editor = store.add(instantiateTestCodeEditor(services, texts[0], { ...input.options, hasTextFocus: false }));
	let hasFocus = true;
	editor.hasWidgetFocus = () => hasFocus;
	const controller = editor.registerAndInstantiateContribution(BracketMatchingController.ID, BracketMatchingController);
	try {
		return input.steps.map(([name, first, second]) => {
			switch (name) {
				case 'select':
					editor.setSelections((first as [number, number, number, number][]).map(selection => new Selection(...selection)));
					break;
				case 'edit':
					editor.executeEdits('test', [{ range: new Range(...first as [number, number, number, number]), text: second }]);
					break;
				case 'undo':
					editor.getModel()!.undo();
					break;
				case 'options':
					editor.updateOptions(first);
					break;
				case 'focus':
					hasFocus = first;
					break;
				case 'text':
					editor.setModel(texts[first]);
					break;
			}
			controller['_updateBrackets']();
			// The port has one frame for a bracket that several cursors ask for.
			const frames = new Map<string, boolean>();
			for (const { range, options } of editor.getModel()!.getAllDecorations(undefined)) {
				if (options.className === 'bracket-match') {
					frames.set(String(range), options.overviewRuler?.position === OverviewRulerLane.Center || !!frames.get(String(range)));
				}
			}
			return [...frames].map(([range, isAtCursor]) => `${range} ${isAtCursor}`).sort();
		});
	} finally {
		store.dispose();
	}
}
