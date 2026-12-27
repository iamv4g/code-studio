import { errorHandler } from '../../upstream/src/vs/base/common/errors.js';
import { Event } from '../../upstream/src/vs/base/common/event.js';
import { IDisposable } from '../../upstream/src/vs/base/common/lifecycle.js';
import { IViewZone, IViewZoneChangeAccessor } from '../../upstream/src/vs/editor/browser/editorBrowser.js';
import { ViewZones } from '../../upstream/src/vs/editor/browser/viewParts/viewZones/viewZones.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { IModelContentChangedEvent } from '../../upstream/src/vs/editor/common/textModelEvents.js';
import { ViewEventHandler } from '../../upstream/src/vs/editor/common/viewEventHandler.js';
import * as view from '../../upstream/src/vs/editor/common/viewEvents.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { ViewContext } from '../../upstream/src/vs/editor/common/viewModel/viewContext.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { IColorTheme, IThemeService } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { createConfigurations, createModel } from './cursorSetup.js';
import { Configuration, correct } from './viewModel.js';

/** What is given for a zone: null where nothing is. */
interface Place { line: number; column: number | null; affinity: PositionAffinity | null }
interface Size { lines: number | null; pixels: number | null; minWidth: number | null; ordinal: number | null }

type Change =
	| { kind: 'add'; place: Place; size: Size; showsInHiddenArea: boolean; sendsClicksToText: boolean }
	| { kind: 'addAgain' | 'remove'; zone: number }
	| { kind: 'move'; zone: number; place: Place }
	| { kind: 'update'; zone: number; size: Size };

interface Step {
	kind: 'zones' | 'edit' | 'undo' | 'hide' | 'inject' | 'configure' | 'value';
	numbers: number[];
	text: string;
	settings: Record<string, unknown>;
	changes: Change[];
	fails: boolean;
	probes: number[];
}

interface Input {
	text: string;
	tabSize: number;
	settings: Record<string, unknown>;
	steps: Step[];
}

/** A zone with what upstream leaves to its owner: its id, and the end of its line if it is behind that. */
interface OwnedZone extends IViewZone {
	id: string | null;
	lineEnd: number;
}

const element = () => ({ style: {}, setAttribute() { }, removeAttribute() { }, appendChild() { }, remove() { } }) as unknown as HTMLElement;

export function viewZones(input: Input): unknown {
	const model = createModel(input.text, createConfigurations({}), { tabSize: input.tabSize });
	const { document } = globalThis;
	globalThis.document = { createElement: element } as unknown as Document;
	const editor = new Editor(model, input);
	const unexpectedErrorHandler = errorHandler.getUnexpectedErrorHandler();
	errorHandler.setUnexpectedErrorHandler(() => editor.log.push('unexpected'));
	try {
		return input.steps.map(step => editor.perform(step));
	} finally {
		editor.dispose();
		model.dispose();
		errorHandler.setUnexpectedErrorHandler(unexpectedErrorHandler);
		globalThis.document = document;
	}
}

class Editor extends ViewEventHandler {
	log: unknown[] = [];
	private readonly configuration: Configuration;
	private readonly viewModel: ViewModel;
	private readonly viewZones: ViewZones;
	private readonly zones: OwnedZone[] = [];
	private injected: string[] = [];
	private readonly textListener: IDisposable;

	constructor(private readonly model: TextModel, input: Input) {
		super();
		this.configuration = new Configuration(input.settings, () => { });
		const factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
		const configuration = this.configuration as unknown as IEditorConfiguration;
		this.viewModel = new ViewModel(
			1, configuration, model, factory, factory, () => { throw new Error('No animation'); }, createConfigurations({}),
			{ onDidColorThemeChange: Event.None } as unknown as IThemeService, { setVisibleLines() { } }, { batchChanges: callback => callback() },
		);
		correct(this.viewModel);
		this.viewModel.viewLayout.setMaxLineWidth(40);
		this.viewZones = new ViewZones(new ViewContext(configuration, { type: 'dark' } as unknown as IColorTheme, this.viewModel));
		this.viewModel.addViewEventHandler(this);
		this.textListener = model.onDidChangeContent(event => this.followText(event));
	}

	override dispose(): void {
		this.textListener.dispose();
		this.viewModel.removeViewEventHandler(this);
		this.viewZones.dispose();
		this.viewModel.dispose();
		super.dispose();
	}

	override handleEvents(events: view.ViewEvent[]): void {
		this.log.push(...events.filter(event => event.type === view.ViewEventType.ViewZonesChanged).map(() => 'zones'));
	}

	perform(step: Step): unknown {
		this.log = [];
		this.run(step);
		const log = [...this.log];
		this.placeAgain();
		// In the port zones are placed also when the text changes, and upstream has no event of its own then.
		return [step.kind === 'zones' ? log : null, this.describe(step.probes)];
	}

	private run({ kind, numbers, text, settings, changes, fails }: Step): void {
		const { model, viewModel } = this;
		const [first, second, third] = numbers;
		switch (kind) {
			case 'zones':
				this.log.push(this.viewZones.changeViewZones(accessor => {
					changes.forEach(change => this.change(accessor, change));
					if (fails) {
						throw new Error('fails');
					}
				}));
				return;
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

	private change(accessor: IViewZoneChangeAccessor, change: Change): void {
		if (change.kind === 'add') {
			const { showsInHiddenArea, sendsClicksToText } = change;
			const zone = { domNode: element(), id: null, lineEnd: 0, showInHiddenAreas: showsInHiddenArea, suppressMouseDown: sendsClicksToText } as unknown as OwnedZone;
			this.zones.push(zone);
			this.setPlace(zone, change.place);
			this.setSize(zone, change.size);
			this.add(accessor, zone);
			return;
		}
		const zone = this.zones[change.zone % this.zones.length];
		if (zone === undefined) {
			return;
		}
		if (change.kind === 'addAgain') {
			if (zone.id === null) {
				this.add(accessor, zone);
			}
			return;
		}
		if (zone.id === null) {
			accessor.removeZone('no zone');
			return;
		}
		switch (change.kind) {
			case 'remove':
				accessor.removeZone(zone.id);
				zone.id = null;
				return;
			case 'move': this.setPlace(zone, change.place); break;
			case 'update': this.setSize(zone, change.size); break;
		}
		accessor.layoutZone(zone.id);
		this.validate(zone);
	}

	private add(accessor: IViewZoneChangeAccessor, zone: OwnedZone): void {
		zone.id = accessor.addZone(zone);
		this.validate(zone);
	}

	private setPlace(zone: OwnedZone, { line, column, affinity }: Place): void {
		zone.afterLineNumber = line;
		zone.afterColumn = column ?? undefined;
		zone.afterColumnAffinity = affinity ?? undefined;
	}

	private setSize(zone: OwnedZone, { lines, pixels, minWidth, ordinal }: Size): void {
		if (lines !== null || pixels !== null) {
			zone.heightInLines = lines ?? undefined;
			zone.heightInPx = pixels ?? undefined;
		}
		zone.minWidthInPx = minWidth ?? zone.minWidthInPx;
		zone.ordinal = ordinal ?? zone.ordinal;
	}

	/** The number of a zone is its owner's to correct, which the port does by itself. */
	private followText({ changes, isFlush, isEolChange }: IModelContentChangedEvent): void {
		for (const zone of this.zones) {
			if (zone.id === null || zone.afterLineNumber === 0 || isEolChange) {
				continue;
			}
			for (const { range, text } of isFlush ? [] : changes) {
				const { startLineNumber, startColumn, endLineNumber, endColumn } = range;
				const lines = text.split(/\r\n|\r|\n/);
				const line = zone.afterLineNumber;
				const place = new Position(line, zone.afterColumn ?? zone.lineEnd);
				let column = place.column;
				if (place.isBefore(range.getStartPosition())) {
					continue;
				}
				if (range.isEmpty() && place.equals(range.getStartPosition())) {
					// What is typed there comes behind the zone, but is a part of the line.
					column += zone.afterColumn === undefined ? lines[0].length : 0;
				} else if (place.isBefore(range.getEndPosition())) {
					// It keeps its line and column, but not behind the text that is not new.
					let lastLine = startLineNumber + lines.length - 1;
					let lastColumn = lines.at(-1)!.length + (lines.length === 1 ? startColumn : 1);
					if (lastColumn === 1 && lastLine > 1 && (lines.length > 1 || endLineNumber > startLineNumber)) {
						lastLine--;
						lastColumn = Number.MAX_SAFE_INTEGER;
					}
					if (line > lastLine || line === lastLine && column > lastColumn) {
						zone.afterLineNumber = lastLine;
						column = lastColumn;
					}
					column = zone.afterColumn === undefined ? Number.MAX_SAFE_INTEGER : column;
				} else {
					zone.afterLineNumber += lines.length - 1 - (endLineNumber - startLineNumber);
					if (line === endLineNumber) {
						column += lines.at(-1)!.length - endColumn + (lines.length === 1 ? startColumn : 1);
					}
				}
				if (zone.afterColumn === undefined) {
					zone.lineEnd = column;
				} else {
					zone.afterColumn = column;
				}
			}
			this.validate(zone);
		}
	}

	/** Its place in the text, which it is counted from the next time. */
	private validate(zone: OwnedZone): void {
		if (zone.afterLineNumber === 0) {
			return;
		}
		const { model } = this;
		const place = model.validatePosition(new Position(zone.afterLineNumber, zone.afterColumn ?? 1));
		zone.afterLineNumber = place.lineNumber;
		if (zone.afterColumn === undefined) {
			zone.lineEnd = model.getLineMaxColumn(place.lineNumber);
		} else {
			zone.afterColumn = place.column;
		}
	}

	private placeAgain(): void {
		const { viewLayout } = this.viewModel;
		const zones = this.zones.filter(({ id }) => id !== null);
		// It reads the order and the least width of a zone only once, and sorts only what it lays out together.
		const lines = viewLayout['_linesLayout'];
		for (const { id, ordinal, afterColumn } of zones) {
			lines['_arr'].find(whitespace => whitespace.id === id)!.ordinal = ordinal ?? afterColumn ?? 10000;
		}
		this.viewZones.changeViewZones(accessor => zones.forEach(({ id }) => accessor.layoutZone(id!)));
		const width = lines.getWhitespaceMinWidth();
		for (const { id, minWidthInPx } of zones) {
			lines['_arr'].find(whitespace => whitespace.id === id)!.minWidth = minWidthInPx ?? 0;
		}
		lines['_minWidth'] = -1;
		if (lines.getWhitespaceMinWidth() !== width) {
			viewLayout['_updateContentWidth']();
		}
	}

	private describe(probes: number[]): unknown {
		const { viewModel, viewZones } = this;
		const { viewLayout } = viewModel;
		const spaces = viewLayout['_linesLayout']['_arr'].map(({ id, afterLineNumber, ordinal, height }) =>
			({ zone: this.zones.findIndex(zone => zone.id === id), afterLineNumber, ordinal, height, isHidden: viewZones['_zones'][id].isInHiddenArea, id }));
		// Those with the same line and the same ordinal can stand in either order.
		const isTie = (a: { afterLineNumber: number; ordinal: number }, b: { afterLineNumber: number; ordinal: number }) => a.afterLineNumber === b.afterLineNumber && a.ordinal === b.ordinal;
		for (let i = 1; i < spaces.length; i++) {
			for (let k = i; k > 0 && isTie(spaces[k], spaces[k - 1]) && spaces[k].zone < spaces[k - 1].zone; k--) {
				[spaces[k], spaces[k - 1]] = [spaces[k - 1], spaces[k]];
			}
		}
		return [
			viewModel.getLineCount(), viewLayout.getScrollHeight(), viewLayout.getScrollWidth(),
			spaces.map(({ zone, afterLineNumber, ordinal, height, isHidden }) => [zone, afterLineNumber, ordinal, height, isHidden]),
			this.zones.filter(({ id }) => id !== null).map(({ afterLineNumber, afterColumn }) => [afterLineNumber, afterColumn ?? null]),
			probes.map(probe => {
				const found = viewLayout.getWhitespaceAtVerticalOffset(probe % (viewLayout.getScrollHeight() + 1));
				if (found === null) {
					return null;
				}
				// Which one it is depends on their order.
				const space = spaces.find(({ id }) => id === found.id)!;
				const isAlone = spaces.filter(other => isTie(space, other)).length === 1;
				return [found.afterLineNumber, ...isAlone ? [viewZones.shouldSuppressMouseDownOnViewZone(found.id)] : []];
			}),
		];
	}
}
