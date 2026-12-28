import { onUnexpectedError } from '../../upstream/src/vs/base/common/errors.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorsController } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { CursorState, EditOperationType } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { ScrollType } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { SingleModelEditStackData, SingleModelEditStackElement } from '../../upstream/src/vs/editor/common/model/editStack.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { VerticalRevealType } from '../../upstream/src/vs/editor/common/viewEvents.js';

// The changes of a step can cancel each other out, as when an accent and then the letter that was selected are
// composed over it. VS Code tells nobody of the undo or redo of such a step, so that the cursors stay. In the port
// they go back, see port/notes/model.md. All comparisons take this rule, only for a step without any change.

/** What the view models are told of such a step, and nobody else. */
export class SelectionsRestored {
	constructor(readonly selections: Selection[], readonly isUndoing: boolean) { }
}

const text = TextModel.prototype as any;
const { _applyUndoRedoEdits: undoOrRedo, _doApplyEdits: applyEdits, _onDidChangeContentOrInjectedText: tell } = text;
const step = SingleModelEditStackElement.prototype as any;
const { undo, redo } = step;
let stepVersion: unknown;
const readStep = ({ _data: data }: any) => data instanceof SingleModelEditStackData ? data : SingleModelEditStackData.deserialize(data);
step.undo = function () {
	stepVersion = readStep(this).afterVersionId;
	undo.call(this);
};
step.redo = function () {
	stepVersion = readStep(this).beforeVersionId;
	redo.call(this);
};
let nextEol: unknown;
text._applyUndoRedoEdits = function (edits: unknown, eol: unknown, isUndoing: unknown, isRedoing: unknown, resultingVersion: unknown, ...others: unknown[]) {
	const old = nextEol;
	// Not while an edit is under way that the step does not know yet, nor if it had no change at all.
	const hadChanges = this.getAlternativeVersionId() === stepVersion && stepVersion !== resultingVersion;
	nextEol = hadChanges && !this._isDisposing() ? eol : undefined;
	try {
		undoOrRedo.call(this, edits, eol, isUndoing, isRedoing, resultingVersion, ...others);
	} finally {
		nextEol = old;
	}
};
text._doApplyEdits = function (edits: unknown, computesUndo: boolean, reason: unknown, selections: Selection[] | null = null) {
	const versionId = this.getVersionId();
	const result = applyEdits.call(this, edits, computesUndo, reason, selections);
	if (selections?.length && versionId === this.getVersionId() && nextEol === this.getEndOfLineSequence()) {
		this._onDidChangeContentOrInjectedText(new SelectionsRestored(selections, this._isUndoing));
	}
	return result;
};
text._onDidChangeContentOrInjectedText = function (change: unknown) {
	if (!(change instanceof SelectionsRestored)) {
		return tell.call(this, change);
	}
	for (const viewModel of this._viewModels) {
		try {
			viewModel.emitContentChangeEvent(change);
		} catch (error) {
			onUnexpectedError(error);
		}
	}
};

const cursors = CursorsController.prototype as any;
const { onModelContentChanged } = cursors;
cursors.onModelContentChanged = function (events: unknown, change: unknown) {
	if (!(change instanceof SelectionsRestored)) {
		return onModelContentChanged.call(this, events, change);
	}
	if (this._isHandling || !this._hasFocus) {
		return;
	}
	this._prevEditOperationType = EditOperationType.Other;
	const { selections, isUndoing } = change;
	if (this.setStates(events, 'modelChange', isUndoing ? CursorChangeReason.Undo : CursorChangeReason.Redo, CursorState.fromModelSelections(selections))) {
		this.revealAll(events, 'modelChange', false, VerticalRevealType.Simple, true, ScrollType.Smooth);
	}
};
