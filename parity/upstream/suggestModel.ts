import './browserStandIns.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { CoreEditingCommands, CoreNavigationCommands } from '../../upstream/src/vs/editor/browser/coreCommands.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Handler } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { CompletionItemKind, CompletionItemProvider } from '../../upstream/src/vs/editor/common/languages.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { LanguageFeaturesService } from '../../upstream/src/vs/editor/common/services/languageFeaturesService.js';
import { setSnippetSuggestSupport } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggest.js';
import { SuggestModel } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggestModel.js';
import { createCodeEditorServices, instantiateTestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { createTextModel } from '../../upstream/src/vs/editor/test/common/testTextModel.js';
import { IContextKeyService } from '../../upstream/src/vs/platform/contextkey/common/contextkey.js';

interface Provider {
	characters: string[];
	labels: string[];
	isFromLineStart: boolean;
	isIncomplete: boolean;
	answer: 'now' | 'late' | 'none' | 'throw';
	isSnippets: boolean;
	isPlain: boolean;
}

export interface SuggestInput {
	text: string;
	column: number;
	settings: Record<string, unknown>;
	providers: Provider[];
	steps: any[][];
}

const settled = () => new Promise<void>(resolve => setImmediate(resolve));

export function completionProvider(provider: Provider, i: number, log: unknown[], waiting: (() => void)[]): CompletionItemProvider {
	return {
		_debugDisplayName: 'test',
		triggerCharacters: provider.characters,
		provideCompletionItems: (text: ITextModel, position: Position, context) => {
			log.push(['ask', i, context.triggerKind, context.triggerCharacter ?? null, position.column]);
			const answer = (): any => provider.answer === 'none' ? undefined : {
				incomplete: provider.isIncomplete,
				suggestions: provider.labels.map(label => ({
					label,
					kind: provider.isSnippets ? CompletionItemKind.Snippet : CompletionItemKind.Method,
					insertText: label,
					range: provider.isFromLineStart ? new Range(position.lineNumber, 1, position.lineNumber, position.column) : undefined,
				})),
			};
			if (provider.answer === 'throw') {
				throw new Error('provider');
			}
			return provider.answer === 'late' ? new Promise<void>(resolve => waiting.push(resolve)).then(answer) : answer();
		},
	};
}

/** One step that only needs the editor. */
export function doInEditor(editor: any, [name, value]: any[]): void {
	switch (name) {
		case 'type': editor.trigger('keyboard', Handler.Type, { text: value }); break;
		case 'deleteLeft': editor.runCommand(CoreEditingCommands.DeleteLeft, null); break;
		case 'left': editor.runCommand(CoreNavigationCommands.CursorLeft, null); break;
		case 'right': editor.runCommand(CoreNavigationCommands.CursorRight, null); break;
		case 'undo': editor.runCommand(CoreEditingCommands.Undo, null); break;
		case 'cursor': editor.setPosition(editor.getModel().validatePosition({ lineNumber: 1, column: value })); break;
		case 'edit': {
			const { lineNumber, column } = editor.getPosition();
			editor.executeEdits('test', [{ range: new Range(lineNumber, Math.max(1, column - 1), lineNumber, column), text: value }]);
			break;
		}
		case 'compose':
			editor.trigger('keyboard', Handler.CompositionStart, {});
			for (const [text, before] of value) {
				editor.trigger('keyboard', Handler.CompositionType, { text, replacePrevCharCnt: before, replaceNextCharCnt: 0, positionDelta: 0 });
			}
			editor.trigger('keyboard', Handler.CompositionEnd, {});
			break;
		case 'options': editor.updateOptions(value); break;
		default: throw new Error(name);
	}
}

export async function suggestModel(input: SuggestInput): Promise<unknown> {
	const store = new DisposableStore();
	const services = createCodeEditorServices(store);
	const features = new LanguageFeaturesService();
	const text = store.add(createTextModel(input.text));
	const editor: any = store.add(instantiateTestCodeEditor(services, text, { ...input.settings, hasTextFocus: true }));
	editor.hasWidgetFocus = () => true;
	editor.setPosition({ lineNumber: 1, column: input.column });

	const log: unknown[] = [];
	let waiting: (() => void)[] = [];
	const wait = { push: (it: () => void) => waiting.push(it) } as any;
	let onDidRegisterSnippets: (() => void) | undefined;
	const registered = new Set<number>();
	const register = (i: number) => {
		if (registered.has(i)) {
			return;
		}
		registered.add(i);
		const provider = input.providers[i];
		const it = completionProvider(provider, i, log, wait);
		if (provider.isSnippets) {
			setSnippetSuggestSupport(it);
			// Upstream finds out with the next change of the other providers.
			onDidRegisterSnippets?.();
		} else {
			store.add(features.completionProvider.register(provider.isPlain ? 'plaintext' : '*', it));
		}
	};
	setSnippetSuggestSupport(undefined);
	const last = input.providers.length - 1;
	input.providers.forEach((_, i) => (i < last || i === 0) && register(i));

	const previous = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => { });
	const model: any = store.add(new SuggestModel(editor, undefined!, undefined!, undefined!, undefined!, services.get(IContextKeyService), undefined!, features, { isBuilt: true } as any));
	onDidRegisterSnippets = () => model._updateTriggerCharacters();
	let quick: (() => void) | undefined;
	model._triggerQuickSuggest = { cancelAndSet: (it: () => void) => quick = it, cancel: () => quick = undefined, dispose: () => { } };
	model._reportDurationsTelemetry = () => { };
	store.add(model.onDidTrigger(({ auto }: any) => log.push(['trigger', auto])));
	store.add(model.onDidCancel(({ retrigger }: any) => log.push(['cancel', retrigger])));
	store.add(model.onDidSuggest(({ completionModel, isFrozen, triggerOptions }: any) => log.push([
		'suggest', completionModel.items.map((it: any) => it.textLabel), isFrozen, triggerOptions.auto, !!triggerOptions.refilter,
		triggerOptions.triggerKind ?? 0, triggerOptions.triggerCharacter ?? null,
	])));

	const result: unknown[] = [];
	for (const step of input.steps) {
		switch (step[0]) {
			case 'trigger': model.trigger({ auto: step[1] }); break;
			case 'cancel': model.cancel(); break;
			case 'register': register(last); break;
			case 'wait': {
				await settled();
				const run = quick;
				quick = undefined;
				run?.();
				await settled();
				break;
			}
			case 'answer': {
				await settled();
				const answers = waiting;
				waiting = [];
				answers.forEach(it => it());
				await settled();
				break;
			}
			default: doInEditor(editor, step);
		}
		const { lineNumber, column } = editor.getPosition();
		result.push([log.splice(0), text.getValue(), lineNumber, column]);
	}
	store.dispose();
	await settled();
	setSnippetSuggestSupport(undefined);
	errorHandler.setUnexpectedErrorHandler(previous);
	return result;
}
