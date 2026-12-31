import '../upstream/browserStandIns.js';
import { Emitter } from '../../upstream/src/vs/base/common/event.js';
import { ICodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { LanguageFeatureRegistry } from '../../upstream/src/vs/editor/common/languageFeatureRegistry.js';
import { ILanguageFeaturesService } from '../../upstream/src/vs/editor/common/services/languageFeatures.js';
import { OutgoingViewModelEventKind } from '../../upstream/src/vs/editor/common/viewModelEventDispatcher.js';
import { SmartSelectController } from '../../upstream/src/vs/editor/contrib/smartSelect/browser/smartSelect.js';
import { createModel, createViewModel } from '../upstream/cursorSetup.js';
import { createTwoLanguages, twoLanguageNames } from '../upstream/indentation.js';
import { check } from './measure.js';

declare const only: string;

/** As `measure`, but upstream's command is only done later. */
async function measureLater(name: string, body: () => Promise<void>): Promise<void> {
	if (!name.includes(only)) {
		return;
	}
	const start = performance.now();
	let i = 0;
	while (performance.now() - start < 420) {
		await body();
		i++;
	}
	const runs = Math.ceil(i / 14);
	const rounds: number[] = [];
	const total = performance.now();
	while (rounds.length < 15 && (rounds.length < 3 || performance.now() - total < 3000)) {
		const start = performance.now();
		for (let run = 0; run < runs; run++) {
			await body();
		}
		rounds.push((performance.now() - start) * 1e6 / runs);
	}
	rounds.sort((a, b) => a - b);
	console.log(`${name}, ns\t${rounds[rounds.length >> 1].toFixed(1)}`);
}

const configuration = { brackets: [['(', ')'], ['{', '}'], ['[', ']']] as [string, string][] };
const service = createTwoLanguages([configuration, configuration]);

async function run(): Promise<void> {
	for (const lines of [1000, 100000]) {
		const content = ['{'];
		for (let i = 0; i < lines; i += 5) {
			content.push(`function f${i}(a, b) {`, `    if (a > ${i}) {`, `        const someValue${i} = compute_it(${i * 7919 % 10007}, "text");`, '    }', '}');
		}
		content.push('}');
		const model = createModel(content.join('\n'), service, { languages: twoLanguageNames });
		const { configuration, viewModel } = createViewModel(model, {}, service);
		const cursorPosition = new Emitter<void>();
		viewModel.onEvent(event => {
			if (event.kind === OutgoingViewModelEventKind.CursorStateChanged) {
				cursorPosition.fire();
			}
		});
		const controller = new SmartSelectController({
			hasModel: () => true,
			getModel: () => model,
			getSelections: () => viewModel.getSelections(),
			setSelections: (selections: Selection[]) => viewModel.setSelections('api', selections, CursorChangeReason.NotSet),
			getOption: (option: EditorOption) => configuration.options.get(option),
			onDidChangeCursorPosition: cursorPosition.event,
		} as unknown as ICodeEditor, { selectionRangeProvider: new LanguageFeatureRegistry() } as unknown as ILanguageFeaturesService);
		const line = Math.floor(lines / 10) * 5 + 4;
		const expand = async (times: number) => {
			viewModel.setSelections('api', [new Selection(line, 20, line, 20)], CursorChangeReason.NotSet);
			for (let i = 0; i < times; i++) {
				await controller.run(true);
			}
		};
		await measureLater(`${lines} lines: the first time`, () => expand(1));
		await measureLater(`${lines} lines: 10 times`, () => expand(10));
		await expand(10);
		check(`selection in ${lines} lines`, viewModel.getSelection());
		controller.dispose();
		viewModel.dispose();
		model.dispose();
	}
}
void run();
