import './browserStandIns.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { CoreEditingCommands, CoreNavigationCommands } from '../../upstream/src/vs/editor/browser/coreCommands.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Handler } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { CompletionItemInsertTextRule, CompletionItemKind, CompletionItemProvider } from '../../upstream/src/vs/editor/common/languages.js';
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
	/** Whether the items have snippets, edits, commands and so on, each by its label. */
	isRich?: boolean;
}

const settled = () => new Promise<void>(resolve => setImmediate(resolve));

function richItem(provider: Provider, label: string, text: ITextModel, { lineNumber, column }: Position): any {
	const word = text.getWordAtPosition({ lineNumber, column });
	return {
		label,
		kind: provider.isSnippets ? CompletionItemKind.Snippet : CompletionItemKind.Method,
		insertText: label === 'bar' ? 'bar(${1:x}, $2)$0' : label,
		insertTextRules: label === 'bar' ? CompletionItemInsertTextRule.InsertAsSnippet : undefined,
		commitCharacters: label.startsWith('fo') ? ['.', 'x'] : undefined,
		additionalTextEdits: label === 'baz' ? [{ range: new Range(1, 1, 1, 1), text: 'z;' }] : label === '1a' ? [] : undefined,
		command: label === 'fob' ? { id: 'editor.action.triggerSuggest' } : label === 'fo-o' ? { id: 'cursorLeft' } : undefined,
		range: label === 'Foobar' && word ? {
			insert: new Range(lineNumber, word.startColumn, lineNumber, column),
			replace: new Range(lineNumber, word.startColumn, lineNumber, word.endColumn),
		} : provider.isFromLineStart ? new Range(lineNumber, 1, lineNumber, column) : undefined,
	};
}

export function completionProvider(provider: Provider, i: number, log: unknown[], waiting: (() => void)[], isRich = false, isCancelled = () => false): CompletionItemProvider {
	return {
		resolveCompletionItem: !isRich || i > 0 ? undefined : item => item.label !== 'rob' ? item : new Promise<void>(resolve => waiting.push(resolve))
			.then(() => ({ ...item, additionalTextEdits: [{ range: new Range(1, 1, 1, 1), text: 'late;' }] })),
		_debugDisplayName: 'test',
		triggerCharacters: provider.characters,
		provideCompletionItems: (text: ITextModel, position: Position, context) => {
			if (isCancelled()) {
				return undefined;
			}
			log.push(['ask', i, context.triggerKind, context.triggerCharacter ?? null, position.column]);
			const answer = (): any => provider.answer === 'none' ? undefined : {
				incomplete: provider.isIncomplete,
				suggestions: isRich ? provider.labels.map(label => ({ ...richItem(provider, label, text, position), sortText: label + i })) : provider.labels.map(label => ({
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

/** What `suggestController.ts` has beside the model. */
export interface More {
	model: any;
	step(step: any[]): void;
	/** When time passes. */
	wait(): void;
	describe(): unknown[];
}

export async function suggestModel(input: SuggestInput, create?: (editor: any, features: LanguageFeaturesService, store: DisposableStore, services: any) => More): Promise<unknown> {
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
		const it = completionProvider(provider, i, log, wait, input.isRich,
			// A listener of the trigger can cancel it, and upstream asks all the same.
			() => !!more && more.model._triggerState === undefined);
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
	const more = create?.(editor, features, store, services);
	const model: any = more?.model ?? store.add(new SuggestModel(editor, undefined!, undefined!, undefined!, undefined!, services.get(IContextKeyService), undefined!, features, { isBuilt: true } as any));
	onDidRegisterSnippets = () => model._updateTriggerCharacters();
	let quick: (() => void) | undefined;
	model._triggerQuickSuggest = { cancelAndSet: (it: () => void) => quick = it, cancel: () => quick = undefined, dispose: () => { } };
	model._reportDurationsTelemetry = () => { };
	store.add(model.onDidTrigger(({ auto }: any) => log.push(['trigger', auto])));
	store.add(model.onDidCancel(({ retrigger }: any) => log.push(['cancel', retrigger])));
	// Nobody sees those of a shy trigger, and the port stops them sooner.
	store.add(model.onDidSuggest(({ completionModel, isFrozen, triggerOptions }: any) => triggerOptions.shy || log.push([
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
				more?.wait();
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
			default: more && step[0] in more ? more.step(step) : doInEditor(editor, step);
		}
		const { lineNumber, column } = editor.getPosition();
		result.push([log.splice(0), text.getValue(), lineNumber, column, ...more?.describe() ?? []]);
	}
	store.dispose();
	await settled();
	setSnippetSuggestSupport(undefined);
	errorHandler.setUnexpectedErrorHandler(previous);
	return result;
}
