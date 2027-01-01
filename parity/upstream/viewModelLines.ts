import { Event } from '../../upstream/src/vs/base/common/event.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { ICoordinatesConverter } from '../../upstream/src/vs/editor/common/coordinatesConverter.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { TokenizationRegistry } from '../../upstream/src/vs/editor/common/languages.js';
import { IModelDecoration, IModelDecorationOptions, ITextModel, MinimapPosition, PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { InternalModelContentChangeEvent, ModelInjectedTextChangedEvent, RawContentChangedType } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { ViewLinesChangedEvent, ViewLinesDeletedEvent, ViewLinesInsertedEvent } from '../../upstream/src/vs/editor/common/viewEvents.js';
import { IViewModel } from '../../upstream/src/vs/editor/common/viewModel.js';
import { IViewDecorationsCollection } from '../../upstream/src/vs/editor/common/viewModel/inlineDecorations.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { ViewModelDecorations } from '../../upstream/src/vs/editor/common/viewModel/viewModelDecorations.js';
import { IViewModelLines, ViewModelLinesFromModelAsIs, ViewModelLinesFromProjectedModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelLines.js';
import { computeOptions, createConfigurations, createModel, EditorOption, EditorOptions } from './cursorSetup.js';
import { useRuleOfLastLine } from './guideRules.js';
import { describeViewLine } from './lineProjection.js';
import { tokenizer } from './viewDecorations.js';

interface Step {
	kind: number;
	numbers: number[];
	texts: string[];
	flags: number[];
	probes: number[];
	fold: number | null;
}

interface Input {
	text: string;
	asIs: boolean;
	tabSize: number;
	column: number;
	indent: number;
	options: Record<string, unknown>;
	steps: Step[];
}

const affinities = [PositionAffinity.Left, PositionAffinity.Right, PositionAffinity.None, PositionAffinity.LeftOfInjectedText, PositionAffinity.RightOfInjectedText];

export function viewModelLines(input: Input): unknown {
	const registration = TokenizationRegistry.register('plaintext', tokenizer);
	const model = createModel(input.text, createConfigurations({ brackets: [['{', '}'], ['(', ')']] }), { tabSize: input.tabSize });
	useRuleOfLastLine(model);
	const view = new View(model, input);
	try {
		return [view.describe([0, 1, 2, 3, 4, 5, 6, 7]), ...input.steps.map(step => view.perform(step))];
	} finally {
		view.dispose();
		model.dispose();
		registration.dispose();
	}
}

/** Applies the changes of the text as `viewModelImpl.ts` does. */
class View {
	private readonly factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
	private readonly fontInfo = computeOptions({}).get(EditorOption.fontInfo);
	private column: number;
	private indent: number;
	private events: unknown[] = [];
	private decorationIds: string[] = [];
	private foldIds: string[] = [];
	private readonly lines: IViewModelLines;
	private readonly converter: ICoordinatesConverter;
	private readonly decorations: ViewModelDecorations;

	constructor(private readonly model: TextModel, private readonly input: Input) {
		this.column = input.column;
		this.indent = input.indent;
		this.lines = input.asIs ? new ViewModelLinesFromModelAsIs(model) : new ViewModelLinesFromProjectedModel(
			1, model, this.factory, this.factory, this.fontInfo, model.getOptions().tabSize,
			this.indent % 2 === 0 ? 'simple' : 'advanced', this.column, this.indent, 'normal', false, true,
		);
		sortByIds(this.lines);
		this.converter = this.lines.createCoordinatesConverter();
		const configuration = { options: computeOptions(input.options), onDidChange: Event.None } as unknown as IEditorConfiguration;
		this.decorations = new ViewModelDecorations(1, model, configuration, this.lines, this.converter);
		model.registerViewModel(this as unknown as IViewModel);
		model.onDidChangeDecorations(() => this.decorations.onModelDecorationsChanged());
	}

	dispose(): void {
		this.model.unregisterViewModel(this as unknown as IViewModel);
		this.lines.dispose();
	}

	emitContentChangeEvent(): void { }

	onDidChangeContentOrInjectedText(e: InternalModelContentChangeEvent | ModelInjectedTextChangedEvent): void {
		const isContent = e instanceof InternalModelContentChangeEvent;
		const changes = isContent ? e.rawContentChangedEvent.changes : e.changes;
		const versionId = isContent ? e.rawContentChangedEvent.versionId : null;
		const computer = this.lines.createLineBreaksComputer();
		for (const change of changes) {
			if (change.changeType === RawContentChangedType.LinesInserted) {
				for (let i = 0; i < change.count; i++) {
					computer.addRequest(change.fromLineNumberPostEdit + i, null);
				}
			} else if (change.changeType === RawContentChangedType.LineChanged) {
				computer.addRequest(change.lineNumberPostEdit, null);
			}
		}
		const breaks = computer.finalize();
		let next = 0;
		for (const change of changes) {
			switch (change.changeType) {
				case RawContentChangedType.Flush:
					this.lines.onModelFlushed();
					this.decorations.reset();
					this.events.push('flush');
					break;
				case RawContentChangedType.LinesDeleted:
					this.log(this.lines.onModelLinesDeleted(versionId, change.fromLineNumber, change.toLineNumber));
					break;
				case RawContentChangedType.LinesInserted:
					this.log(this.lines.onModelLinesInserted(versionId, change.fromLineNumber, change.toLineNumber, breaks.slice(next, next += change.count)));
					break;
				case RawContentChangedType.LineChanged: {
					const [mappingChanged, changed, inserted, deleted] = this.lines.onModelLineChanged(versionId, change.lineNumber, breaks[next++]);
					this.events.push(mappingChanged);
					this.log(changed);
					this.log(inserted);
					this.log(deleted);
					break;
				}
			}
		}
		if (versionId !== null) {
			this.lines.acceptVersionId(versionId);
		}
		this.decorations.onLineMappingChanged();
	}

	private log(event: ViewLinesChangedEvent | ViewLinesInsertedEvent | ViewLinesDeletedEvent | null): void {
		this.events.push(
			event instanceof ViewLinesChangedEvent ? ['changed', event.fromLineNumber, event.count]
				: event && [event instanceof ViewLinesInsertedEvent ? 'inserted' : 'deleted', event.fromLineNumber, event.toLineNumber]
		);
	}

	perform({ kind, numbers, texts, flags, probes, fold }: Step): unknown {
		const { model, lines } = this;
		this.events = [];
		const pairs = Array.from({ length: numbers.length / 2 }, (_, i) => [numbers[2 * i], numbers[2 * i + 1]]);
		const positionAt = (number: number) => model.getPositionAt(number % (model.getValueLength() + 1));
		let changed: boolean | null = null;
		if (kind < 5) {
			const offsets = numbers.map(number => number % (model.getValueLength() + 1)).sort((a, b) => a - b);
			model.pushEditOperations(null, pairs.map((_, i) => ({
				range: Range.fromPositions(model.getPositionAt(offsets[2 * i]), model.getPositionAt(offsets[2 * i + 1])),
				text: texts[i % texts.length],
				forceMoveMarkers: flags[i] % 2 === 1,
				// Two that touch can count as one over the other.
			})).filter((_, i) => i === 0 || offsets[2 * i] > offsets[2 * i - 1]), () => null);
		} else if (kind === 5) {
			model.undo();
		} else if (kind < 10) {
			changed = this.setHiddenAreas(pairs.map(([line, count]) => {
				const from = 1 + line % model.getLineCount();
				return new Range(from, 1, from + count % 4, 1);
			}));
			this.decorations.onLineMappingChanged();
		} else if (kind < 13) {
			this.decorationIds = model.deltaDecorations(this.decorationIds, pairs.map(([from, to], i) => ({
				range: Range.fromPositions(positionAt(from), positionAt(to)),
				options: createOptions(flags[i]),
			})), flags[0] % 3);
		} else if (kind === 13) {
			this.normalizeHiddenAreas();
			model.updateOptions({ tabSize: 1 + flags[0] % 4 });
			changed = lines.setTabSize(model.getOptions().tabSize);
			this.decorations.onLineMappingChanged();
		} else if (kind === 14) {
			this.normalizeHiddenAreas();
			this.column = (flags[0] % 3 === 0 ? this.column : flags[0] % 14 - 1) || -1;
			this.indent = flags[1] % 4;
			changed = lines.setWrappingSettings(this.fontInfo, this.indent % 2 === 0 ? 'simple' : 'advanced', this.column, this.indent, 'normal', true);
			this.decorations.onLineMappingChanged();
		} else {
			model.setValue(texts.join('\n'));
		}
		if (fold !== null && model.getLineCount() > 1) {
			this.foldBelowInjectedText(fold);
		}
		return [changed, this.events, this.describe(probes)];
	}

	/** Hides a line below one that ends with injected text. The view has the decorations of the hidden line before that text. */
	private foldBelowInjectedText(number: number): void {
		const { model } = this;
		const line = 1 + number % (model.getLineCount() - 1);
		const column = 1 + Math.floor(number / 1000) % model.getLineMaxColumn(line + 1);
		this.foldIds = model.deltaDecorations(this.foldIds, [{
			range: new Range(line, 1, line, model.getLineMaxColumn(line)),
			options: { description: 'above', after: { content: 'injected'.repeat(1 + number % 4) } },
		}, {
			range: new Range(line + 1, column, line + 1, model.getLineMaxColumn(line + 1)),
			options: { description: 'hidden', inlineClassName: 'hidden' },
		}]);
		this.setHiddenAreas([new Range(line + 1, 1, line + 1, 1)]);
		this.decorations.onLineMappingChanged();
	}

	private normalizeHiddenAreas(): void {
		this.setHiddenAreas(this.lines.getHiddenAreas());
	}

	/** Also when only the areas are the same, but not the lines that are hidden. */
	private setHiddenAreas(ranges: Range[]): boolean {
		const areas = withoutHidingAll(this.model, ranges);
		if (this.lines.setHiddenAreas(areas)) {
			return true;
		}
		const visible = new Set<number>();
		for (let line = 1; line <= this.lines.getViewLineCount(); line++) {
			visible.add(this.converter.convertViewPositionToModelPosition(new Position(line, 1)).lineNumber);
		}
		const hidden = this.lines.getHiddenAreas();
		for (let line = 1; line <= this.model.getLineCount(); line++) {
			if (visible.has(line) === hidden.some(area => area.startLineNumber <= line && line <= area.endLineNumber)) {
				asIfOthersWereHidden(this.model, () => this.lines.setHiddenAreas(areas));
				return true;
			}
		}
		return false;
	}

	describe(probes: number[]): unknown {
		const { lines, decorations, input: { asIs } } = this;
		const count = lines.getViewLineCount();
		const lineAt = (probe: number) => 1 + probe % count;
		const [from, to] = [lineAt(probes[0]), lineAt(probes[1])].sort((a, b) => a - b);
		const needed = Array.from({ length: to - from + 1 }, (_, i) => ((probes[2] >> i % 8) & 3) !== 0);
		const active = lineAt(probes[3]);
		const linesRange = (from: number, to: number) => new Range(from, lines.getViewLineMinColumn(from), to, lines.getViewLineMaxColumn(to));
		const range = linesRange(from, to);
		const modelRange = lines.getDecorationsModelRange(range);
		const guide = lines.getActiveIndentGuide(active, from, to);
		const contents = [];
		for (let line = asIs ? 1 : 0; line <= (asIs ? count : count + 1); line++) {
			contents.push([
				lines.getViewLineContent(line), lines.getViewLineLength(line), lines.getViewLineMinColumn(line), lines.getViewLineMaxColumn(line),
				lines.getViewLineContinuesWithWrappedLine(line), lines.getLineIndentColumn(line),
			]);
		}
		return [
			lines.getHiddenAreas().map(String),
			...contents,
			lines.getViewLinesData(from, to, needed).map(data => data && describeViewLine(data)),
			describeViewLine(lines.getViewLineData(active)),
			this.getIndentGuides(from, to),
			[guide.startLineNumber, guide.endLineNumber, guide.indent],
			[null, new Position(active, 1 + probes[4] % lines.getViewLineMaxColumn(active))].flatMap(position => lines.getViewLinesBracketGuides(from, to, position, {
				includeInactive: (probes[5] & 1) === 0, horizontalGuides: (probes[5] >> 1) % 3, highlightActive: (probes[5] & 8) === 0,
			}).map(line => line.map(guide => [
				guide.visibleColumn, guide.column, guide.className, guide.horizontalLine && [guide.horizontalLine.top, guide.horizontalLine.endColumn],
			]))),
			modelRange && String(modelRange),
			[0, probes[6]].map(flags => describeModelDecorations(lines.getDecorationsInRange(
				range, flags % 3, (flags & 4) !== 0, (flags & 8) !== 0, (flags & 48) === 16, modelRange !== null && (flags & 48) === 32,
			))),
			...[2, 6].flatMap(last => [from, from + 1, from - 1, from + 3, from].map(first => Math.max(1, first)).map(first => [first, first + last])).filter(([_, end]) => end <= count).map(([start, end]) =>
				describeDecorations(decorations.getDecorationsViewportData(linesRange(start, end)))),
			describeDecorations(decorations.getDecorationsOnLine(active)),
			decorations.getMinimapDecorationsInRange(range).map(({ range }) => String(range)),
			this.describeConverter(probes),
		];
	}

	/**
	 * The guides of the indentation, without two mistakes of upstream that port/notes/view_model.md explains. It gives
	 * guides to the last part of a wrapped line without an indentation when that is the first line that is asked for;
	 * with one more line before it the answer is right. And it does not count the lines in which only injected text
	 * stands, so that all lines below have the guides of another one; then each line is asked for alone.
	 */
	private getIndentGuides(from: number, to: number): number[] {
		const { model, lines, converter, input: { asIs } } = this;
		const isCounted = (line: number) => {
			const { lineNumber } = converter.convertViewPositionToModelPosition(new Position(line, lines.getViewLineMinColumn(line)));
			const [start, end] = [1, model.getLineMaxColumn(lineNumber)].map(column => converter.getViewLineNumberOfModelPosition(lineNumber, column));
			return end - start + 1 === converter.getModelLineViewLineCount(lineNumber);
		};
		// The first line is found again from the text behind it, which can be in another part of the wrapped line.
		const isFound = (line: number) => {
			const { lineNumber, column } = converter.convertViewPositionToModelPosition(new Position(line, lines.getViewLineMinColumn(line)));
			return converter.getViewLineNumberOfModelPosition(lineNumber, column) === line;
		};
		const start = from > 1 && lines.getViewLineContinuesWithWrappedLine(from - 1) ? from - 1 : from;
		const numbers = Array.from({ length: to - from + 1 }, (_, i) => from + i);
		if (!asIs && !(isFound(start) && numbers.every(isCounted))) {
			return numbers.map(line => {
				let first = line;
				while (first > 1 && lines.getViewLineContinuesWithWrappedLine(first - 1)) {
					first--;
				}
				return line > first && lines.getViewLineMinColumn(line) === 1 ? 0 : lines.getViewLinesIndentGuides(first, first)[0];
			});
		}
		return lines.getViewLinesIndentGuides(start, to).slice(from - start);
	}

	private describeConverter(probes: number[]): unknown {
		const { model, lines, converter, input: { asIs } } = this;
		const modelPositions = [
			...probes.slice(0, 4).map(probe => model.getPositionAt(probe % (model.getValueLength() + 1))),
			new Position(1, 1),
			new Position(model.getLineCount() + 1, 3),
		];
		const viewPositions = probes.slice(3).map(probe => new Position(probe % (lines.getViewLineCount() + 2), Math.floor(probe / 7) % 20));
		let lastVisible = 0;
		for (let line = 1; line <= model.getLineCount(); line++) {
			if (converter.modelPositionIsVisible(new Position(line, 1))) {
				lastVisible = line;
			}
		}
		return [
			...modelPositions.map((position, index) => [
				converter.modelPositionIsVisible(position),
				converter.getModelLineViewLineCount(position.lineNumber),
				...(position.lineNumber <= model.getLineCount() ? [converter.getViewLineNumberOfModelPosition(position.lineNumber, position.column)] : []),
				...[undefined, ...affinities].map(affinity => [
					String(converter.convertModelPositionToViewPosition(position, affinity, index % 2 === 0)),
					...(position.lineNumber <= lastVisible ? [String(converter.convertModelPositionToViewPosition(position, affinity, false, true))] : []),
					String(converter.convertModelRangeToViewRange(Range.fromPositions(position), affinity)),
				]),
				String(converter.convertModelRangeToViewRange(Range.fromPositions(modelPositions[0], position))),
			]),
			...viewPositions.map((position, index) => [
				String(converter.convertViewPositionToModelPosition(position)),
				String(converter.convertViewRangeToModelRange(Range.fromPositions(viewPositions[0], position))),
				String(converter.validateViewPosition(position, modelPositions[index])),
				String(converter.validateViewPosition(position, converter.convertViewPositionToModelPosition(position))),
				String(converter.validateViewRange(Range.fromPositions(viewPositions[0], position), Range.fromPositions(modelPositions[0], modelPositions[index]))),
				...(!asIs || model.isValidRange(Range.fromPositions(position)) ? [
					lines.getInjectedTextAt(position)?.options.content ?? null,
					...affinities.map(affinity => String(lines.normalizePosition(position, affinity))),
				] : []),
			]),
		];
	}
}

function createOptions(flags: number): IModelDecorationOptions {
	const has = (bit: number) => (flags & bit) !== 0;
	return {
		description: String(flags),
		isWholeLine: has(1),
		inlineClassName: has(2) ? 'inline' : null,
		className: has(4) ? 'squiggly-error' : null,
		before: has(8) && has(16) ? { content: has(32) ? 'before' : 'x y', inlineClassName: has(64) ? 'injected' : null } : null,
		after: has(8) && has(32) ? { content: 'after' } : null,
		minimap: has(128) ? { color: '#ff0000', position: MinimapPosition.Inline } : null,
		glyphMarginClassName: has(256) ? 'glyph' : null,
		fontWeight: has(512) && has(1024) ? 'bold' : null,
		beforeContentClassName: has(1024) ? 'content' : null,
		showIfCollapsed: has(2048),
	};
}

/** With hidden lines it puts decorations of the same range in the order of their ids as texts, `b;10` before `b;9`. */
export function sortByIds(lines: IViewModelLines): void {
	const { getDecorationsInRange } = lines;
	const compareTexts = (a: string, b: string) => a < b ? -1 : a > b ? 1 : 0;
	lines.getDecorationsInRange = (range, ...rest) => {
		const decorations = getDecorationsInRange.call(lines, range, ...rest);
		return lines.getDecorationsModelRange(range)
			? decorations
			: decorations.sort((a, b) => Range.compareRangesUsingStarts(a.range, b.range) || a.id.length - b.id.length || compareTexts(a.id, b.id));
	};
}

/**
 * Upstream hides nothing anew when the areas are the same. To hide none in between would give the decorations of the
 * areas new ids, and the ids decide about the order of two decorations with the same range.
 */
export function asIfOthersWereHidden(model: TextModel, setHiddenAreas: () => void): void {
	const { getDecorationRange } = model;
	model.getDecorationRange = () => new Range(0, 0, 0, 0);
	try {
		setHiddenAreas();
	} finally {
		model.getDecorationRange = getDecorationRange;
	}
}

/** Upstream shows all lines when all would be hidden, but says that they have changed also when all were visible before. */
export function withoutHidingAll(model: ITextModel, areas: Range[]): Range[] {
	const lines = Array.from({ length: model.getLineCount() }, (_, i) => i + 1);
	const ranges = areas.map(area => model.validateRange(area));
	return lines.every(line => ranges.some(range => range.startLineNumber <= line && line <= range.endLineNumber)) ? [] : areas;
}

const describeModelDecorations = (decorations: IModelDecoration[]) =>
	decorations.map(({ id, ownerId, range, options }) => [id.split(';')[1], ownerId, String(range), options.description]);

export function describeDecorations({ decorations, inlineDecorations, hasVariableFonts }: IViewDecorationsCollection): unknown {
	return [
		...decorations.map(({ range, options }) => [String(range), options.description]),
		...inlineDecorations.map(line => line.map(({ range, inlineClassName, type }) => [String(range), inlineClassName, type])),
		hasVariableFonts,
	];
}
