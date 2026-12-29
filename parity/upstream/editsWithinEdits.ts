import { onUnexpectedError } from '../../upstream/src/vs/base/common/errors.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { InternalModelContentChangeEvent, ModelInjectedTextChangedEvent } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { SelectionsRestored } from './undoWithoutChange.js';

// The rule of the port for a listener that edits while the text tells of another edit, which port/notes/model.md
// explains. Upstream tells the view models that have not heard of the first edit of the second one before.

type Change = InternalModelContentChangeEvent | ModelInjectedTextChangedEvent | SelectionsRestored;

/** All view models follow a change before anybody hears of it, and nobody hears of two in the wrong order. */
export function followBeforeTelling(text: TextModel): void {
	const viewModels = text['_viewModels'] as Set<any>;
	const { _eventEmitter: emitter } = text as any;
	const { fire } = emitter;
	const untold: (() => void)[] = [];
	(text as any)['_onDidChangeContentOrInjectedText'] = (change: Change) => {
		// One that is registered meanwhile already knows the new text.
		const all = [...viewModels];
		const notify = (viewModel: any, call: () => void) => {
			if (viewModels.has(viewModel)) {
				try {
					call();
				} catch (error) {
					onUnexpectedError(error);
				}
			}
		};
		if (!(change instanceof SelectionsRestored)) {
			all.forEach(viewModel => notify(viewModel, () => viewModel.onDidChangeContentOrInjectedText(change)));
			untold.push(...all.map(viewModel => () => notify(viewModel, () => viewModel.emitFollowedChanges?.())));
		}
		untold.push(...all.map(viewModel => () => notify(viewModel, () => viewModel.emitContentChangeEvent(change))));
		if (change instanceof InternalModelContentChangeEvent) {
			untold.push(() => fire.call(emitter, change));
		}
		while (untold.length > 0) {
			untold.shift()!();
		}
	};
	// It is told above.
	emitter.fire = () => { };
}

/** Holds what a view model tells back until all have followed the text. */
export function holdWhileFollowing(viewModel: ViewModel): void {
	const { model, onDidChangeContentOrInjectedText } = viewModel;
	const dispatcher = viewModel['_eventDispatcher'];
	const viewportStart = viewModel['_viewportStart'];
	const followed = new Error();
	let isHeld = false;
	viewModel.onDidChangeContentOrInjectedText = change => {
		if (!isHeld) {
			isHeld = true;
			dispatcher.beginEmitViewEvents();
		}
		// All that comes after the change itself waits. It begins with `invalidate`, which a scroll calls too, but only
		// while the change is collected.
		const { invalidate } = viewportStart;
		const count = dispatcher['_collectorCnt'];
		viewportStart.invalidate = () => {
			if (dispatcher['_collectorCnt'] === count) {
				throw followed;
			}
			invalidate.call(viewportStart);
		};
		try {
			onDidChangeContentOrInjectedText.call(viewModel, change);
		} catch (error) {
			if (error !== followed) {
				throw error;
			}
		} finally {
			viewportStart.invalidate = invalidate;
		}
	};
	(viewModel as any).emitFollowedChanges = () => {
		if (isHeld) {
			isHeld = false;
			dispatcher.endEmitViewEvents();
		}
		if (viewModel['_store'].isDisposed) {
			return;
		}
		// From here on it is the end of upstream's `onDidChangeContentOrInjectedText`.
		const wasValid = viewportStart.isValid;
		viewportStart.invalidate();
		viewModel['_configuration'].setModelLineCount(model.getLineCount());
		viewModel['_updateConfigurationViewLineCountNow']();
		if (!viewModel['_hasFocus'] && model.getAttachedEditorCount() >= 2 && wasValid) {
			const range = model._getTrackedRange(viewportStart.modelTrackedRange);
			if (range) {
				const { lineNumber } = viewModel.coordinatesConverter.convertModelPositionToViewPosition(range.getStartPosition());
				const top = viewModel.viewLayout.getVerticalOffsetForLineNumber(lineNumber);
				viewModel.viewLayout.setScrollPosition({ scrollTop: top + viewportStart.startLineDelta }, ScrollType.Immediate);
			}
		}
		viewModel['_handleVisibleLinesChanged']();
	};
}
