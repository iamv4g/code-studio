import { ConfigurationChangedEvent, editorOptionsRegistry, IComputedEditorOptions } from '../../upstream/src/vs/editor/common/config/editorOptions.js';
import { CursorConfiguration, isQuote } from '../../upstream/src/vs/editor/common/cursorCommon.js';
import { CharacterPair } from '../../upstream/src/vs/editor/common/languages/languageConfiguration.js';
import { equals as arrayEquals } from '../../upstream/src/vs/base/common/arrays.js';
import { equals } from '../../upstream/src/vs/base/common/objects.js';
import { computeOptions, createConfigurations, createModel, EditorOption } from './cursorSetup.js';

/** The options that the port has, in its order. It has the effective ones in place of those of the settings. */
export const settable = [
	'accessibilitySupport', 'accessibilityPageSize', 'allowVariableLineHeights', 'ariaLabel', 'ariaRequired', 'allowVariableFontsInAccessibilityMode', 'effectiveAllowVariableFonts',
	'autoClosingBrackets', 'autoClosingComments', 'autoClosingDelete', 'autoClosingOvertype', 'autoClosingQuotes',
	'autoIndent', 'autoIndentOnPaste', 'autoIndentOnPasteWithinString', 'autoSurround', 'columnSelection', 'smartSelect', 'matchBrackets', 'comments', 'find', 'folding',
	'foldingStrategy', 'foldingHighlight', 'foldingImportsByDefault', 'foldingMaximumRegions', 'unfoldOnClickAfterEndOfLine',
	'fontFamily', 'fontLigatures', 'fontSize', 'fontVariations', 'fontWeight', 'effectiveFullwidthCharacterWidth', 'glyphMargin', 'guides', 'hideCursorInOverviewRuler', 'hover', 'letterSpacing',
	'lineDecorationsWidth', 'lineHeight', 'lineNumbers',
	'lineNumbersMinChars', 'minimap', 'stickyScroll', 'stickyTabStops', 'copyWithSyntaxHighlighting',
	'cursorBlinking', 'cursorHeight', 'cursorSmoothCaretAnimation', 'overtypeCursorStyle', 'effectiveCursorStyle', 'cursorSurroundingLines',
	'cursorSurroundingLinesStyle', 'cursorWidth', 'disableMonospaceOptimizations', 'experimentalWhitespaceRendering', 'renderControlCharacters', 'renderFinalNewline', 'renderLineHighlight', 'renderLineHighlightOnlyWhenFocus', 'renderWhitespace', 'revealHorizontalRightPadding', 'stopRenderingLineAfter',
	'emptySelectionClipboard',
	'multiCursorMergeOverlapping', 'multiCursorPaste', 'multiCursorLimit', 'occurrencesHighlight', 'occurrencesHighlightDelay', 'occurrencesHighlightFromAllProviders', 'multiCursorModifier', 'doubleClickSelectsBlock', 'scrollOnMiddleClick', 'selectionClipboard', 'selectionHighlight', 'selectionHighlightMaxLength', 'selectionHighlightMultiline', 'selectOnLineNumbers', 'selectedTextMatchMode', 'overtypeOnPaste', 'overviewRulerBorder', 'overviewRulerLanes', 'padding', 'quickSuggestions', 'quickSuggestionsDelay', 'acceptSuggestionOnCommitCharacter', 'acceptSuggestionOnEnter', 'snippetSuggestions', 'suggest', 'suggestFontSize', 'suggestLineHeight', 'suggestOnTriggerCharacters', 'suggestSelection', 'tabCompletion', 'readOnly',
	'renderValidationDecorations', 'roundedSelection', 'rulers', 'scrollbar',
	'scrollBeyondLastLine', 'scrollBeyondLastColumn', 'showFoldingControls', 'smoothScrolling',
	'mouseStyle', 'mouseWheelScrollSensitivity', 'fastScrollSensitivity', 'mouseWheelZoom', 'scrollPredominantAxis', 'inertialScroll', 'tabFocusMode',
	'trimWhitespaceOnDelete', 'unicodeHighlighting', 'useTabStops', 'wordBreak', 'wordSegmenterLocales', 'wordSeparators',
	'wordWrap', 'wordWrapBreakAfterCharacters', 'wordWrapBreakBeforeCharacters', 'wordWrapColumn', 'wordWrapIndicator',
	'wordWrapOverride1', 'wordWrapOverride2', 'wrapOnEscapedLineFeeds', 'wrappingIndent', 'wrappingStrategy',
] as const;
export const ported = [...settable, 'fontInfo', 'layoutInfo'] as const;

// Upstream takes the default of `filterGraceful` if `snippetsPreventQuickSuggestions` is missing; see port/notes/suggest.md.
const suggest = editorOptionsRegistry.find(({ name }) => name === 'suggest')!;
const validate = suggest.validate;
suggest.validate = function (input: any) {
	const value: any = validate.call(this, input);
	return input && typeof input === 'object' && input.snippetsPreventQuickSuggestions === undefined
		? { ...value, snippetsPreventQuickSuggestions: false } : value;
};

/** The names of `EditorAutoIndentStrategy`, which upstream computes from the names. */
const autoIndents = ['none', 'keep', 'brackets', 'advanced', 'full'];

/** The names in the port of `TextEditorCursorBlinkingStyle` and `TextEditorCursorStyle`. */
const cursorBlinkings = ['hidden', 'blink', 'smooth', 'phase', 'expand', 'solid'];
const cursorStyles = ['', 'line', 'block', 'underline', 'lineThin', 'blockOutline', 'underlineThin'];

/** The value of an option as the port gives it. Of an object it has these parts. */
export function describeOption(options: IComputedEditorOptions, name: typeof settable[number]): unknown {
	const value = options.get(EditorOption[name]);
	const pick = (...parts: string[]) => parts.map(part => (value as unknown as Record<string, unknown>)[part]);
	switch (name) {
		case 'accessibilitySupport': return ['unknown', 'disabled', 'enabled'][value as number];
		// The port has null for the usual name, which can have a translation.
		case 'ariaLabel': return value === 'Editor content' ? null : value;
		case 'cursorBlinking': return cursorBlinkings[value as number];
		case 'effectiveCursorStyle':
		case 'overtypeCursorStyle': return cursorStyles[value as number];
		case 'autoIndent': return autoIndents[value as number];
		case 'guides': return pick('bracketPairs', 'bracketPairsHorizontal', 'highlightActiveBracketPair', 'indentation', 'highlightActiveIndentation');
		case 'hover': return pick('enabled', 'delay', 'hidingDelay', 'sticky', 'above', 'showLongLineWarning');
		case 'comments': return pick('insertSpace', 'ignoreEmptyLines');
		case 'smartSelect': return pick('selectLeadingAndTrailingWhitespace', 'selectSubwords');
		case 'find': return pick('cursorMoveOnType', 'findOnType', 'seedSearchStringFromSelection', 'autoFindInSelection', 'globalFindClipboard', 'addExtraSpaceOnTop', 'loop', 'closeOnResult', 'history', 'replaceHistory');
		case 'quickSuggestions': return pick('other', 'comments', 'strings');
		case 'suggest': return pick(
			'insertMode', 'filterGraceful', 'snippetsPreventQuickSuggestions', 'localityBonus', 'shareSuggestSelections', 'selectionMode', 'reopenOnDelete',
			'showIcons', 'showStatusBar', 'preview', 'previewMode', 'showInlineDetails', 'fitWidthToDetails',
			'showMethods', 'showFunctions', 'showConstructors', 'showDeprecated', 'matchOnWordStartOnly', 'showFields', 'showVariables', 'showClasses', 'showStructs',
			'showInterfaces', 'showModules', 'showProperties', 'showEvents', 'showOperators', 'showUnits', 'showValues', 'showConstants', 'showEnums', 'showEnumMembers',
			'showKeywords', 'showWords', 'showColors', 'showFiles', 'showReferences', 'showFolders', 'showTypeParameters', 'showSnippets', 'showUsers', 'showIssues');
		case 'unicodeHighlighting': return [
			...pick('nonBasicASCII', 'invisibleCharacters', 'ambiguousCharacters', 'includeComments', 'includeStrings'),
			...pick('allowedCharacters', 'allowedLocales').map(part => Object.keys(part as object)),
		];
		case 'lineNumbers': return ['off', 'on', 'relative', 'interval'][options.get(EditorOption.lineNumbers).renderType];
		case 'minimap': return pick('enabled', 'side', 'size', 'showSlider', 'renderCharacters', 'maxColumn', 'scale');
		// A reserved word in Dart
		case 'mouseStyle': return value === 'default' ? 'arrow' : value;
		// The settings are read as on Linux.
		case 'multiCursorModifier': return value === 'altKey' ? 'alt' : 'ctrlCmd';
		case 'padding': return pick('top', 'bottom');
		// The port has none for what is not a color; see port/notes/view.md.
		case 'rulers': return options.get(EditorOption.rulers).map(({ column, color }) =>
			[column, /^#[0-9a-f]{6}([0-9a-f]{2})?$/.test(color ?? '') ? color!.padEnd(9, 'f') : null]);
		case 'scrollbar': return [
			// The values of the enum ScrollbarVisibility
			...pick('vertical', 'horizontal').map(value => ['auto', 'hidden', 'visible'][value as number - 1]),
			...pick('ignoreHorizontalScrollbarInContentHeight', 'arrowSize', 'verticalHasArrows', 'horizontalHasArrows',
				'horizontalScrollbarSize', 'verticalScrollbarSize', 'horizontalSliderSize', 'verticalSliderSize',
				'useShadows', 'handleMouseWheel', 'alwaysConsumeMouseWheel', 'scrollByPage'),
		];
		case 'stickyScroll': return pick('enabled', 'maxLineCount', 'defaultModel', 'scrollWithEditor');
		case 'wrappingIndent': return ['none', 'same', 'indent', 'deepIndent'][value as number];
		default: return value;
	}
}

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
export function changedOptions(a: IComputedEditorOptions, b: IComputedEditorOptions): ConfigurationChangedEvent | null {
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
		settable.map(name => describeOption(options, name)),
		[layout.width, layout.height, font.lineHeight, font.fontFamily],
		ported.map(name => event !== null && (name === 'rulers'
			// The same ones are new objects each time.
			? JSON.stringify(describeOption(options, name)) !== JSON.stringify(describeOption(changed, name))
			: event.hasChanged(EditorOption[name]))),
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
