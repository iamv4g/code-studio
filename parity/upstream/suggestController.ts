import './snippetController.js';
import { CancellationTokenSource } from '../../upstream/src/vs/base/common/cancellation.js';
import { Emitter } from '../../upstream/src/vs/base/common/event.js';
import { DisposableStore, IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { CoreEditingCommands, CoreNavigationCommands } from '../../upstream/src/vs/editor/browser/coreCommands.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { LanguageFeaturesService } from '../../upstream/src/vs/editor/common/services/languageFeaturesService.js';
import { SnippetController2 } from '../../upstream/src/vs/editor/contrib/snippet/browser/snippetController2.js';
import { CompletionItem, Context } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggest.js';
import { SuggestAlternatives } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggestAlternatives.js';
import { SuggestController } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggestController.js';
import { SuggestModel } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggestModel.js';
import { SuggestWidget } from '../../upstream/src/vs/editor/contrib/suggest/browser/suggestWidget.js';
import { MockContextKeyService } from '../../upstream/src/vs/platform/keybinding/test/common/mockKeybindingService.js';
import { SuggestInput, suggestModel } from './suggestModel.js';

/** The state of `SuggestWidget`, without a picture. */
class ListWithoutPicture {
	state = 'hidden';
	index: number | undefined;
	items: any[] = [];
	model: any;
	loading: (() => void) | undefined;
	resolving: CancellationTokenSource | undefined;
	private focusedItem: any;
	private readonly didSelect = new Emitter<any>();
	private readonly didFocus = new Emitter<any>();
	private readonly didHide = new Emitter<any>();
	private readonly didShow = new Emitter<any>();
	onDidSelect = this.didSelect.event;
	onDidFocus = this.didFocus.event;
	onDidHide = this.didHide.event;
	onDidShow = this.didShow.event;

	dispose() { }
	isFrozen() { return this.state === 'frozen'; }
	showTriggered(auto: boolean) {
		if (this.state === 'hidden') {
			if (!auto) {
				this.loading = () => { this.state = 'loading'; };
			}
		}
	}
	showSuggestions(model: any, index: number, isFrozen: boolean, isAuto: boolean, noFocus: boolean) {
		this.loading = undefined;
		this.stop();
		this.model = model;
		if (isFrozen && this.state !== 'empty' && this.state !== 'hidden') {
			this.state = 'frozen';
			return;
		}
		this.index = undefined;
		this.items = [];
		if (!model.items.length) {
			this.state = isAuto ? 'hidden' : 'empty';
			this.model = undefined;
			return;
		}
		this.focusedItem = undefined;
		this.items = model.items;
		this.state = isFrozen ? 'frozen' : 'open';
		if (!noFocus) {
			this.focus(index);
		} else {
			// Without the focus a commit character of upstream takes the item that had it before.
			this.didFocus.fire({ item: { completion: { insertText: '' }, editStart: { column: 1 }, provider: {} }, index: -1, model });
		}
	}
	focus(index: number) {
		const item = this.items[index];
		this.index = index;
		if (item !== this.focusedItem) {
			this.stop();
			this.focusedItem = item;
			this.resolving = new CancellationTokenSource();
			item.resolve(this.resolving.token);
		}
		this.didFocus.fire({ item, index, model: this.model });
	}
	tellFocus() {
		const focused = this.getFocusedItem();
		if (focused) {
			this.didFocus.fire(focused);
		}
	}
	private stop() {
		this.resolving?.cancel();
		this.resolving = undefined;
	}
	move(step: number) {
		if (this.items.length && this.state !== 'hidden' && (this.items.length > 1 || this.index === undefined)) {
			this.focus(this.index === undefined ? 0 : (this.index + step + this.items.length) % this.items.length);
		}
	}
	getFocusedItem() {
		return ['hidden', 'empty', 'loading'].includes(this.state) || this.index === undefined ? undefined
			: { item: this.items[this.index], index: this.index, model: this.model };
	}
	hideWidget() {
		this.loading = undefined;
		this.stop();
		this.state = 'hidden';
		this.index = undefined;
		this.items = [];
		this.didHide.fire(this);
	}
}

/** An editor with the controller of upstream, in which the user takes suggestions. */
export async function suggestController(input: SuggestInput): Promise<unknown> {
	return suggestModel(input, (editor, features: LanguageFeaturesService, store: DisposableStore, services) => {
		const snippets = editor.registerAndInstantiateContribution(SnippetController2.ID, SnippetController2);
		const keys = store.add(new MockContextKeyService());
		const list = new ListWithoutPicture();
		const commands = {
			executeCommand: async (id: string) => {
				switch (id) {
					case 'tab': editor.runCommand(CoreEditingCommands.Tab, null); break;
					case 'cursorLeft': editor.runCommand(CoreNavigationCommands.CursorLeft, null); break;
				}
			},
		};
		const memory = {
			memorize() { },
			select: (_model: unknown, _position: unknown, items: any[]) => Math.max(0, items.findIndex(({ score }) => score[0] === items[0]?.score[0])),
		};
		const instantiation = {
			createInstance: (type: any, ...args: any[]) => type === SuggestWidget ? list
				: type === SuggestModel ? new SuggestModel(editor, undefined!, undefined!, undefined!, undefined!, keys, undefined!, features, { isBuilt: true } as any)
					: new type(...args, keys),
		};
		const controller: any = new SuggestController(editor, memory as any, commands as any, keys, instantiation as any, { trace() { } } as any, undefined!);
		const add = editor.getContribution.bind(editor);
		editor.getContribution = (id: string) => id === SuggestController.ID ? controller : add(id);
		controller._reportSuggestionAcceptedTelemetry = () => { };
		for (const lazy of [controller.widget, controller._overtypingCapturer, controller._alternatives]) {
			lazy.value;
		}
		store.add(controller);
		// The mark behind the cursor makes upstream tell of a move while it asks: then a second trigger begins
		// within the first, and both ask.
		const trigger = controller.model.trigger.bind(controller.model);
		const didTrigger = controller.model._onDidTrigger;
		const fire = didTrigger.fire.bind(didTrigger);
		let heldBack: { endEmitViewEvents(): void } | undefined;
		Object.defineProperty(didTrigger, 'fire', {
			value: (event: unknown) => {
				if (!heldBack) {
					heldBack = editor._getViewModel()['_eventDispatcher'];
					editor._getViewModel()['_eventDispatcher'].beginEmitViewEvents();
				}
				fire(event);
			},
		});
		controller.model.trigger = (options: unknown) => {
			try {
				trigger(options);
			} finally {
				const dispatcher = heldBack;
				heldBack = undefined;
				dispatcher?.endEmitViewEvents();
			}
		};
		let stopWaiting: IDisposable | undefined;
		/** If there is no other item, upstream puts the same one there again. */
		const hasOther = (isForward: boolean) => {
			return alternatives._model && alternatives._index !== (SuggestAlternatives as any)._moveIndex(isForward, alternatives._model, alternatives._index);
		};
		// Upstream measures again what is behind the cursor, by then with the mark of a later list, and takes back what
		// was changed since by somebody else.
		const alternatives = controller._alternatives.value;
		let isTaking = false;
		let suffix = 0;
		let suffixOfTaken = 0;
		const getOverwriteInfo = controller.getOverwriteInfo.bind(controller);
		controller.getOverwriteInfo = (item: unknown, toggleMode: boolean) => {
			const info = getOverwriteInfo(item, toggleMode);
			suffix = controller._lineSuffix.value?.delta(editor.getPosition()) ?? 0;
			return isTaking ? { ...info, overwriteAfter: info.overwriteAfter + suffixOfTaken - suffix } : info;
		};
		// Upstream ends only the late edits of the first item, and not those of the others that took its place.
		let place = { taken: 0 };
		let placeOfAlternatives = place;
		const insert = controller._insertSuggestion.bind(controller);
		controller._insertSuggestion = (event: any, flags: number) => {
			if (isTaking) {
				placeOfAlternatives.taken++;
			} else {
				place = { taken: 0 };
			}
			const mine = isTaking ? placeOfAlternatives : place;
			const { taken } = mine;
			if (event?.item) {
				event.item.resolve = (token: unknown) => {
					const answer = CompletionItem.prototype.resolve.call(event.item, token as any);
					return { then: (next: () => unknown) => answer.then(() => taken === mine.taken ? next() : undefined) };
				};
			}
			insert(event, flags);
		};
		const set = alternatives.set.bind(alternatives);
		alternatives.set = (selected: unknown, take: unknown) => {
			suffixOfTaken = suffix;
			placeOfAlternatives = place;
			set(selected, take);
		};
		store.add(editor.getModel().onDidChangeContent(() => {
			if (!isTaking) {
				alternatives.reset();
			}
		}));
		const take = (isForward: boolean) => {
			if (hasOther(isForward)) {
				isTaking = true;
				isForward ? controller.acceptNextSuggestion() : controller.acceptPrevSuggestion();
				isTaking = false;
			}
		};
		const canAccept = () => !!list.getFocusedItem();
		const steps: Record<string, (a?: any, b?: any) => void> = {
			trigger: auto => controller.model.trigger({ auto }),
			cancel: () => controller.cancelSuggestWidget(),
			hide: () => controller.cancelSuggestWidget(),
			enter: () => {
				// Upstream finds out only when the focus moves whether the item changes the text.
				list.tellFocus();
				if (canAccept() && keys.getContextKeyValue(Context.AcceptSuggestionsOnEnter.key) && keys.getContextKeyValue(Context.MakesTextEdit.key)) {
					controller.acceptSelectedSuggestion(true, false);
				}
			},
			accept: (keeps, toggles) => canAccept() && controller.acceptSelectedSuggestion(keeps, toggles),
			next: () => list.move(1),
			previous: () => list.move(-1),
			focus: () => list.index === undefined && list.items.length && list.focus(0),
			best: () => {
				if (list.state !== 'hidden') {
					return;
				}
				controller.triggerSuggestAndAcceptBest({ fallback: 'tab' });
				// If nothing fits and the user has gone on, upstream says "Loading..." until something else happens.
				stopWaiting?.dispose();
				stopWaiting = store.add(controller.model.onDidSuggest(({ triggerOptions }: any) => {
					stopWaiting?.dispose();
					if (triggerOptions.shy && controller.model._triggerState?.shy) {
						controller.model.cancel();
					}
				}));
			},
			nextAlternative: () => take(true),
			previousAlternative: () => take(false),
			cursors: (columns: number[]) => {
				const { lineNumber } = editor.getPosition();
				editor.setSelections(columns.map(column => Selection.fromPositions(editor.getModel().validatePosition({ lineNumber, column }))));
			},
			suggestOptions: options => {
				editor.updateOptions(options);
			},
		};
		void snippets;
		return {
			...steps,
			model: controller.model,
			step: ([name, a, b]: any[]) => steps[name](a, b),
			wait: () => { const show = list.loading; list.loading = undefined; show?.(); },
			describe: () => [
				editor.getSelections().map((it: Selection) => [it.selectionStartLineNumber, it.selectionStartColumn, it.positionLineNumber, it.positionColumn]),
				list.state, list.getFocusedItem()?.index ?? null, list.getFocusedItem()?.item.textLabel ?? null,
				!!keys.getContextKeyValue('hasOtherSuggestions'),
			],
		};
	});
}
