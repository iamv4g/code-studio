import './browserStandIns.js';
import { Event } from '../../upstream/src/vs/base/common/event.js';
import { ICodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditorExtensionsRegistry } from '../../upstream/src/vs/editor/browser/editorExtensions.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { ISingleEditOperation } from '../../upstream/src/vs/editor/common/core/editOperation.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { EditSources } from '../../upstream/src/vs/editor/common/textModelEditSource.js';
import { BracketMatchingController } from '../../upstream/src/vs/editor/contrib/bracketMatching/browser/bracketMatching.js';
import { ServicesAccessor } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { describeSelection } from './cursors.js';
import { createModel, createViewModel } from './cursorSetup.js';
import { createTwoLanguages, twoLanguageNames } from './indentation.js';

interface Input {
	lines: string[];
	eol: string;
	options: Record<string, unknown>;
	steps: [string, any][];
}

const configuration = { brackets: [['(', ')'], ['{', '}'], ['[', ']'], ['begin', 'end']] as [string, string][] };
const actions = new Map([...EditorExtensionsRegistry.getEditorActions()].map(action => [action.id, action]));

/**
 * Runs upstream's own actions one after the other. Each is asked for each cursor alone, and what it answers is then done for all at
 * once: with several cursors upstream removes the wrong brackets and loses cursors, see port/notes/cursor.md, "Brackets".
 */
export function bracketCommands(input: Input): unknown {
	const service = createTwoLanguages([configuration, configuration]);
	const model = createModel(input.lines.join(input.eol), service, { languages: twoLanguageNames });
	const { configuration: editorConfiguration, viewModel } = createViewModel(model, input.options, service);
	viewModel.setHasFocus(true);
	const isReadOnly = editorConfiguration.options.get(EditorOption.readOnly);

	const execute = (id: string, argument: unknown) => {
		const before = viewModel.getSelections();
		const after: (Selection | undefined)[] = [];
		const edits: ISingleEditOperation[] = [];
		before.forEach((selection, i) => {
			let controller: BracketMatchingController | undefined = undefined;
			const editor = {
				hasModel: () => true,
				getModel: () => model,
				getSelections: () => [selection],
				getOption: (option: EditorOption) => editorConfiguration.options.get(option),
				createDecorationsCollection: () => ({ set: () => { }, clear: () => { } }),
				onDidChangeCursorPosition: Event.None,
				onDidChangeModelContent: Event.None,
				onDidChangeModel: Event.None,
				onDidChangeModelLanguageConfiguration: Event.None,
				onDidChangeConfiguration: Event.None,
				onDidBlurEditorWidget: Event.None,
				onDidFocusEditorWidget: Event.None,
				setSelections: (selections: Selection[]) => { after[i] = selections[0]; },
				revealRange: () => { },
				pushUndoStop: () => { },
				executeEdits: (_: string, pair: ISingleEditOperation[]) => {
					if (!edits.some(edit => Range.equalsRange(edit.range, pair[0].range))) {
						edits.push(...pair);
					}
				},
				getContribution: () => controller,
			} as unknown as ICodeEditor;
			controller = new BracketMatchingController(editor);
			try {
				actions.get(id)!.run(undefined as unknown as ServicesAccessor, editor, argument);
			} finally {
				controller.dispose();
			}
		});
		if (after.some(selection => selection)) {
			viewModel.setSelections('api', before.map((selection, i) => after[i] ?? selection), CursorChangeReason.NotSet);
		}
		if (edits.length > 0 && !isReadOnly) {
			model.pushStackElement();
			viewModel.executeEdits(id, edits, () => null, EditSources.unknown({ name: id }));
			model.pushStackElement();
		}
	};

	try {
		return input.steps.map(([kind, argument]) => {
			let failed = false;
			try {
				switch (kind) {
					case 'select': viewModel.setSelections('api', (argument as number[][]).map(([line, column, endLine, endColumn]) => {
						const at = (line: number, column: number) => {
							const lineNumber = 1 + line % model.getLineCount();
							return model.validatePosition(new Position(lineNumber, 1 + column % model.getLineMaxColumn(lineNumber)));
						};
						return Selection.fromPositions(at(line, column), at(line + endLine, endColumn));
					}), CursorChangeReason.NotSet); break;
					case 'type': viewModel.type(argument, 'keyboard'); break;
					case 'undo': if (!isReadOnly) { model.undo(); } break;
					default: execute(kind, argument);
				}
			} catch {
				failed = true;
			}
			return [failed, model.getValue(), viewModel.getSelections().map(describeSelection)];
		});
	} finally {
		viewModel.dispose();
		model.dispose();
	}
}
