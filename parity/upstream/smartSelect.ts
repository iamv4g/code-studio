import './browserStandIns.js';
import { CancellationToken } from '../../upstream/src/vs/base/common/cancellation.js';
import { Emitter } from '../../upstream/src/vs/base/common/event.js';
import { ICodeEditor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { EditorOption } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { CursorChangeReason } from '../../upstream/src/vs/editor/common/cursorEvents.js';
import { LanguageFeatureRegistry } from '../../upstream/src/vs/editor/common/languageFeatureRegistry.js';
import { SelectionRange, SelectionRangeProvider } from '../../upstream/src/vs/editor/common/languages.js';
import { ITextModel } from '../../upstream/src/vs/editor/common/model.js';
import { ILanguageFeaturesService } from '../../upstream/src/vs/editor/common/services/languageFeatures.js';
import { OutgoingViewModelEventKind } from '../../upstream/src/vs/editor/common/viewModelEventDispatcher.js';
import { BracketSelectionRangeProvider } from '../../upstream/src/vs/editor/contrib/smartSelect/browser/bracketSelections.js';
import { provideSelectionRanges, SmartSelectController } from '../../upstream/src/vs/editor/contrib/smartSelect/browser/smartSelect.js';
import { describeSelection } from './cursors.js';
import { createModel, createViewModel } from './cursorSetup.js';
import { createTwoLanguages, twoLanguageNames } from './indentation.js';

interface Input {
	lines: string[];
	eol: string;
	options: Record<string, unknown>;
	providers: number[][][];
	steps: [string, any][];
}

const configuration = { brackets: [['(', ')'], ['{', '}'], ['[', ']'], ['begin', 'end']] as [string, string][] };

/** Whether each bracket closes the last one that is open. */
function isBalanced(model: ITextModel): boolean {
	const open: string[] = [];
	for (let position = new Position(1, 1); ;) {
		const bracket = model.bracketPairs.findNextBracket(position);
		if (!bracket) {
			return open.length === 0;
		}
		if (bracket.bracketInfo.isOpeningBracket) {
			open.push(bracket.bracketInfo.bracketText);
		} else if (open.pop() !== bracket.bracketInfo.getOpeningBrackets()[0].bracketText) {
			return false;
		}
		position = bracket.range.getEndPosition();
	}
}

/**
 * Upstream counts each kind of bracket alone, so that `(a [b) c]` has two pairs that cross. The port takes the pairs that the
 * editor also colors; port/notes/cursor.md has the reason.
 */
const provide = BracketSelectionRangeProvider.prototype.provideSelectionRanges;
BracketSelectionRangeProvider.prototype.provideSelectionRanges = async function (model, positions) {
	if (isBalanced(model)) {
		return provide.call(this, model, positions);
	}
	return positions.map(position => {
		const bucket: SelectionRange[] = [];
		for (const { openingBracketRange: open, closingBracketRange: close } of model.bracketPairs.getBracketPairsInRange(Range.fromPositions(position)).toArray().reverse()) {
			if (close && open.getEndPosition().isBeforeOrEqual(position) && position.isBeforeOrEqual(close.getStartPosition())) {
				const all = Range.plusRange(open, close);
				bucket.push({ range: Range.fromPositions(open.getEndPosition(), close.getStartPosition()) }, { range: all });
				BracketSelectionRangeProvider['_addBracketLeading'](model, all, bucket);
			}
		}
		return bucket;
	});
};

/** Expands and shrinks the selections with upstream's own controller. */
export async function smartSelect(input: Input): Promise<unknown> {
	const service = createTwoLanguages([configuration, configuration]);
	const model = createModel(input.lines.join(input.eol), service, { languages: twoLanguageNames });
	const { configuration: editorConfiguration, viewModel } = createViewModel(model, input.options, service);
	viewModel.setHasFocus(true);
	const registry = new LanguageFeatureRegistry<SelectionRangeProvider>();
	const at = (line: number, column: number) => {
		const lineNumber = 1 + line % model.getLineCount();
		return new Position(lineNumber, 1 + column % model.getLineMaxColumn(lineNumber));
	};
	for (const ranges of input.providers) {
		registry.register('*', {
			provideSelectionRanges: (_, positions) => positions.map(() => ranges.map(([line, column, lines, endColumn]) => ({
				range: Range.fromPositions(at(line, column), at(line + lines, endColumn)),
			}))),
		});
	}
	const cursorPosition = new Emitter<void>();
	const registration = viewModel.onEvent(event => {
		if (event.kind === OutgoingViewModelEventKind.CursorStateChanged) {
			cursorPosition.fire();
		}
	});
	const options = editorConfiguration.options;
	const editor = {
		hasModel: () => true,
		getModel: () => model,
		getSelections: () => viewModel.getSelections(),
		setSelections: (selections: Selection[]) => viewModel.setSelections('api', selections, CursorChangeReason.NotSet),
		getOption: (option: EditorOption) => options.get(option),
		onDidChangeCursorPosition: cursorPosition.event,
	} as unknown as ICodeEditor;
	const controller = new SmartSelectController(editor, { selectionRangeProvider: registry } as unknown as ILanguageFeaturesService);
	const isReadOnly = options.get(EditorOption.readOnly);
	try {
		const results: unknown[] = [];
		for (const [kind, argument] of input.steps) {
			let failed = false;
			if (kind === 'type') {
				const ranges = await provideSelectionRanges(registry, model, viewModel.getSelections().map(selection => selection.getPosition()), options.get(EditorOption.smartSelect), CancellationToken.None);
				results.push(...ranges.map(ranges => ranges.map(String)));
			}
			try {
				switch (kind) {
					case 'select': viewModel.setSelections('api', (argument as number[][]).map(([line, column, endLine, endColumn]) =>
						Selection.fromPositions(model.validatePosition(at(line, column)), model.validatePosition(at(line + endLine, endColumn)))), CursorChangeReason.NotSet); break;
					case 'type': viewModel.type(argument, 'keyboard'); break;
					case 'undo': if (!isReadOnly) { model.undo(); } break;
					default: await controller.run(kind.endsWith('expand'));
				}
			} catch {
				failed = true;
			}
			results.push([failed, model.getValue(), viewModel.getSelections().map(describeSelection)]);
		}
		return results;
	} finally {
		controller.dispose();
		registration.dispose();
		viewModel.dispose();
		model.dispose();
	}
}
