import { ReplaceCommandWithOffsetCursorState } from '../../upstream/src/vs/editor/common/commands/replaceCommand.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CompositionOperation } from '../../upstream/src/vs/editor/common/cursor/cursorTypeEditOperations.js';
import { ICommand } from '../../upstream/src/vs/editor/common/editorCommon.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';

// VS Code leaves a composed text out at each cursor that has a selection. The port puts it
// in the place of the selection if it replaces no character beside the cursors, see
// port/notes/input.md. All comparisons take this rule.
type Compose = (model: ITextModel, selection: Selection, text: string, before: number, after: number, delta: number) => ICommand | null;
const operation = CompositionOperation as unknown as { _compositionType: Compose };
const compose = operation._compositionType;
operation._compositionType = (model, selection, text, before, after, delta) =>
	before === 0 && after === 0
		? new ReplaceCommandWithOffsetCursorState(selection, text, 0, delta)
		: compose.call(CompositionOperation, model, selection, text, before, after, delta);
