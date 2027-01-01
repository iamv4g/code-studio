import './browserStandIns.js';
import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { DisposableStore } from '../../upstream/src/vs/base/common/lifecycle.js';
import { ResourceMap } from '../../upstream/src/vs/base/common/map.js';
import { URI } from '../../upstream/src/vs/base/common/uri.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason, ICursorPositionChangedEvent } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { DocumentHighlight } from '../../upstream/src/vs/editor/common/languages.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { ILanguageFeaturesService } from '../../upstream/src/vs/editor/common/services/languageFeatures.js';
import { IModelService } from '../../upstream/src/vs/editor/common/services/model.js';
import { getHighlightDecorationOptions } from '../../upstream/src/vs/editor/contrib/wordHighlighter/browser/highlightDecorations.js';
import { TextualMultiDocumentHighlightFeature } from '../../upstream/src/vs/editor/contrib/wordHighlighter/browser/textualHighlightProvider.js';
import { WordHighlighterContribution } from '../../upstream/src/vs/editor/contrib/wordHighlighter/browser/wordHighlighter.js';
import { createCodeEditorServices, instantiateTestCodeEditor, TestCodeEditor } from '../../upstream/src/vs/editor/test/browser/testCodeEditor.js';
import { IConfigurationService } from '../../upstream/src/vs/platform/configuration/common/configuration.js';
import { TestConfigurationService } from '../../upstream/src/vs/platform/configuration/test/common/testConfigurationService.js';
import { ServiceCollection } from '../../upstream/src/vs/platform/instantiation/common/serviceCollection.js';

type Numbers = [number, number, number, number];

interface Provider {
	language: string;
	answer: 'none' | 'throw' | 'places';
	places: [Numbers, number][];
	isLate: boolean;
	isMulti: boolean;
}

interface Input {
	texts: string[];
	/** Of each editor. */
	settings: Record<string, unknown>[];
	providers: Provider[];
	steps: any[][];
}

const kinds = ['wordHighlightText', 'wordHighlight', 'wordHighlightStrong'];
const choices = [EditorOption.occurrencesHighlight, EditorOption.occurrencesHighlightFromAllProviders];
const settled = () => new Promise<void>(resolve => setImmediate(resolve));

/** Two editors of one application, in one of which the user is. */
export async function wordHighlights(input: Input): Promise<unknown> {
	const store = new DisposableStore();
	const services = createCodeEditorServices(store, new ServiceCollection(
		[IConfigurationService, new TestConfigurationService({ 'editor.occurrencesHighlightDelay': 0 })]
	));
	store.add(services.get(ILanguageService).registerLanguage({ id: 'other' }));
	const models = services.get(IModelService);
	const texts = input.texts.map((text, i) => store.add(models.createModel(
		text, i === 1 ? services.get(ILanguageService).createById('other') : null, URI.parse(`${i === 2 ? 'output' : 'test'}:${i}`))));

	const features = services.get(ILanguageFeaturesService);
	store.add(services.createInstance(TextualMultiDocumentHighlightFeature));
	let waiting: (() => void)[] = [];
	for (const { language, answer, places, isLate, isMulti } of input.providers) {
		const highlights = () => places.map(([range, kind]) => ({ range: new Range(...range), kind }));
		const reply = <T>(value: () => T): T | undefined | Promise<T | undefined> => {
			const now = () => {
				if (answer === 'throw') {
					throw new Error('provider');
				}
				return answer === 'none' ? undefined : value();
			};
			// One that fails at once ends the search in upstream, and each one after it.
			return isLate ? new Promise<void>(resolve => waiting.push(resolve)).then(now) : answer === 'throw' ? Promise.resolve().then(now) : now();
		};
		if (isMulti) {
			store.add(features.multiDocumentHighlightProvider.register(language, {
				selector: { language: '*' },
				provideMultiDocumentHighlights: (model, _position, others) => reply(() => {
					const result = new ResourceMap<any[]>();
					[model, ...others].forEach(it => result.set(it.uri, highlights()));
					return result;
				}),
			}));
		} else {
			store.add(features.documentHighlightProvider.register(language, { provideDocumentHighlights: () => reply(highlights) }));
		}
	}

	const editors = [0, 1].map(i => store.add(instantiateTestCodeEditor(services, texts[i], { ...input.settings[i], hasTextFocus: i === 0 }))) as (TestCodeEditor & { hasFocusInside: boolean })[];
	const contributions: WordHighlighterContribution[] = [];
	const highlighterOf = (i: number): any => contributions[i]?.wordHighlighter;

	// Where port/notes/cursor.md says that upstream is wrong, it is made to do what the port does.

	/** What is looked for or shown for all editors together. */
	let current: { key: string; origin: number; by: any; texts: ITextModel[]; versions: number[]; lengths: number[] } | undefined;
	let changing: ITextModel | undefined;
	let isSettingOptions = false;
	let isShowing = false;
	/** Whether there was something that could go when the cursor of an editor moved last. */
	const hadMarksAtMove: boolean[] = [];
	const isConcerned = (i: number) => !!current && (current.origin === i || editors[i].hasTextFocus());
	const delayed: ((() => unknown) | undefined)[] = [];
	/**
	 * The editors in the order in which the port calls them. No time passes here, so that one
	 * that was asked again while it waited looks at the clock once more, and comes last.
	 */
	let order: { i: number; isAgain: boolean }[] = [];
	const unschedule = (i: number) => { order = order.filter(it => it.i !== i); };
	const schedule = (i: number) => {
		const entry = order.find(it => it.i === i);
		entry ? entry.isAgain = true : order.push({ i, isAgain: false });
	};
	const isOff = (i: number) => editors[i].getOption(EditorOption.occurrencesHighlight) === 'off';

	const cancel = (highlighter: any) => {
		if (highlighter && !highlighter.workerRequestCompleted) {
			highlighter.workerRequest?.cancel();
			highlighter.workerRequest = null;
			highlighter.workerRequestTokenId++;
			highlighter.workerRequestCompleted = true;
		}
	};
	const stop = () => {
		current = undefined;
		for (const i of [0, 1]) {
			const highlighter = highlighterOf(i);
			cancel(highlighter);
			WordHighlighter.storedDecorationIDs.forEach((ids: string[]) => editors[i].getModel() && editors[i].removeDecorations(ids));
			highlighter?.decorations.clear();
			highlighter?._hasWordHighlights.set(false);
		}
		WordHighlighter.storedDecorationIDs.clear();
	};

	/** An editor without a text has the focus. */
	const stopIn = (i: number) => () => editors[i].hasTextFocus() && stop();

	/** An editor gets a text in which the marks are known. */
	const showIn = (i: number) => {
		const model = editors[i].getModel();
		const n = model && current ? current.texts.indexOf(model) : -1;
		if (model) {
			WordHighlighter.storedDecorationIDs.forEach((ids: string[]) => editors[i].removeDecorations(ids));
			highlighterOf(i)?.decorations.clear();
		}
		if (n < 0 || !current!.by.workerRequestCompleted || current!.versions[n] !== model!.getVersionId() || isOff(i)) {
			return;
		}
		const found: DocumentHighlight[] = current!.by.workerRequestValue.get(model!.uri) ?? [];
		highlighterOf(i)?.decorations.set(found.map(({ range, kind }) => ({ range, options: getHighlightDecorationOptions(kind) })));
	};

	const marksIn = (i: number) => editors[i].getModel()!.getAllDecorations((editors[i] as any)._id)
		.filter(({ options }) => options.description.startsWith('word-highlight'));

	/** Whether a change of a text counts: nobody listens where the option is off. */
	const isHeard = (text: ITextModel) => !!current?.texts.includes(text) && editors.some((it, i) => it.getModel() === text && !isOff(i));

	const correct = (i: number): void => {
		const highlighter = highlighterOf(i);
		if (!highlighter) {
			return;
		}
		const editor = editors[i];
		highlighter.runDelayer = { trigger: async (task: () => void) => { delayed[i] = task; }, cancel: () => delayed[i] = undefined };
		// A change counts for the marks of its text, and the options are seen when all editors have them.
		const { _stopAll, _run, _getSortedHighlights } = highlighter;
		highlighter._stopAll = () => {
			if (!isSettingOptions && !isShowing && !(changing && !isHeard(changing))) {
				_stopAll.call(highlighter);
				stop();
			}
		};
		// Cursors that move by themselves take the marks away if these are for them, or should be.
		highlighter._onPositionChanged = (e: ICursorPositionChangedEvent) => {
			if (e.source === 'api' || e.reason === CursorChangeReason.Explicit) {
				highlighter._run();
			} else if (hadMarksAtMove[i] && isConcerned(i)) {
				highlighter._stopAll();
			}
		};
		highlighter._stopSingular = () => highlighter._stopAll();
		highlighter._run = (again?: boolean, isAsked?: boolean) => {
			// Only for the editor in which the user is. What is at the same word is known already.
			if (isSettingOptions || isShowing || !(editor.hasTextFocus() || again && current?.origin === i) || !editor.hasModel() || isOff(i)) {
				return;
			}
			const model = editor.getModel();
			const word = highlighter._getWord();
			const key = JSON.stringify([String(model.uri), editor.getSelection().startLineNumber, word?.startColumn, word?.endColumn]);
			const { startColumn, endColumn, startLineNumber, endLineNumber } = editor.getSelection();
			if (again) {
				highlighter._stopAll();
			} else if (word && current?.key === key && current.versions[0] === model.getVersionId() && startLineNumber === endLineNumber && word.startColumn <= startColumn && word.endColumn >= endColumn) {
				current.origin = i;
				// Who asks for them may know that there is an answer now.
				if (!isAsked || !current.by.workerRequestCompleted || marksIn(i).some(it => it.range.containsPosition(editor.getPosition()))) {
					return;
				}
			}
			const { hasTextFocus } = editor;
			editor.hasTextFocus = () => true;
			_run.call(highlighter);
			editor.hasTextFocus = hasTextFocus;
			if (!highlighter.workerRequestCompleted) {
				cancel(highlighterOf(1 - i));
				const texts: ITextModel[] = [model, ...highlighter.getOtherModelsToHighlight(model)];
				current = { key, origin: i, by: highlighter, texts, versions: texts.map(it => it.getVersionId()), lengths: texts.map(it => it.getValueLength()) };
			} else if (current) {
				current.origin = i;
			}
		};
		// The next one is the next from the cursor on, also if that is in no mark or in several.
		highlighter._getSortedHighlights = () => {
			const marks: Range[] = _getSortedHighlights.call(highlighter);
			const position = editor.getPosition();
			const around = marks.filter(it => it.containsPosition(position));
			if (around.length !== 1 || marks.some((it, n) => n > 0 && it.startLineNumber === marks[n - 1].startLineNumber && it.startColumn <= marks[n - 1].endColumn)) {
				let target = marks.findIndex(it => position.isBefore(it.getStartPosition()));
				if (isBack) {
					const from = around.at(-1)?.getStartPosition() ?? position;
					target = marks.findLastIndex(it => it.getStartPosition().isBefore(from));
				}
				target = target < 0 ? isBack ? marks.length - 1 : 0 : target;
				marks.findIndex = () => isBack ? target + 1 : target - 1;
			}
			return marks;
		};
	};
	let isBack = false;

	editors.forEach((editor: any, i) => {
		editor.hasFocusInside = i === 0;
		editor.hasWidgetFocus = () => editor.hasFocusInside;
		store.add(editor.onDidChangeCursorPosition((e: ICursorPositionChangedEvent) => {
			if (highlighterOf(i)?._ignorePositionChangeEvent) {
				return;
			}
			hadMarksAtMove[i] = isConcerned(i);
			const isByUser = e.source === 'api' || e.reason === CursorChangeReason.Explicit;
			!isOff(i) && (isByUser ? editor.hasTextFocus() : isConcerned(i)) ? schedule(i) : unschedule(i);
		}));
		contributions.push(editor.registerAndInstantiateContribution(WordHighlighterContribution.ID, WordHighlighterContribution));
	});
	const WordHighlighter = highlighterOf(0).constructor;
	WordHighlighter.query = null;
	[0, 1].forEach(correct);

	let active = 0;
	const describe = () => editors.map((editor, i) => !editor.hasModel() ? [] : [
		[editor.getSelection().selectionStartLineNumber, editor.getSelection().selectionStartColumn, editor.getSelection().positionLineNumber, editor.getSelection().positionColumn],
		// Nothing is shown where it is off.
		...[...new Set((isOff(i) ? [] : marksIn(i))
			.map(({ options, range }) => `${range} ${options.className}`))].sort(),
	]);

	const focus = (i: number | null, inText: boolean, isAtOnce: boolean) => {
		const before = active;
		const leave = () => editors.forEach((editor: any, n) => {
			if (n !== i && editor.hasFocusInside) {
				editor.setHasTextFocus(false);
				editor._editorTextFocus.setValue(false);
				editor.hasFocusInside = false;
				editor._editorWidgetFocus.setValue(false);
				if (!editors.some(it => it.hasFocusInside)) {
					// An editor that had no text in between does not tell it.
					stop();
				}
			}
		});
		const enter = () => {
			if (i === null) {
				return;
			}
			active = i;
			const editor = editors[i] as any;
			editor.hasFocusInside = true;
			editor._editorWidgetFocus.setValue(true);
			editor.setHasTextFocus(inText);
			editor._editorTextFocus.setValue(inText);
		};
		const hadFocus = i !== null && editors[i].hasTextFocus();
		const task = i === null ? undefined : delayed[i];
		isAtOnce && before !== i ? (enter(), leave()) : (leave(), enter());
		if (i !== null && inText && !hadFocus && !isOff(i)) {
			schedule(i);
		}
		if (i !== null) {
			delayed[i] = inText && !hadFocus && !isOff(i) && highlighterOf(i) ? () => highlighterOf(i)?._run() : task;
			if (inText && !hadFocus && !isOff(i) && !highlighterOf(i)) {
				delayed[i] = stopIn(i);
			}
		}
	};
	// What the events say from now on
	(editors[0] as any)._editorWidgetFocus.setValue(true);
	(editors[0] as any)._editorTextFocus.setValue(true);
	delayed[0] = () => highlighterOf(0)?._run();
	schedule(0);
	if (isOff(0)) {
		delayed[0] = undefined;
	}

	const change = (text: ITextModel, edit: () => void) => {
		const isAnswered = current?.by.workerRequestCompleted;
		const length = current?.lengths[current.texts.indexOf(text)] ?? 0;
		let isAppended = true;
		const listener = text.onDidChangeContent(({ changes }) => isAppended &&= changes.every(it => it.rangeOffset >= length));
		changing = text;
		edit();
		changing = undefined;
		listener.dispose();
		const n = current?.texts.indexOf(text) ?? -1;
		if (n < 0 || !isHeard(text)) {
			return;
		}
		if (isAppended) {
			current!.versions[n] = text.getVersionId();
		} else if (!isAnswered) {
			// What is still looked for in an output is somewhere else then.
			stop();
		}
	};

	const run = ([name, ...args]: any[]): void => {
		const editor = editors[active];
		const highlighter = highlighterOf(active);
		switch (name) {
			case 'select': {
				if (!editor.hasModel()) {
					return;
				}
				const [selections, how] = [args[0].map((it: Numbers) => new Selection(...it)), args[1]];
				how === 'api' ? editor.setSelections(selections)
					: editor.setSelections(selections, 'keyboard', how === 'hand' ? CursorChangeReason.Explicit : CursorChangeReason.NotSet);
				return;
			}
			case 'edit':
				return change(texts[args[0]], () => texts[args[0]].applyEdits([{ range: new Range(...args[1] as Numbers), text: args[2] }]));
			case 'type':
				if (editor.hasModel() && editor.hasTextFocus()) {
					change(editor.getModel(), () => editor.trigger('keyboard', 'type', { text: args[0] }));
				}
				return;
			case 'text': {
				if (editor.getModel() === (args[0] === null ? null : texts[args[0]])) {
					return;
				}
				WordHighlighter.query = null;
				if (current?.origin === active) {
					stop();
				}
				isShowing = true;
				editor.setModel(args[0] === null ? null : texts[args[0]]);
				isShowing = false;
				correct(active);
				showIn(active);
				const now = highlighterOf(active);
				if (editor.hasTextFocus() && !isOff(active)) {
					schedule(active);
				}
				if (now && editor.hasTextFocus() && !isOff(active)) {
					now.runDelayer.trigger(() => now._run());
				} else if (!now && editor.hasTextFocus() && !isOff(active)) {
					delayed[active] = stopIn(active);
				}
				return;
			}
			case 'focus':
				return focus(args[0], args[1], args[2]);
			case 'options': {
				const chosen = args[0] === null ? [0, 1] : [args[0]];
				for (const i of chosen) {
					const before = choices.map(it => editors[i].getOption(it));
					isSettingOptions = true;
					editors[i].updateOptions(args[1]);
					isSettingOptions = false;
					if (choices.every((it, n) => editors[i].getOption(it) === before[n])) {
						continue;
					}
					// They count more than a move that waits.
					delayed[i] = undefined;
					unschedule(i);
					if (isOff(i) && current?.origin === i) {
						stop();
					} else if (!isOff(i) && editors[i].hasModel()) {
						showIn(i);
						highlighterOf(i)?._run(true);
					} else if (!isOff(i)) {
						stopIn(i)();
					}
				}
				return;
			}
			case 'next':
			case 'prev':
				if (!isOff(active) && highlighter?.hasDecorations()) {
					isBack = name === 'prev';
					isBack ? highlighter.moveBack() : highlighter.moveNext();
				}
				return;
			case 'trigger':
				unschedule(active);
				highlighter?.runDelayer.cancel();
				highlighter?._run(false, true);
				if (!highlighter && !isOff(active)) {
					delayed[active] = undefined;
					stopIn(active)();
				}
				return;
			case 'wait': {
				const first = [...order.filter(it => !it.isAgain), ...order.filter(it => it.isAgain)].map(it => it.i);
				const tasks = [...first, ...[0, 1].filter(i => !first.includes(i))].map(i => delayed[i]);
				order = [];
				delayed.fill(undefined);
				return tasks.forEach(task => task?.());
			}
			case 'answer': {
				const all = waiting;
				waiting = [];
				return all.forEach(resolve => resolve());
			}
		}
	};
	const onError = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => { });
	try {
		const result = [];
		for (const step of input.steps) {
			run(step);
			await settled();
			result.push(describe());
		}
		return result;
	} finally {
		errorHandler.setUnexpectedErrorHandler(onError);
		stop();
		WordHighlighter.query = null;
		editors.forEach(editor => editor.setModel(null));
		store.dispose();
	}
}
