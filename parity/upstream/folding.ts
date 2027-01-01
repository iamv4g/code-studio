import './browserStandIns.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { MicrotaskDelay } from '../../upstream/src/vs/base/common/symbols.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { FoldingRangeKind } from '../../upstream/src/vs/editor/common/languages.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { ILanguageConfigurationService } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { ILanguageFeatureDebounceService } from '../../upstream/src/vs/editor/common/services/languageFeatureDebounce.js';
import { ILanguageFeaturesService } from '../../upstream/src/vs/editor/common/services/languageFeatures.js';
import { FoldingController } from '../../upstream/src/vs/editor/contrib/folding/browser/folding.js';
import { getNextFoldLine } from '../../upstream/src/vs/editor/contrib/folding/browser/foldingModel.js';
import { createCodeEditorServices, instantiateTestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { instantiateTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { ServiceCollection } from '../../upstream/src/vs/platform/instantiation/common/serviceCollection.js';
import { INotificationService } from '../../upstream/src/vs/platform/notification/common/notification.js';

interface Input {
	texts: string[];
	ranges: [number, number, string | null][];
	options: Record<string, unknown>;
	steps: [string, any?, any?][];
}

/** Upstream's controller in an editor, asked after each step when all that it waits for has come. */
export async function folding(input: Input): Promise<unknown> {
	const store = new DisposableStore();
	const debounce = { for: () => ({ get: () => MicrotaskDelay, update: () => MicrotaskDelay, default: () => MicrotaskDelay }) };
	const services = createCodeEditorServices(store, new ServiceCollection(
		[ILanguageFeatureDebounceService, debounce as any],
		[INotificationService, {} as any],
	));
	const languages = ['indented', 'known'];
	for (const id of languages) {
		store.add(services.get(ILanguageService).registerLanguage({ id }));
		store.add(services.get(ILanguageConfigurationService).register(id, {
			comments: { blockComment: ['/*', '*/'] },
			folding: { markers: { start: /^\s*#region\b/, end: /^\s*#endregion\b/ } },
		}));
	}
	store.add(services.get(ILanguageFeaturesService).foldingRangeProvider.register('known', {
		provideFoldingRanges: () => input.ranges.map(([start, end, kind]) => ({ start, end, kind: kind === null ? undefined : FoldingRangeKind.fromValue(kind) })),
	}));
	const texts = input.texts.map((text, i) => store.add(instantiateTextModel(services, text, languages[i])));
	const editor = store.add(instantiateTestCodeEditor(services, texts[0], input.options));
	store.add(editor.onDidChangeModel(() => editor.getModel() && correct()));
	const controller = editor.registerAndInstantiateContribution(FoldingController.ID, FoldingController);
	// Upstream looks only whether the regions are others, not whether they are what is hidden, see port/notes/view_model.md.
	const correct = () => {
		const viewModel = editor._getViewModel()!;
		viewModel.setHasFocus(true);
		const { setHiddenAreas: setAreasOf } = viewModel;
		viewModel.setHiddenAreas = (ranges, source) => setAreasOf.call(viewModel, ranges, source, true);
		const lines = viewModel['_lines'];
		const { setHiddenAreas } = lines;
		lines.setHiddenAreas = ranges => {
			setHiddenAreas.call(lines, []);
			return setHiddenAreas.call(lines, ranges);
		};
	};
	correct();
	const states: any[] = [undefined, undefined];
	const settle = async () => {
		await controller.getFoldingModel();
		controller['revealCursor']();
		for (let i = 0; i < 10; i++) {
			await Promise.resolve();
		}
	};
	const run = async ([name, first, second]: [string, any?, any?]) => {
		const index = texts.indexOf(editor.getModel()!);
		switch (name) {
			case 'select': return editor.setSelections((first as [number, number, number, number][]).map(selection => new Selection(...selection)));
			case 'edit': return void editor.executeEdits('test', [{ range: new Range(...first as [number, number, number, number]), text: second }]);
			case 'undo': return void editor.getModel()!.undo();
			case 'options': return editor.updateOptions(first);
			case 'text': return editor.setModel(texts[first]);
			case 'save': states[index] = controller.saveViewState(); return;
			case 'restore': return states[index] && controller.restoreViewState(states[index]);
			case 'command': {
				if (!editor.getOption(EditorOption.folding)) {
					return;
				}
				if (first === 'editor.gotoNextFold' && getNextFoldLine(editor.getSelection()!.startLineNumber, (await controller.getFoldingModel())!) === 0) {
					return; // It goes to line 1 from the last region, see port/notes/folding.md.
				}
				return services.invokeFunction(accessor => ([...EditorExtensionsRegistry.getEditorActions()].find(({ id }) => id === first) as any).runEditorCommand(accessor, editor, second ?? undefined));
			}
		}
		throw new Error(name);
	};
	try {
		await settle();
		const results: unknown[] = [];
		for (const step of input.steps) {
			await run(step);
			await settle();
			const text = editor.getModel()!;
			results.push([
				(await controller.getFoldingModel())?.regions.toString() ?? null,
				text.getAllDecorations().filter(({ options }) => options.description.startsWith('folding-')).map(({ range, options }) => [
					String(range), options.description, options.stickiness, options.firstLineDecorationClassName ?? null, options.className ?? null,
					options.afterContentClassName ?? null, options.linesDecorationsTooltip ?? null, !!options.isWholeLine, !!options.minimap,
				].join('|')).sort(),
				editor.getSelections()!.map(String),
				Array.from({ length: text.getLineCount() }, (_, i) => i + 1).filter(line => !editor._getViewModel()!.coordinatesConverter.modelPositionIsVisible({ lineNumber: line, column: 1 } as any)),
			]);
		}
		return results;
	} finally {
		store.dispose();
	}
}
