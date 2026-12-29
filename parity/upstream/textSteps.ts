import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { IModelContentChange } from '../../upstream/src/vs/editor/common/model/mirrorTextModel.js';
import { IModelContentChangedEvent } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { Event } from '../../upstream/src/vs/base/common/event.js';
import { IThemeService } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations } from './cursorSetup.js';
import { Configuration, correct } from './viewModel.js';

/** What happens to a text in an editor that shows something beside it. `parity/lib/text_steps.dart` has the same. */
export interface TextStep {
	kind: 'edit' | 'undo' | 'hide' | 'inject' | 'configure' | 'value';
	numbers: number[];
	text: string;
	settings: Record<string, unknown>;
}

/** The view model of a text whose options can change. */
export function createChangingViewModel(model: TextModel, configuration: Configuration): ViewModel {
	const factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
	const viewModel = new ViewModel(
		1, configuration as unknown as IEditorConfiguration, model, factory, factory, () => { throw new Error('No animation'); }, createConfigurations({}),
		{ onDidColorThemeChange: Event.None } as unknown as IThemeService, { setVisibleLines() { } }, { batchChanges: callback => callback() },
	);
	correct(viewModel);
	return viewModel;
}

export class TextSteps {
	private injected: string[] = [];

	constructor(private readonly model: TextModel, private readonly viewModel: ViewModel, private readonly configuration: Configuration) { }

	run({ kind, numbers, text, settings }: TextStep): void {
		const { model, viewModel } = this;
		const [first, second, third] = numbers;
		switch (kind) {
			case 'edit': {
				const offsets = numbers.map(number => number % (model.getValueLength() + 1)).sort((a, b) => a - b);
				model.pushEditOperations(null, Array.from({ length: offsets.length >> 1 }, (_, i) => i)
					.filter(i => i === 0 || offsets[2 * i] > offsets[2 * i - 1])
					.map(i => ({
						range: Range.fromPositions(model.getPositionAt(offsets[2 * i]), model.getPositionAt(first % 3 === 0 ? offsets[2 * i + 1] : offsets[2 * i])),
						text: i % 2 === 0 ? text : 'x',
					})), () => null);
				return;
			}
			case 'undo': return void model.undo();
			case 'hide':
				return void viewModel.setHiddenAreas(Array.from({ length: (numbers.length - 1) >> 1 }, (_, i) => {
					const from = 1 + numbers[2 * i + 1] % model.getLineCount();
					return new Range(from, 1, from + numbers[2 * i + 2] % 4, 1);
				}).sort(Range.compareRangesUsingStarts), undefined, true);
			case 'inject':
				this.injected = model.deltaDecorations(this.injected, numbers.map(number => ({
					range: Range.fromPositions(model.getPositionAt(number % (model.getValueLength() + 1))),
					options: { description: 'injected', showIfCollapsed: true, after: { content: '123'.substring(number % 3) } },
				})));
				return;
			case 'configure':
				// Both have to hide the same lines before all are made anew.
				viewModel.setHiddenAreas(viewModel.getHiddenAreas(), undefined, true);
				return void this.configuration.update(settings, 40 + first % 200, second % 2 === 0 ? 10 + third % 20 : 19);
			case 'value': return void model.setValue(text);
		}
	}
}

/** A place in the text. Behind a whole line the column is that of its end, as far as that is known. */
export interface Anchor {
	line: number;
	column: number;
	readonly isBehindLine: boolean;
	/** It stands for a whole line, and goes with its text when that is put behind another line and parted from it again. */
	readonly isForLine?: boolean;
}

/** One change for a deletion and what is put or deleted right in front of it, also if that is new lines behind the line in front. */
function joinChanges(changes: IModelContentChange[], eol: string): IModelContentChange[] {
	const result: IModelContentChange[] = [];
	for (const above of changes) {
		const below = result.at(-1);
		const between = below?.text === '' ? below.rangeOffset - above.rangeOffset - above.rangeLength : undefined;
		if (between === 0 && (above.rangeLength === 0 || above.text === '')) {
			result[result.length - 1] = {
				range: Range.plusRange(above.range, below!.range), rangeOffset: above.rangeOffset,
				rangeLength: above.rangeLength + below!.rangeLength, text: above.text,
			};
		} else if (between === eol.length && below!.range.startColumn === 1 && below!.range.endLineNumber > below!.range.startLineNumber && above.rangeLength === 0 && above.text.startsWith(eol)) {
			result[result.length - 1] = { ...below!, text: above.text.substring(eol.length) + eol };
		} else {
			result.push(above);
		}
	}
	return result;
}

/** The number of a place is its owner's to correct, which the port does by itself. */
export function followText(anchor: Anchor, event: IModelContentChangedEvent, model: TextModel): void {
	const changes = event.isFlush ? [] : joinChanges(event.changes, model.getEOL());
	for (const [i, { range, text }] of changes.entries()) {
		const { startLineNumber, startColumn, endLineNumber, endColumn } = range;
		const lines = text.split(/\r\n|\r|\n/);
		const { line } = anchor;
		const place = new Position(line, anchor.column);
		const isParted = anchor.isForLine && anchor.column > 1 && range.isEmpty();
		if (place.isBefore(range.getStartPosition()) || place.equals(range.getStartPosition()) && !anchor.isBehindLine && !isParted) {
			// Nothing in front of it has changed.
			continue;
		}
		if (range.isEmpty() && place.equals(range.getStartPosition()) && !isParted) {
			// What is typed behind a line is a part of it.
			anchor.column += lines[0].length;
		} else if (place.isBefore(range.getEndPosition())) {
			// It keeps its line and column, but not behind the text that is not new.
			let lastLine = startLineNumber + lines.length - 1;
			let lastColumn = lines.at(-1)!.length + (lines.length === 1 ? startColumn : 1);
			// How the changes above move that line in the text, which has them all.
			const linesAbove = () => changes.slice(i + 1).reduce((sum, { range, text }) => sum + text.split(/\r\n|\r|\n/).length - 1 - (range.endLineNumber - range.startLineNumber), 0);
			if (!anchor.isForLine && lastColumn === 1 && lastLine > 1 && endLineNumber > startLineNumber && (lines.length > 1 || model.getLineLength(lastLine + linesAbove()) > 0)) {
				lastLine--;
				lastColumn = Number.MAX_SAFE_INTEGER;
			}
			if (line > lastLine || line === lastLine && anchor.column > lastColumn) {
				anchor.line = lastLine;
				anchor.column = lastColumn;
			}
			anchor.column = anchor.isBehindLine ? Number.MAX_SAFE_INTEGER : anchor.column;
		} else {
			anchor.line += lines.length - 1 - (endLineNumber - startLineNumber);
			if (line === endLineNumber) {
				anchor.column += lines.at(-1)!.length - endColumn + (lines.length === 1 ? startColumn : 1);
			}
		}
	}
}
