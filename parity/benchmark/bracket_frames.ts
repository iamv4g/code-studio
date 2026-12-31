import '../upstream/browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { BracketMatchingController } from '../../upstream/src/vs/editor/contrib/bracketMatching/browser/bracketMatching.js';
import { createCodeEditorServices, instantiateTestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { check, measure } from './measure.js';

const lines = 100000;
const depth = 25;
const store = new DisposableStore();
const services = createCodeEditorServices(store);
store.add(services.get(ILanguageService).registerLanguage({ id: 'brackets' }));
store.add(services.get(ILanguageConfigurationService).register('brackets', { brackets: [['(', ')'], ['{', '}']] }));
const content: string[] = [];
for (let i = 0; i < lines; i += 2 * depth) {
	for (let j = 0; j < depth; j++) {
		content.push(`${' '.repeat(j)}call${j}(a, {`);
	}
	for (let j = depth - 1; j >= 0; j--) {
		content.push(`${' '.repeat(j)}}, b);`);
	}
}
const text = store.add(instantiateTextModel(services, content.join('\n'), 'brackets'));
const editor = store.add(instantiateTestCodeEditor(services, text, { hasTextFocus: false }));
editor.hasWidgetFocus = () => true;
const controller = editor.registerAndInstantiateContribution(BracketMatchingController.ID, BracketMatchingController);

/** Each move is alone, and its pause goes by at once. */
let isHeld = true;
const line = lines / 2 + 20;
const a = new Position(line, 20);
const moves = (name: string, b: Position) => measure(name, 2, () => {
	for (const position of [b, a]) {
		editor.setPosition(position);
		if (!isHeld) {
			controller['_updateBrackets']();
		}
	}
});
const rows = (name: string) => {
	moves(`${name}, in the same pair`, new Position(line, 21));
	moves(`${name}, to another pair`, new Position(line + 1, 21));
};

editor.updateOptions({ matchBrackets: 'never' });
rows('no frames');
editor.updateOptions({ matchBrackets: 'always' });
rows('a held key');
isHeld = false;
rows('frames');
check('frames', text.getAllDecorations().filter(decoration => decoration.options.className === 'bracket-match')
	.reduce((sum, decoration) => sum + decoration.range.startLineNumber, 0));
store.dispose();
