import { ConfigurationChangedEvent, editorOptionsRegistry, IComputedEditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { CursorConfiguration, isQuote } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { CharacterPair } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { equals as arrayEquals } from '../../upstream/src/vs/base/common/arrays.js';
import { equals } from '../../upstream/src/vs/base/common/objects.js';
import { computeOptions, createConfigurations, createModel, EditorOption } from './cursorSetup.js';

/** The options that the port has, in its order. */
const settable = [
	'autoClosingBrackets', 'autoClosingComments', 'autoClosingDelete', 'autoClosingOvertype', 'autoClosingQuotes',
	'autoIndent', 'autoSurround', 'columnSelection', 'stickyTabStops', 'copyWithSyntaxHighlighting', 'emptySelectionClipboard',
	'multiCursorMergeOverlapping', 'multiCursorPaste', 'multiCursorLimit', 'overtypeOnPaste', 'readOnly', 'tabFocusMode',
	'trimWhitespaceOnDelete', 'useTabStops', 'wordBreak', 'wordSegmenterLocales', 'wordSeparators',
	'wordWrapBreakAfterCharacters', 'wordWrapBreakBeforeCharacters', 'wrapOnEscapedLineFeeds',
] as const;
const ported = [...settable, 'fontInfo', 'layoutInfo'] as const;

/** The names of `EditorAutoIndentStrategy`, which upstream computes from the names. */
const autoIndents = ['none', 'keep', 'brackets', 'advanced', 'full'];

interface Input {
	before: Record<string, unknown>;
	after: Record<string, unknown>;
	heights: number[];
	lineHeights: number[];
	clipboard: boolean;
	tabSize: number;
	indentSize: number | null;
	insertSpaces: boolean;
	brackets: CharacterPair[] | null;
	surrounding: CharacterPair[] | null;
	autoCloseBefore: string | null;
	blockComment: boolean;
	indentation: string;
	line: string;
}

/** As `EditorConfiguration` compares them. */
function changedOptions(a: IComputedEditorOptions, b: IComputedEditorOptions): ConfigurationChangedEvent | null {
	const changed: boolean[] = [];
	let any = false;
	for (const { id } of editorOptionsRegistry) {
		const [x, y] = [a.get(id), b.get(id)] as [unknown, unknown];
		changed[id] = !(Array.isArray(x) && Array.isArray(y) ? arrayEquals(x, y) : equals(x, y));
		any ||= changed[id];
	}
	return any ? new ConfigurationChangedEvent(changed) : null;
}

export function cursorConfiguration(input: Input): unknown {
	const environment = (i: number) => ({ height: input.heights[i], lineHeight: input.lineHeights[i], emptySelectionClipboard: input.clipboard });
	const options = computeOptions(input.before, environment(0));
	const changed = computeOptions({ ...input.before, ...input.after }, environment(1));
	const event = changedOptions(options, changed);

	const configurations = createConfigurations({
		comments: input.blockComment ? { blockComment: ['/*', '*/'] } : undefined,
		brackets: input.brackets ?? undefined,
		surroundingPairs: input.surrounding?.map(([open, close]) => ({ open, close })),
		autoCloseBefore: input.autoCloseBefore ?? undefined,
	});
	const model = createModel(input.line, configurations, input);
	const config = new CursorConfiguration('plaintext', model.getOptions(), { options } as any, configurations);
	const tokens = model.tokenization.getLineTokens(1);
	const layout = options.get(EditorOption.layoutInfo);
	const font = options.get(EditorOption.fontInfo);
	const columns = Array.from({ length: model.getLineMaxColumn(1) }, (_, i) => i + 1);
	const result = [
		settable.map(name => name === 'autoIndent' ? autoIndents[options.get(EditorOption[name])] : options.get(EditorOption[name])),
		[layout.width, layout.height, font.lineHeight, font.fontFamily],
		// The port has only these two of the layout. The others also follow the font.
		ported.map(name => name === 'layoutInfo'
			? (['width', 'height'] as const).some(side => layout[side] !== changed.get(EditorOption.layoutInfo)[side])
			: event !== null && event.hasChanged(EditorOption[name])),
		// Upstream leaves stickyTabStops out, which the port does not; see port/notes/cursor.md.
		event !== null && (CursorConfiguration.shouldRecreate(event) || event.hasChanged(EditorOption.stickyTabStops)),
		[
			config.readOnly, config.tabSize, config.indentSize, config.insertSpaces, config.stickyTabStops,
			config.pageSize, config.lineHeight, config.typicalHalfwidthCharacterWidth, config.useTabStops,
			config.trimWhitespaceOnDelete, config.wordSeparators, config.emptySelectionClipboard,
			config.multiCursorMergeOverlapping, config.multiCursorPaste,
			config.multiCursorLimit, config.autoClosingBrackets, config.autoClosingComments, config.autoClosingQuotes,
			config.autoClosingDelete, config.autoClosingOvertype, config.autoSurround, autoIndents[config.autoIndent],
			config.wordSegmenterLocales, config.overtypeOnPaste, config.blockCommentStartToken,
		],
		Object.entries(config.surroundingPairs),
		Object.keys(config.electricChars),
		[' ', '\t', ')', ';', 'a', '"', '😀', '', '}'].map(character => [
			config.shouldAutoCloseBefore.quote(character),
			config.shouldAutoCloseBefore.bracket(character),
			config.shouldAutoCloseBefore.comment(character),
		]),
		config.normalizeIndentation(input.indentation),
		[')', '}', 'd', 'x'].flatMap(character =>
			columns.map(column => config.onElectricCharacter(character, tokens, column)?.matchOpenBracket ?? null)),
		...['\'', '"', '`', 'a', '', '\'\''].map(isQuote),
	];
	model.dispose();
	return result;
}
