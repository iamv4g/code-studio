import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CommandExecutor } from '../../upstream/src/vs/editor/common/cursor/cursor.js';
import { DeleteOperations } from '../../upstream/src/vs/editor/common/cursor/cursorDeleteOperations.js';
import { ITextModel, IValidEditOperation, TrackedRangeStickiness } from '../../upstream/src/vs/editor/common/model.js';

// A cursor without a selection can have nothing to cut. VS Code gives it no command and takes the selection at the same
// number in the list of the cursors for it afterwards. The commands have another order than that list, and the selection is
// the one before the text has changed. In the port the cursor stays at its character, see port/notes/cursor.md. All
// comparisons take this rule, only for a cut with such a cursor.

/** For the commands of `cut` the selections in their order. */
const sorted = new WeakMap<object, Selection[]>();
const { cut } = DeleteOperations;
DeleteOperations.cut = (config, model, selections) => {
	const result = cut.call(DeleteOperations, config, model, selections); // It sorts them in their list.
	if (result.commands.includes(null)) {
		sorted.set(result.commands, [...selections]);
	}
	return result;
};

const { executeCommands } = CommandExecutor;
CommandExecutor.executeCommands = (model, before, commands, reason) => {
	const cursors = sorted.get(commands);
	if (!cursors) {
		return executeCommands.call(CommandExecutor, model, before, commands, reason);
	}
	// The port follows such a cursor with a range in the text. It takes an id, and the ids decide about the order of
	// decorations with the same range.
	cursors.filter((_, i) => !commands[i]).forEach(cursor =>
		model._setTrackedRange(model._setTrackedRange(null, cursor, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges), null, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges));
	const offsets = cursors.map(cursor => model.getOffsetAt(cursor.getPosition()));
	const push = model.pushEditOperations;
	const restore = () => delete (model as Partial<ITextModel>).pushEditOperations;
	model.pushEditOperations = (selections, edits, compute, ...rest) => {
		restore();
		return push.call(model, selections, edits, changes => {
			const after = compute(changes);
			return after && after.map((selection, i) => commands[i] ? selection : Selection.fromPositions(model.getPositionAt(follow(offsets[i], changes))));
		}, ...rest);
	};
	try {
		return executeCommands.call(CommandExecutor, model, before, commands, reason);
	} finally {
		restore();
	}
};

/** Where a character is after the changes. */
function follow(offset: number, changes: IValidEditOperation[]): number {
	let result = offset;
	for (const { textChange: { oldPosition, oldText, newText } } of changes) {
		if (oldPosition < offset) {
			result += Math.min(newText.length, offset - oldPosition) - Math.min(oldText.length, offset - oldPosition);
		}
	}
	return result;
}
