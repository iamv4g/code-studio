/** What the scenarios of the cursor stand on. `parity/lib/cursor_setup.dart` has the same. */
import { Event } from '../../upstream/src/vs/base/common/event.js';
import { migrateOptions } from '../../upstream/src/vs/editor/browser/config/migrateOptions.js';
import { IEditorConfiguration } from '../../upstream/src/vs/editor/common/config/editorConfiguration.js';
import { EditorOption, editorOptionsRegistry, EditorOptions, IComputedEditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { FontInfo } from '../../upstream/src/vs/editor/common/config/fontInfo.js';
import { ICoordinatesConverter } from '../../upstream/src/vs/editor/common/coordinatesConverter.js';
import { Position } from '../../upstream/src/vs/editor/common/core/position.js';
import { Range } from '../../upstream/src/vs/editor/common/core/range.js';
import { Selection } from '../../upstream/src/vs/editor/common/core/selection.js';
import { ICursorSimpleModel } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { ILanguageService } from '../../upstream/src/vs/editor/common/languages/language.js';
import { LanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { ILanguageConfigurationService, ResolvedLanguageConfiguration } from '../../upstream/src/vs/editor/common/languages/languageConfigurationRegistry.js';
import { ITextModel, PositionAffinity } from '../../upstream/src/vs/editor/common/model.js';
import { TextModel } from '../../upstream/src/vs/editor/common/model/textModel.js';
import { MonospaceLineBreaksComputerFactory } from '../../upstream/src/vs/editor/common/viewModel/monospaceLineBreaksComputer.js';
import { ViewModel } from '../../upstream/src/vs/editor/common/viewModel/viewModelImpl.js';
import { IInstantiationService } from '../../upstream/src/vs/platform/instantiation/common/instantiation.js';
import { IThemeService } from '../../upstream/src/vs/platform/theme/common/themeService.js';
import { UndoRedoService } from '../../upstream/src/vs/platform/undoRedo/common/undoRedoService.js';

/**
 * The selections in the order of their starts, with one in place of those that overlap.
 *
 * `DeleteOperations.cut` compares a start with an end. For other lists the result depends on the version of V8.
 */
export function mergeOverlapping(selections: readonly Selection[]): Selection[] {
	const merged: Selection[] = [];
	for (const next of selections.slice().sort(Range.compareRangesUsingStarts)) {
		const last = merged.at(-1);
		if (last && Position.isBefore(next.getStartPosition(), last.getEndPosition())) {
			merged[merged.length - 1] = Selection.fromPositions(last.getStartPosition(), last.plusRange(next).getEndPosition());
		} else {
			merged.push(next);
		}
	}
	return merged;
}

/** Creates a model in the first of `languages`, whose numbers in the tokens start at 1. */
export function createModel(text: string, configurations: ILanguageConfigurationService, { tabSize = 4, indentSize = null, insertSpaces = true, languages = ['plaintext'] }: { tabSize?: number; indentSize?: number | null; insertSpaces?: boolean; languages?: string[] } = {}): TextModel {
	const languageService = {
		languageIdCodec: { encodeLanguageId: (id: string) => languages.indexOf(id) + 1, decodeLanguageId: (id: number) => languages[id - 1] ?? 'null' },
		requestRichLanguageFeatures: () => { },
	} as unknown as ILanguageService;
	const instantiationService = {
		createInstance: (constructor: any, ...args: unknown[]) =>
			new constructor(...args, languageService, configurations, instantiationService, { supportsLanguage: () => false }),
	} as unknown as IInstantiationService;
	return new TextModel(text, languages[0], {
		tabSize,
		indentSize: indentSize ?? 'tabSize',
		insertSpaces,
		detectIndentation: false,
		trimAutoWhitespace: true,
		defaultEOL: 1,
		isForSimpleWidget: false,
		largeFileOptimizations: true,
		bracketPairColorizationOptions: { enabled: false, independentColorPoolPerBracketType: false },
	}, null, new UndoRedoService({} as any, { error: () => { } } as any), languageService, configurations, instantiationService);
}

const createFontInfo = (lineHeight: number) => new FontInfo({
	pixelRatio: 1,
	fontFamily: 'mockFont',
	fontWeight: 'normal',
	fontSize: 14,
	fontFeatureSettings: '"liga" off, "calt" off',
	fontVariationSettings: 'normal',
	lineHeight,
	letterSpacing: 1.5,
	isMonospace: true,
	typicalHalfwidthCharacterWidth: 10,
	typicalFullwidthCharacterWidth: 20,
	canUseHalfwidthRightwardsArrow: true,
	spaceWidth: 10,
	middotWidth: 10,
	wsmiddotWidth: 10,
	maxDigitWidth: 10,
}, true);

/** Validates and computes all options, as `EditorConfiguration` does, which needs a browser. */
export function computeOptions(settings: Record<string, unknown>, { height = 100, lineHeight = 19, emptySelectionClipboard = true }: { height?: number; lineHeight?: number; emptySelectionClipboard?: boolean } = {}): IComputedEditorOptions {
	settings = structuredClone(settings);
	migrateOptions(settings);
	const validated: unknown[] = [];
	for (const option of editorOptionsRegistry) {
		validated[option.id] = option.validate(option.name === '_never_' ? undefined : settings[option.name]);
	}
	const values: unknown[] = [];
	const options = { get: (id: EditorOption) => values[id] } as unknown as IComputedEditorOptions;
	const environment = {
		memory: null, outerWidth: 100, outerHeight: height, fontInfo: createFontInfo(lineHeight), extraEditorClassName: '',
		isDominatedByLongLines: false, viewLineCount: 1, lineNumbersDigitCount: 1, emptySelectionClipboard,
		pixelRatio: 1, tabFocusMode: validated[EditorOption.tabFocusMode] as boolean, inputMode: 'insert' as const, accessibilitySupport: 0,
		glyphMarginDecorationLaneCount: 1, editContextSupported: true,
	};
	for (const option of editorOptionsRegistry) {
		values[option.id] = (option as any).compute(environment, options, validated[option.id]);
	}
	return options;
}

export { EditorOption, EditorOptions };

/** Gives all languages the same configuration. */
export function createConfigurations(configuration: LanguageConfiguration): ILanguageConfigurationService {
	const resolved = new ResolvedLanguageConfiguration('plaintext', configuration);
	return { onDidChange: Event.None, getLanguageConfiguration: () => resolved } as unknown as ILanguageConfigurationService;
}

/** The view model of an editor whose options do not change, and which nobody sees. */
export function createViewModel(model: TextModel, settings: Record<string, unknown>, configurations: ILanguageConfigurationService, height = 100): { configuration: IEditorConfiguration; viewModel: ViewModel } {
	const configuration = {
		options: computeOptions(settings, { height }), onDidChange: Event.None, onDidChangeFast: Event.None, setModelLineCount() { }, setViewLineCount() { },
	} as unknown as IEditorConfiguration;
	const factory = new MonospaceLineBreaksComputerFactory(EditorOptions.wordWrapBreakBeforeCharacters.defaultValue, EditorOptions.wordWrapBreakAfterCharacters.defaultValue);
	const viewModel = new ViewModel(
		1, configuration, model, factory, factory, () => { throw new Error('No animation'); }, configurations,
		{ onDidColorThemeChange: Event.None } as unknown as IThemeService, { setVisibleLines() { } }, { batchChanges: callback => callback() },
	);
	return { configuration, viewModel };
}

/**
 * Shows at most `width` characters of the text in a line, and indents the lines that go on by `indent` columns, which
 * belong to no position.
 */
export class WrappedView implements ICursorSimpleModel, ICoordinatesConverter {
	/** The line of the text and the offsets in it of each line of the view. */
	private lines: [number, number, number][] = [];

	constructor(private readonly model: ITextModel, public width: number, private readonly indent: number, private readonly hasInjectedText = false) {
		this.update();
	}

	/** Has to be called after each edit. */
	update(): void {
		this.lines = [];
		for (let line = 1; line <= this.model.getLineCount(); line++) {
			const text = this.model.getLineContent(line);
			let start = 0;
			do {
				let end = Math.min(text.length, start + this.width);
				// Keeps the two halves of a character together.
				if (end < text.length && (text.charCodeAt(end) & 0xfc00) === 0xdc00) {
					end++;
				}
				this.lines.push([line, start, end]);
				start = end;
			} while (start < text.length);
		}
	}

	private indentOf(lineNumber: number): number {
		return this.lines[lineNumber - 1][1] === 0 ? 0 : this.indent;
	}

	private continues(lineNumber: number): boolean {
		return lineNumber < this.lines.length && this.lines[lineNumber][0] === this.lines[lineNumber - 1][0];
	}

	getLineCount(): number {
		return this.lines.length;
	}

	getLineContent(lineNumber: number): string {
		const [line, start, end] = this.lines[lineNumber - 1];
		return ' '.repeat(this.indentOf(lineNumber)) + this.model.getLineContent(line).substring(start, end);
	}

	getLineMinColumn(lineNumber: number): number {
		return this.indentOf(lineNumber) + 1;
	}

	getLineMaxColumn(lineNumber: number): number {
		return this.getLineContent(lineNumber).length + 1;
	}

	getLineFirstNonWhitespaceColumn(lineNumber: number): number {
		return this.getLineContent(lineNumber).search(/[^ \t]/) + 1;
	}

	getLineLastNonWhitespaceColumn(lineNumber: number): number {
		const text = this.getLineContent(lineNumber).replace(/[ \t]+$/, '');
		return text === '' ? 0 : text.length + 1;
	}

	private clip({ lineNumber, column }: Position): Position {
		const line = Math.max(1, Math.min(this.lines.length, lineNumber));
		return new Position(line, Math.max(this.getLineMinColumn(line), Math.min(this.getLineMaxColumn(line), column)));
	}

	normalizePosition(position: Position, affinity: PositionAffinity): Position {
		const { lineNumber: line, column } = position;
		if (this.hasInjectedText && line <= this.lines.length) {
			const toRight = affinity === PositionAffinity.Right || affinity === PositionAffinity.RightOfInjectedText;
			const end = this.getLineMaxColumn(line);
			if (line % 5 === 4 && column <= 3) {
				return toRight ? new Position(line, Math.min(3, end)) : new Position(line - 1, this.getLineMaxColumn(line - 1));
			}
			const from = 1 + (line * 5 + 1) % 4;
			const to = from + 1 + line % 3;
			if (to <= end && column >= from && column <= to) {
				const stays = affinity === PositionAffinity.None && column === to;
				return new Position(line, toRight || stays ? to : from);
			}
		}
		if (affinity === PositionAffinity.Left && this.indentOf(line) + 1 === column && this.lines[line - 1][1] > 0) {
			return new Position(line - 1, this.getLineMaxColumn(line - 1));
		}
		if (affinity === PositionAffinity.Right && column === this.getLineMaxColumn(line) && this.continues(line)) {
			return new Position(line + 1, this.getLineMinColumn(line + 1));
		}
		return position;
	}

	getLineIndentColumn(lineNumber: number): number {
		return this.lines[lineNumber - 1][1] === 0 ? this.model.getLineIndentColumn(this.lines[lineNumber - 1][0]) : 0;
	}

	convertViewPositionToModelPosition(viewPosition: Position): Position {
		const { lineNumber, column } = this.clip(viewPosition);
		const [line, start] = this.lines[lineNumber - 1];
		return this.model.validatePosition(new Position(line, start + column - this.indentOf(lineNumber)));
	}

	convertViewRangeToModelRange(viewRange: Range): Range {
		return Range.fromPositions(
			this.convertViewPositionToModelPosition(viewRange.getStartPosition()),
			this.convertViewPositionToModelPosition(viewRange.getEndPosition()),
		);
	}

	validateViewPosition(viewPosition: Position, expectedModelPosition: Position): Position {
		const position = this.clip(viewPosition);
		return this.convertViewPositionToModelPosition(position).equals(expectedModelPosition)
			? position
			: this.convertModelPositionToViewPosition(expectedModelPosition);
	}

	validateViewRange(viewRange: Range, expectedModelRange: Range): Range {
		return Range.fromPositions(
			this.validateViewPosition(viewRange.getStartPosition(), expectedModelRange.getStartPosition()),
			this.validateViewPosition(viewRange.getEndPosition(), expectedModelRange.getEndPosition()),
		);
	}

	convertModelPositionToViewPosition(modelPosition: Position, affinity?: PositionAffinity): Position {
		const position = this.model.validatePosition(modelPosition);
		const offset = position.column - 1;
		let i = this.lines.findIndex(([line]) => line === position.lineNumber);
		while (this.continues(i + 1) && (offset > this.lines[i][2] || offset === this.lines[i][2] && affinity !== PositionAffinity.Left)) {
			i++;
		}
		return new Position(i + 1, offset - this.lines[i][1] + this.indentOf(i + 1) + 1);
	}

	convertModelRangeToViewRange(modelRange: Range): Range {
		return Range.fromPositions(
			this.convertModelPositionToViewPosition(modelRange.getStartPosition()),
			this.convertModelPositionToViewPosition(modelRange.getEndPosition()),
		);
	}

	modelPositionIsVisible(): boolean {
		return true;
	}

	getModelLineViewLineCount(modelLineNumber: number): number {
		return this.lines.filter(([line]) => line === modelLineNumber).length;
	}

	getViewLineNumberOfModelPosition(modelLineNumber: number, modelColumn: number): number {
		return this.convertModelPositionToViewPosition(new Position(modelLineNumber, modelColumn)).lineNumber;
	}
}
