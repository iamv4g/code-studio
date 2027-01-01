import 'package:donaco/src/base/common/color.dart';
import 'package:donaco/src/base/common/platform.dart';
import 'package:donaco/src/editor/common/config/editor_layout_info.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:donaco/src/editor/common/core/word_character_classifier.dart';
import 'package:donaco/src/editor/common/core/word_helper.dart';
import 'package:donaco/src/platform/accessibility/common/accessibility.dart';
import 'package:test/test.dart';

import '../test_font_info.dart';

/// For each option that can be set: its default, another value and how the
/// settings write that one.
const _kSettable = <EditorOption<Object?>, (Object?, Object?, Object?)>{
  .accessibilitySupport: (
    AccessibilitySupport.unknown,
    AccessibilitySupport.enabled,
    'on',
  ),
  .accessibilityPageSize: (500, 7, 7),
  .allowVariableLineHeights: (true, false, false),
  .allowVariableFontsInAccessibilityMode: (false, true, true),
  .allowVariableFonts: (true, false, false),
  .ariaLabel: (null, 'Search', 'Search'),
  .ariaRequired: (false, true, true),
  .autoClosingBrackets: (
    EditorAutoClosingStrategy.languageDefined,
    EditorAutoClosingStrategy.beforeWhitespace,
    'beforeWhitespace',
  ),
  .autoClosingComments: (
    EditorAutoClosingStrategy.languageDefined,
    EditorAutoClosingStrategy.never,
    'never',
  ),
  .autoClosingDelete: (
    EditorAutoClosingEditStrategy.auto,
    EditorAutoClosingEditStrategy.always,
    'always',
  ),
  .autoClosingOvertype: (
    EditorAutoClosingEditStrategy.auto,
    EditorAutoClosingEditStrategy.never,
    'never',
  ),
  .autoClosingQuotes: (
    EditorAutoClosingStrategy.languageDefined,
    EditorAutoClosingStrategy.always,
    'always',
  ),
  .autoIndent: (
    EditorAutoIndentStrategy.full,
    EditorAutoIndentStrategy.brackets,
    'brackets',
  ),
  .autoIndentOnPaste: (false, true, true),
  .autoIndentOnPasteWithinString: (true, false, false),
  .autoSurround: (
    EditorAutoSurroundStrategy.languageDefined,
    EditorAutoSurroundStrategy.quotes,
    'quotes',
  ),
  .columnSelection: (false, true, true),
  .folding: (true, false, false),
  .foldingStrategy: (
    FoldingStrategy.auto,
    FoldingStrategy.indentation,
    'indentation',
  ),
  .foldingHighlight: (true, false, false),
  .foldingImportsByDefault: (false, true, true),
  .foldingMaximumRegions: (5000, 10, 10),
  .unfoldOnClickAfterEndOfLine: (false, true, true),
  .fontFamily: ("'Droid Sans Mono', monospace", 'Menlo', 'Menlo'),
  .fontLigatures: (EditorFontLigatures.off, EditorFontLigatures.on, true),
  // These have the values of the font that was measured.
  .fontSize: (14.0, 14.0, 20),
  .fontVariations: (
    EditorFontVariations.off,
    EditorFontVariations.off,
    "'wght' 300",
  ),
  .fontWeight: ('normal', '300', 300),
  .fullwidthCharacterWidth: (
    FullwidthCharacterWidth.font,
    FullwidthCharacterWidth.twoCells,
    'twoCells',
  ),
  .glyphMargin: (true, false, false),
  .hover: (
    EditorHoverOptions(),
    EditorHoverOptions(
      enabled: .onKeyboardModifier,
      delay: 7,
      hidingDelay: 8,
      sticky: false,
      above: false,
      showLongLineWarning: false,
    ),
    {
      'enabled': 'onKeyboardModifier',
      'delay': 7,
      'hidingDelay': 8,
      'sticky': false,
      'above': false,
      'showLongLineWarning': false,
    },
  ),
  .guides: (
    EditorGuidesOptions(),
    EditorGuidesOptions(
      bracketPairs: .active,
      bracketPairsHorizontal: .all,
      highlightActiveBracketPair: false,
      indentation: false,
      highlightActiveIndentation: .always,
    ),
    {
      'bracketPairs': 'active',
      'bracketPairsHorizontal': true,
      'highlightActiveBracketPair': false,
      'indentation': false,
      'highlightActiveIndentation': 'always',
    },
  ),
  .hideCursorInOverviewRuler: (false, true, true),
  .letterSpacing: (0.0, 1.5, 1.5),
  .lineHeight: (0.0, 19.0, 30),
  .lineDecorationsWidth: (
    LineDecorationsWidth.pixels(10),
    LineDecorationsWidth.pixels(15),
    '1.5ch',
  ),
  .lineNumbers: (EditorLineNumbers.on, EditorLineNumbers.off, 'off'),
  .lineNumbersMinChars: (5, 3, 3),
  .minimap: (
    EditorMinimapOptions(),
    EditorMinimapOptions(
      enabled: false,
      side: .left,
      size: .fit,
      showSlider: .always,
      renderCharacters: false,
      maxColumn: 7,
      scale: 2,
    ),
    {
      'enabled': false,
      'side': 'left',
      'size': 'fit',
      'showSlider': 'always',
      'renderCharacters': false,
      'maxColumn': 7,
      'scale': 2,
    },
  ),
  .stickyScroll: (
    EditorStickyScrollOptions(),
    EditorStickyScrollOptions(
      enabled: false,
      maxLineCount: 7,
      defaultModel: .indentationModel,
      scrollWithEditor: false,
    ),
    {
      'enabled': false,
      'maxLineCount': 7,
      'defaultModel': 'indentationModel',
      'scrollWithEditor': false,
    },
  ),
  .stickyTabStops: (false, true, true),
  .copyWithSyntaxHighlighting: (true, false, false),
  .cursorBlinking: (CursorBlinking.blink, CursorBlinking.phase, 'phase'),
  .cursorHeight: (0, 7, 7),
  .cursorSmoothCaretAnimation: (
    CursorSmoothCaretAnimation.off,
    CursorSmoothCaretAnimation.explicit,
    'explicit',
  ),
  .overtypeCursorStyle: (
    CursorStyle.block,
    CursorStyle.underlineThin,
    'underline-thin',
  ),
  .cursorStyle: (CursorStyle.line, CursorStyle.blockOutline, 'block-outline'),
  .cursorSurroundingLines: (0, 7, 7),
  .cursorSurroundingLinesStyle: (
    CursorSurroundingLinesStyle.exceptMouse,
    CursorSurroundingLinesStyle.all,
    'all',
  ),
  .cursorWidth: (0, 7, 7),
  .disableMonospaceOptimizations: (false, true, true),
  .experimentalWhitespaceRendering: (
    ExperimentalWhitespaceRendering.svg,
    ExperimentalWhitespaceRendering.off,
    'off',
  ),
  .renderControlCharacters: (true, false, false),
  .renderFinalNewline: (
    RenderFinalNewline.dimmed,
    RenderFinalNewline.off,
    'off',
  ),
  .matchBrackets: (MatchBrackets.always, MatchBrackets.near, 'near'),
  .renderLineHighlight: (
    RenderLineHighlight.line,
    RenderLineHighlight.gutter,
    'gutter',
  ),
  .renderLineHighlightOnlyWhenFocus: (false, true, true),
  .renderWhitespace: (
    RenderWhitespace.selection,
    RenderWhitespace.trailing,
    'trailing',
  ),
  .revealHorizontalRightPadding: (15, 7, 7),
  .stopRenderingLineAfter: (10000, 7, 7),
  .emptySelectionClipboard: (true, false, false),
  .multiCursorMergeOverlapping: (true, false, false),
  .multiCursorPaste: (MultiCursorPaste.spread, MultiCursorPaste.full, 'full'),
  .multiCursorLimit: (10000, 7, 7),
  .occurrencesHighlight: (
    OccurrencesHighlight.singleFile,
    OccurrencesHighlight.multiFile,
    'multiFile',
  ),
  .occurrencesHighlightDelay: (0, 7, 7),
  .occurrencesHighlightFromAllProviders: (false, true, true),
  .multiCursorModifier: (
    MultiCursorModifier.alt,
    MultiCursorModifier.ctrlCmd,
    'ctrlCmd',
  ),
  .doubleClickSelectsBlock: (true, false, false),
  .scrollOnMiddleClick: (false, true, true),
  .selectionClipboard: (true, false, false),
  .selectionHighlight: (true, false, false),
  .selectionHighlightMaxLength: (200, 7, 7),
  .selectionHighlightMultiline: (false, true, true),
  .selectOnLineNumbers: (true, false, false),
  .selectedTextMatchMode: (
    SelectedTextMatchMode.findOptions,
    SelectedTextMatchMode.caseSensitive,
    'caseSensitive',
  ),
  .overtypeOnPaste: (true, false, false),
  .overviewRulerBorder: (true, false, false),
  .overviewRulerLanes: (3, 1, 1),
  .padding: (
    EditorPadding(),
    EditorPadding(top: 7, bottom: 8),
    {'top': 7, 'bottom': 8},
  ),
  .comments: (
    EditorCommentsOptions(),
    EditorCommentsOptions(insertSpace: false, ignoreEmptyLines: false),
    {'insertSpace': false, 'ignoreEmptyLines': false},
  ),
  .smartSelect: (
    EditorSmartSelectOptions(),
    EditorSmartSelectOptions(
      selectLeadingAndTrailingWhitespace: false,
      selectSubwords: false,
    ),
    {'selectLeadingAndTrailingWhitespace': false, 'selectSubwords': false},
  ),
  .find: (
    EditorFindOptions(),
    EditorFindOptions(
      cursorMoveOnType: false,
      findOnType: false,
      seedSearchStringFromSelection: .selection,
      autoFindInSelection: .multiline,
      globalFindClipboard: true,
      addExtraSpaceOnTop: false,
      loop: false,
      closeOnResult: true,
      history: .never,
      replaceHistory: .never,
    ),
    {
      'cursorMoveOnType': false,
      'findOnType': false,
      'seedSearchStringFromSelection': 'selection',
      'autoFindInSelection': 'multiline',
      'globalFindClipboard': true,
      'addExtraSpaceOnTop': false,
      'loop': false,
      'closeOnResult': true,
      'history': 'never',
      'replaceHistory': 'never',
    },
  ),
  .quickSuggestions: (
    EditorQuickSuggestionsOptions(),
    EditorQuickSuggestionsOptions(other: .off, comments: .on, strings: .inline),
    {'other': false, 'comments': true, 'strings': 'inline'},
  ),
  .quickSuggestionsDelay: (10, 20, 20),
  .acceptSuggestionOnCommitCharacter: (true, false, false),
  .acceptSuggestionOnEnter: (
    AcceptSuggestionOnEnter.on,
    AcceptSuggestionOnEnter.smart,
    'smart',
  ),
  .snippetSuggestions: (
    SnippetSuggestions.inline,
    SnippetSuggestions.top,
    'top',
  ),
  .suggest: (
    EditorSuggestOptions(),
    EditorSuggestOptions(
      insertMode: .replace,
      selectionMode: .whenTriggerCharacter,
      previewMode: .prefix,
      filterGraceful: false,
      snippetsPreventQuickSuggestions: true,
      localityBonus: true,
      shareSuggestSelections: true,
      reopenOnDelete: true,
      showIcons: false,
      showStatusBar: true,
      preview: true,
      showInlineDetails: false,
      fitWidthToDetails: true,
      showDeprecated: false,
      matchOnWordStartOnly: false,
      hiddenKinds: {
        .method,
        .function,
        .constructor,
        .field,
        .variable,
        .classType,
        .struct,
        .interface,
        .module,
        .property,
        .event,
        .operator,
        .unit,
        .value,
        .constant,
        .enumType,
        .enumMember,
        .keyword,
        .text,
        .color,
        .customColor,
        .file,
        .reference,
        .folder,
        .typeParameter,
        .snippet,
        .user,
        .issue,
      },
    ),
    {
      'insertMode': 'replace',
      'selectionMode': 'whenTriggerCharacter',
      'previewMode': 'prefix',
      'filterGraceful': false,
      'snippetsPreventQuickSuggestions': true,
      'localityBonus': true,
      'shareSuggestSelections': true,
      'reopenOnDelete': true,
      'showIcons': false,
      'showStatusBar': true,
      'preview': true,
      'showInlineDetails': false,
      'fitWidthToDetails': true,
      'showDeprecated': false,
      'matchOnWordStartOnly': false,
      'showMethods': false,
      'showFunctions': false,
      'showConstructors': false,
      'showFields': false,
      'showVariables': false,
      'showClasses': false,
      'showStructs': false,
      'showInterfaces': false,
      'showModules': false,
      'showProperties': false,
      'showEvents': false,
      'showOperators': false,
      'showUnits': false,
      'showValues': false,
      'showConstants': false,
      'showEnums': false,
      'showEnumMembers': false,
      'showKeywords': false,
      'showWords': false,
      'showColors': false,
      'showFiles': false,
      'showReferences': false,
      'showFolders': false,
      'showTypeParameters': false,
      'showSnippets': false,
      'showUsers': false,
      'showIssues': false,
    },
  ),
  .suggestFontSize: (0, 12, 12),
  .suggestLineHeight: (0, 20, 20),
  .suggestOnTriggerCharacters: (true, false, false),
  .suggestSelection: (
    SuggestSelection.first,
    SuggestSelection.recentlyUsedByPrefix,
    'recentlyUsedByPrefix',
  ),
  .tabCompletion: (
    TabCompletion.off,
    TabCompletion.onlySnippets,
    'onlySnippets',
  ),
  .readOnly: (false, true, true),
  .renderValidationDecorations: (
    RenderValidationDecorations.editable,
    RenderValidationDecorations.off,
    'off',
  ),
  .roundedSelection: (true, false, false),
  .rulers: (<EditorRuler>[], [EditorRuler(7)], [7]),
  .scrollbar: (
    EditorScrollbarOptions(),
    EditorScrollbarOptions(
      vertical: .visible,
      horizontal: .hidden,
      useShadows: false,
      arrowSize: 5,
      verticalHasArrows: true,
      horizontalHasArrows: true,
      horizontalScrollbarSize: 6,
      verticalScrollbarSize: 7,
      horizontalSliderSize: 8,
      verticalSliderSize: 9,
      handleMouseWheel: false,
      alwaysConsumeMouseWheel: false,
      scrollByPage: true,
      ignoreHorizontalScrollbarInContentHeight: true,
    ),
    {
      'horizontal': 'hidden',
      'ignoreHorizontalScrollbarInContentHeight': true,
      'arrowSize': 5,
      'verticalHasArrows': true,
      'horizontalScrollbarSize': 6,
      'verticalScrollbarSize': 7,
      'vertical': 'visible',
      'useShadows': false,
      'horizontalHasArrows': true,
      'horizontalSliderSize': 8,
      'verticalSliderSize': 9,
      'handleMouseWheel': false,
      'alwaysConsumeMouseWheel': false,
      'scrollByPage': true,
    },
  ),
  .scrollBeyondLastLine: (true, false, false),
  .scrollBeyondLastColumn: (4, 7, 7),
  .showFoldingControls: (
    ShowFoldingControls.mouseover,
    ShowFoldingControls.never,
    'never',
  ),
  .smoothScrolling: (false, true, true),
  .mouseStyle: (MouseStyle.text, MouseStyle.arrow, 'default'),
  .mouseWheelScrollSensitivity: (1.0, -0.5, -0.5),
  .fastScrollSensitivity: (5.0, 0.5, 0.5),
  .mouseWheelZoom: (false, true, true),
  .scrollPredominantAxis: (true, false, false),
  .inertialScroll: (false, true, true),
  .tabFocusMode: (false, true, true),
  .trimWhitespaceOnDelete: (false, true, true),
  .unicodeHighlight: (
    EditorUnicodeHighlightOptions(),
    EditorUnicodeHighlightOptions(
      nonBasicAscii: .always,
      invisibleCharacters: false,
      ambiguousCharacters: false,
      includeComments: .never,
      includeStrings: .never,
      allowedCharacters: {'x'},
      allowedLocales: {'vi'},
    ),
    {
      'nonBasicASCII': true,
      'invisibleCharacters': false,
      'ambiguousCharacters': false,
      'includeComments': false,
      'includeStrings': false,
      'allowedCharacters': {'x': true, 'y': false},
      'allowedLocales': {'vi': true},
    },
  ),
  .useTabStops: (true, false, false),
  .wordBreak: (WordBreak.normal, WordBreak.keepAll, 'keepAll'),
  .wordSegmenterLocales: (<String>[], ['ja'], ['ja']),
  .wordSeparators: (kUsualWordSeparators, '-', '-'),
  .wordWrap: (EditorWordWrap.off, EditorWordWrap.bounded, 'bounded'),
  .wordWrapBreakAfterCharacters: (
    ' \t})]?|/&.,;¢°′″‰℃、。｡､￠，．：；？！％・･ゝゞヽヾーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖ'
        'ㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻ｧｨｩｪｫｬｭｮｯｰ”〉》」』】〕）］｝｣',
    '-',
    '-',
  ),
  .wordWrapBreakBeforeCharacters: ('([{‘“〈《「『【〔（［｛｢£¥＄￡￥+＋', '-', '-'),
  .wordWrapColumn: (80, 7, 7),
  .wordWrapIndicator: (false, true, true),
  .wordWrapOverride1: (
    EditorWordWrapOverride.inherit,
    EditorWordWrapOverride.on,
    'on',
  ),
  .wordWrapOverride2: (
    EditorWordWrapOverride.inherit,
    EditorWordWrapOverride.on,
    'on',
  ),
  .wrapOnEscapedLineFeeds: (false, true, true),
  // With a screen reader these have no other value, and [_allSet] has one.
  .wrappingIndent: (WrappingIndent.same, WrappingIndent.none, 'none'),
  .wrappingStrategy: (
    WrappingStrategy.simple,
    WrappingStrategy.advanced,
    'advanced',
  ),
};

/// The options of which the second value of [_kSettable] alone changes the
/// layout.
const _kInLayout = <EditorOption<Object>>{
  .folding,
  .glyphMargin,
  .lineDecorationsWidth,
  .lineNumbers,
  .lineNumbersMinChars,
  .minimap,
  .scrollbar,
  .showFoldingControls,
  .wordWrap,
  .wordWrapOverride1,
  .wordWrapOverride2,
};

/// The options that take their value from the font in use, which here does not
/// depend on them.
const _kFromFont = <EditorOption<Object>>{
  .fontSize,
  .fontVariations,
  .lineHeight,
};

/// Sets every option through the constructor to the second value of
/// [_kSettable].
final _allSet = EditorOptions(
  accessibilitySupport: .enabled,
  accessibilityPageSize: 7,
  allowVariableLineHeights: false,
  allowVariableFontsInAccessibilityMode: true,
  allowVariableFonts: false,
  ariaLabel: 'Search',
  ariaRequired: true,
  autoClosingBrackets: .beforeWhitespace,
  autoClosingComments: .never,
  autoClosingDelete: .always,
  autoClosingOvertype: .never,
  autoClosingQuotes: .always,
  autoIndent: .brackets,
  autoIndentOnPaste: true,
  autoIndentOnPasteWithinString: false,
  autoSurround: .quotes,
  columnSelection: true,
  folding: false,
  foldingStrategy: .indentation,
  foldingHighlight: false,
  foldingImportsByDefault: true,
  foldingMaximumRegions: 10,
  unfoldOnClickAfterEndOfLine: true,
  fontFamily: 'Menlo',
  fontLigatures: .on,
  fontSize: 20,
  fontVariations: const EditorFontVariations("'wght' 300"),
  fontWeight: '300',
  fullwidthCharacterWidth: .twoCells,
  glyphMargin: false,
  hover: const EditorHoverOptions(
    enabled: .onKeyboardModifier,
    delay: 7,
    hidingDelay: 8,
    sticky: false,
    above: false,
    showLongLineWarning: false,
  ),
  guides: const EditorGuidesOptions(
    bracketPairs: .active,
    bracketPairsHorizontal: .all,
    highlightActiveBracketPair: false,
    indentation: false,
    highlightActiveIndentation: .always,
  ),
  hideCursorInOverviewRuler: true,
  letterSpacing: 1.5,
  lineHeight: 30,
  lineDecorationsWidth: const .characters(1.5),
  lineNumbers: .off,
  lineNumbersMinChars: 3,
  minimap: const EditorMinimapOptions(
    enabled: false,
    side: .left,
    size: .fit,
    showSlider: .always,
    renderCharacters: false,
    maxColumn: 7,
    scale: 2,
  ),
  stickyScroll: const EditorStickyScrollOptions(
    enabled: false,
    maxLineCount: 7,
    defaultModel: .indentationModel,
    scrollWithEditor: false,
  ),
  stickyTabStops: true,
  copyWithSyntaxHighlighting: false,
  cursorBlinking: .phase,
  cursorHeight: 7,
  cursorSmoothCaretAnimation: .explicit,
  overtypeCursorStyle: .underlineThin,
  cursorStyle: .blockOutline,
  cursorSurroundingLines: 7,
  cursorSurroundingLinesStyle: .all,
  cursorWidth: 7,
  disableMonospaceOptimizations: true,
  experimentalWhitespaceRendering: .off,
  renderControlCharacters: false,
  renderFinalNewline: .off,
  matchBrackets: .near,
  renderLineHighlight: .gutter,
  renderLineHighlightOnlyWhenFocus: true,
  renderWhitespace: .trailing,
  revealHorizontalRightPadding: 7,
  stopRenderingLineAfter: 7,
  emptySelectionClipboard: false,
  multiCursorMergeOverlapping: false,
  multiCursorPaste: .full,
  multiCursorLimit: 7,
  occurrencesHighlight: .multiFile,
  occurrencesHighlightDelay: 7,
  occurrencesHighlightFromAllProviders: true,
  multiCursorModifier: .ctrlCmd,
  doubleClickSelectsBlock: false,
  scrollOnMiddleClick: true,
  selectionClipboard: false,
  selectionHighlight: false,
  selectionHighlightMaxLength: 7,
  selectionHighlightMultiline: true,
  selectOnLineNumbers: false,
  selectedTextMatchMode: .caseSensitive,
  overtypeOnPaste: false,
  overviewRulerBorder: false,
  overviewRulerLanes: 1,
  padding: const EditorPadding(top: 7, bottom: 8),
  comments: const EditorCommentsOptions(
    insertSpace: false,
    ignoreEmptyLines: false,
  ),
  smartSelect: const EditorSmartSelectOptions(
    selectLeadingAndTrailingWhitespace: false,
    selectSubwords: false,
  ),
  find: const EditorFindOptions(
    cursorMoveOnType: false,
    findOnType: false,
    seedSearchStringFromSelection: .selection,
    autoFindInSelection: .multiline,
    globalFindClipboard: true,
    addExtraSpaceOnTop: false,
    loop: false,
    closeOnResult: true,
    history: .never,
    replaceHistory: .never,
  ),
  quickSuggestions: const EditorQuickSuggestionsOptions(
    other: .off,
    comments: .on,
    strings: .inline,
  ),
  quickSuggestionsDelay: 20,
  acceptSuggestionOnCommitCharacter: false,
  acceptSuggestionOnEnter: .smart,
  snippetSuggestions: .top,
  suggest: const EditorSuggestOptions(
    insertMode: .replace,
    selectionMode: .whenTriggerCharacter,
    previewMode: .prefix,
    filterGraceful: false,
    snippetsPreventQuickSuggestions: true,
    localityBonus: true,
    shareSuggestSelections: true,
    reopenOnDelete: true,
    showIcons: false,
    showStatusBar: true,
    preview: true,
    showInlineDetails: false,
    fitWidthToDetails: true,
    showDeprecated: false,
    matchOnWordStartOnly: false,
    hiddenKinds: {
      .method,
      .function,
      .constructor,
      .field,
      .variable,
      .classType,
      .struct,
      .interface,
      .module,
      .property,
      .event,
      .operator,
      .unit,
      .value,
      .constant,
      .enumType,
      .enumMember,
      .keyword,
      .text,
      .color,
      .customColor,
      .file,
      .reference,
      .folder,
      .typeParameter,
      .snippet,
      .user,
      .issue,
    },
  ),
  suggestFontSize: 12,
  suggestLineHeight: 20,
  suggestOnTriggerCharacters: false,
  suggestSelection: .recentlyUsedByPrefix,
  tabCompletion: .onlySnippets,
  readOnly: true,
  renderValidationDecorations: .off,
  roundedSelection: false,
  rulers: const [EditorRuler(7)],
  scrollbar: const EditorScrollbarOptions(
    vertical: .visible,
    horizontal: .hidden,
    useShadows: false,
    arrowSize: 5,
    verticalHasArrows: true,
    horizontalHasArrows: true,
    horizontalScrollbarSize: 6,
    verticalScrollbarSize: 7,
    horizontalSliderSize: 8,
    verticalSliderSize: 9,
    handleMouseWheel: false,
    alwaysConsumeMouseWheel: false,
    scrollByPage: true,
    ignoreHorizontalScrollbarInContentHeight: true,
  ),
  scrollBeyondLastLine: false,
  scrollBeyondLastColumn: 7,
  showFoldingControls: .never,
  smoothScrolling: true,
  mouseStyle: .arrow,
  mouseWheelScrollSensitivity: -0.5,
  fastScrollSensitivity: 0.5,
  mouseWheelZoom: true,
  scrollPredominantAxis: false,
  inertialScroll: true,
  tabFocusMode: true,
  trimWhitespaceOnDelete: true,
  unicodeHighlight: const EditorUnicodeHighlightOptions(
    nonBasicAscii: .always,
    invisibleCharacters: false,
    ambiguousCharacters: false,
    includeComments: .never,
    includeStrings: .never,
    allowedCharacters: {'x'},
    allowedLocales: {'vi'},
  ),
  useTabStops: false,
  wordBreak: .keepAll,
  wordSegmenterLocales: ['ja'],
  wordSeparators: '-',
  wordWrap: .bounded,
  wordWrapBreakAfterCharacters: '-',
  wordWrapBreakBeforeCharacters: '-',
  wordWrapColumn: 7,
  wordWrapIndicator: true,
  wordWrapOverride1: .on,
  wordWrapOverride2: .on,
  wrapOnEscapedLineFeeds: true,
  wrappingIndent: .none,
  wrappingStrategy: .advanced,
);

EnvironmentalOptions _environment({
  double outerWidth = 100,
  double outerHeight = 100,
  FontInfo? fontInfo,
  bool emptySelectionClipboard = true,
  AccessibilitySupport accessibilitySupport = .unknown,
  bool tabFocusMode = false,
}) => EnvironmentalOptions(
  outerWidth: outerWidth,
  outerHeight: outerHeight,
  fontInfo: fontInfo ?? createTestFontInfo(),
  emptySelectionClipboard: emptySelectionClipboard,
  accessibilitySupport: accessibilitySupport,
  tabFocusMode: tabFocusMode,
);

ComputedEditorOptions _compute(
  EditorOptions options, [
  EnvironmentalOptions? environment,
]) => options.validate().compute(environment ?? _environment());

void main() {
  setUp(() {
    WordCharacterClassifier.createSegmenter = (locales) =>
        locales.single == 'xx' ? null : (_) => const [];
  });
  tearDown(() => WordCharacterClassifier.createSegmenter = null);

  final settable = EditorOption.values.where((option) => !option.isComputed);

  group('every option that can be set', () {
    test('is in the lists of this test', () {
      expect(_kSettable.keys.toSet(), settable.toSet());
    });

    test('has its default', () {
      final options = _compute(EditorOptions());
      for (final MapEntry(key: option, value: (defaultValue, _, _))
          in _kSettable.entries) {
        expect(option.defaultValue, defaultValue, reason: option.name);
        if (option != .lineHeight) {
          expect(options.get(option), defaultValue, reason: option.name);
        }
      }
    });

    test('is set by the constructor', () {
      final options = _compute(_allSet);
      for (final MapEntry(key: option, value: (_, other, _))
          in _kSettable.entries) {
        expect(options.get(option), other, reason: option.name);
      }
    });

    test('is set by the settings, and is the only one that changes', () {
      final defaults = _compute(EditorOptions());
      for (final MapEntry(key: option, value: (_, other, json))
          in _kSettable.entries) {
        final options = _compute(EditorOptions.fromJson({option.name: json}));
        expect(options.get(option), other, reason: option.name);

        final event = options.changesFrom(defaults);
        if (_kFromFont.contains(option)) {
          expect(event, isNull, reason: option.name);
          continue;
        }
        expect(EditorOption.values.where(event!.hasChanged), [
          option,
          if (option == .accessibilitySupport) ...[
            EditorOption.wrappingIndent,
            EditorOption.wrappingStrategy,
          ],
          if (_kInLayout.contains(option)) EditorOption.layoutInfo,
        ], reason: option.name);
      }
    });

    test('equals itself when it is made again', () {
      final options = EditorOptions.fromJson({
        for (final MapEntry(key: option, value: (_, _, json))
            in _kSettable.entries)
          // Another list, as a new reading of the settings gives it.
          option.name: json is List<Object?> ? [...json] : json,
      });
      expect(_compute(options).changesFrom(_compute(_allSet)), isNull);
    });

    test('has its default for an object, or is on if it is a switch', () {
      for (final option in settable) {
        final value = _compute(EditorOptions.fromJson({option.name: const {}}))
            .get(option);
        expect(
          value,
          // Upstream takes every object for true.
          switch (option) {
            // Upstream takes all that it does not know for off.
            .lineNumbers => EditorLineNumbers.off,
            .fontLigatures => EditorFontLigatures.on,
            .lineHeight => 19,
            // An object without this part does not have its default.
            .unicodeHighlight => const EditorUnicodeHighlightOptions(
              includeStrings: .inUntrustedWorkspace,
            ),
            _ => option.defaultValue is bool ? true : option.defaultValue,
          },
          reason: option.name,
        );
      }
    });
  });

  test('validation of the settings', () {
    Object? read(EditorOption<Object?> option, Object? value) =>
        option.validate(value);

    for (final (value, expected) in [
      (null, false),
      (false, false),
      ('false', false),
      ('', false),
      (0, false),
      (double.nan, false),
      (true, true),
      ('true', true),
      ('no', true),
      (1, true),
    ]) {
      expect(read(.useTabStops, value), expected, reason: '$value');
    }
    for (final (value, expected) in [
      (0, 1),
      (-5, 1),
      (1, 1),
      (100000, 100000),
      (100001, 100000),
      (double.infinity, 100000),
      (double.nan, 10000),
      (3.9, 3),
      ('12', 12),
      (' 12px', 12),
      ('-3', 1),
      ('99999999999999999999', 100000),
      ('px', 10000),
      ('', 10000),
      (null, 10000),
      (true, 10000),
    ]) {
      expect(read(.multiCursorLimit, value), expected, reason: '$value');
    }
    expect(read(.wordSeparators, ''), '');
    expect(read(.wordSeparators, 1), kUsualWordSeparators);
    expect(read(.autoIndent, 'Full'), EditorAutoIndentStrategy.full);
    expect(read(.autoIndent, 'keep'), EditorAutoIndentStrategy.keep);
    expect(read(.wordSegmenterLocales, 'ja'), ['ja']);
    expect(read(.wordSegmenterLocales, ['ja', 1, 'xx', 'vi']), ['ja', 'vi']);

    WordCharacterClassifier.createSegmenter = null;
    expect(read(.wordSegmenterLocales, 'ja'), isEmpty);
  });

  test('validation of rulers', () {
    Object? read(Object? value) => EditorOption.rulers.validate(value);
    final red = EditorColor.fromHex('#ff0000');
    expect(
      read([
        80.9,
        {'column': 20, 'color': '#ff0000'},
        '40',
        null,
        {'column': 20, 'color': 'no color'},
        {'column': 21, 'color': 'rgb(1)'},
        {'column': 22, 'color': '#12345g'},
        {'column': 23, 'color': '#12345'},
        {'column': 24, 'color': '#FF0000'},
        {'column': -1},
        {'column': '30px', 'color': 1},
        20000,
        {'color': '#ff0000'},
      ]),
      [
        const EditorRuler(0),
        EditorRuler(0, color: red),
        EditorRuler(20, color: red),
        const EditorRuler(20),
        const EditorRuler(21),
        const EditorRuler(22),
        const EditorRuler(23),
        EditorRuler(24, color: red),
        const EditorRuler(30),
        const EditorRuler(80),
        const EditorRuler(10000),
      ],
    );
    for (final wrong in [
      80,
      '80',
      null,
      {'column': 80},
    ]) {
      expect(read(wrong), isEmpty, reason: '$wrong');
    }
  });

  test('validation of numbers with other limits', () {
    for (final (option, minimum, maximum) in <(EditorOption<int>, int, int)>[
      (.lineNumbersMinChars, 1, 300),
      (.wordWrapColumn, 1, 1 << 30),
      (.scrollBeyondLastColumn, 0, 1 << 30),
      (.revealHorizontalRightPadding, 0, 1000),
      (.stopRenderingLineAfter, -1, 1 << 30),
      (.accessibilityPageSize, 1, 1 << 30),
      (.cursorHeight, 0, 1 << 30),
      (.cursorSurroundingLines, 0, 1 << 30),
      (.cursorWidth, 0, 1 << 30),
    ]) {
      expect(option.validate(minimum - 1), minimum, reason: option.name);
      expect(option.validate(minimum), minimum, reason: option.name);
      expect(option.validate(maximum), maximum, reason: option.name);
      expect(option.validate(maximum + 1), maximum, reason: option.name);
      expect(option.validate('x'), option.defaultValue, reason: option.name);
    }
  });

  test('validation of how far a turn of the wheel scrolls', () {
    for (final (input, sensitivity, fast) in <(Object?, double, double)>[
      (3, 3, 3),
      (0.25, 0.25, 0.25),
      ('0.5x', 0.5, 0.5),
      (-2, -2, 5),
      (0, 1, 5),
      (-0.0, 1, 5),
      (double.nan, 1, 5),
      (double.infinity, 1, 5),
      ('-Infinity', 1, 5),
      ('x', 1, 5),
      (null, 1, 5),
    ]) {
      expect(
        (
          EditorOption.mouseWheelScrollSensitivity.validate(input),
          EditorOption.fastScrollSensitivity.validate(input),
        ),
        (sensitivity, fast),
        reason: '$input',
      );
    }
  });

  test('validation of the guides', () {
    EditorGuidesOptions read(Object? value) => EditorOption.guides.validate({
      'bracketPairs': value,
      'bracketPairsHorizontal': value,
      'highlightActiveIndentation': value,
    });

    for (final (value, pairs, horizontal, highlight)
        in <
          (
            Object?,
            BracketPairGuides,
            BracketPairGuides,
            ActiveIndentationHighlight,
          )
        >[
          (true, .all, .all, .on),
          (false, .none, .none, .off),
          ('active', .active, .active, .on),
          ('always', .none, .active, .always),
          ('x', .none, .active, .on),
          (null, .none, .active, .on),
        ]) {
      expect(
        read(value),
        EditorGuidesOptions(
          bracketPairs: pairs,
          bracketPairsHorizontal: horizontal,
          highlightActiveIndentation: highlight,
        ),
        reason: '$value',
      );
    }
  });

  test('the numbers that an object has without settings', () {
    const scrollbar = EditorScrollbarOptions();
    expect(scrollbar.arrowSize, 11);
    expect(scrollbar.horizontalScrollbarSize, 12);
    expect(scrollbar.verticalScrollbarSize, 14);
    const hover = EditorHoverOptions();
    expect((hover.delay, hover.hidingDelay), (300, 300));
    expect(const EditorMinimapOptions().maxColumn, 120);
  });

  test('validation of an object', () {
    // Each part has its own limits, also in an object of Dart.
    for (final (value, limited) in [
      (-1, (0, 1, 1)),
      (0, (0, 1, 1)),
      (3, (3, 3, 3)),
      (4, (4, 4, 3)),
      (1000, (1000, 1000, 3)),
      (1001, (1000, 1001, 3)),
      (10001, (1000, 10000, 3)),
    ]) {
      final (upTo1000, maxColumn, scale) = limited;
      final padding = EditorPadding(top: upTo1000, bottom: upTo1000);
      for (final Object input in [
        EditorPadding(top: value, bottom: value),
        {'top': value, 'bottom': '$value'},
      ]) {
        expect(EditorOption.padding.validate(input), padding);
      }
      final scrollbar = EditorScrollbarOptions(
        arrowSize: upTo1000,
        horizontalScrollbarSize: upTo1000,
        verticalScrollbarSize: upTo1000,
        horizontalSliderSize: upTo1000,
        verticalSliderSize: upTo1000,
      );
      for (final Object input in [
        EditorScrollbarOptions(
          arrowSize: value,
          horizontalScrollbarSize: value,
          verticalScrollbarSize: value,
          horizontalSliderSize: value,
          verticalSliderSize: value,
        ),
        {
          'arrowSize': value,
          'horizontalScrollbarSize': value,
          'verticalScrollbarSize': value,
          'horizontalSliderSize': value,
          'verticalSliderSize': value,
        },
        // A slider without a size of its own is as thick as its scrollbar.
        {
          'arrowSize': value,
          'horizontalScrollbarSize': value,
          'verticalScrollbarSize': value,
          'horizontalSliderSize': 'x',
        },
      ]) {
        expect(EditorOption.scrollbar.validate(input), scrollbar);
      }
      final minimap = EditorMinimapOptions(maxColumn: maxColumn, scale: scale);
      for (final Object input in [
        EditorMinimapOptions(maxColumn: value, scale: value),
        {'maxColumn': value, 'scale': value},
      ]) {
        expect(EditorOption.minimap.validate(input), minimap);
      }
    }
    // What is missing has its default, and so has a number or a name of the
    // wrong kind. A switch is off for nothing, `false`, 0 and an empty text,
    // and on for the rest.
    expect(
      EditorOption.minimap.validate({
        'enabled': null,
        'side': 'top',
        'size': 1,
        'renderCharacters': 'false',
        'maxColumn': 'wide',
        'other': 1,
      }),
      const EditorMinimapOptions(enabled: false, renderCharacters: false),
    );
    for (final Object? input in [null, 1, 'left', true, <int>[]]) {
      expect(
        EditorOption.minimap.validate(input),
        const EditorMinimapOptions(),
        reason: '$input',
      );
    }
  });

  test('validation of numbers with a fraction', () {
    for (final (option, value, expected)
        in <(EditorOption<double>, Object?, double)>[
          (.letterSpacing, 1.5, 1.5),
          (.letterSpacing, 2, 2),
          (.letterSpacing, -5.1, -5),
          (.letterSpacing, 20.1, 20),
          (.letterSpacing, '1.5', 1.5),
          (.letterSpacing, ' 1.5px', 1.5),
          (.letterSpacing, '-.5', -0.5),
          (.letterSpacing, '1e1', 10),
          (.letterSpacing, '1.', 1),
          (.letterSpacing, 'Infinity', 20),
          (.letterSpacing, 'px', 0),
          (.letterSpacing, '', 0),
          (.letterSpacing, double.nan, 0),
          (.letterSpacing, double.infinity, 20),
          (.letterSpacing, true, 0),
          (.letterSpacing, null, 0),
          (.lineHeight, 1.5, 1.5),
          (.lineHeight, -1, 0),
          (.lineHeight, 151, 150),
          (.fontSize, 5.9, 6),
          (.fontSize, 6, 6),
          (.fontSize, 13.5, 13.5),
          (.fontSize, 100, 100),
          (.fontSize, 100.1, 100),
          // Nothing, as opposed to too little
          (.fontSize, 0, 14),
          (.fontSize, '0', 14),
          (.fontSize, 'large', 14),
          (.fontSize, -1, 6),
        ]) {
      expect(option.validate(value), expected, reason: '$option $value');
    }
  });

  test('validation of the font', () {
    for (final (value, expected) in <(Object?, String)>[
      ('normal', 'normal'),
      ('bold', 'bold'),
      ('Bold', 'normal'),
      (300, '300'),
      ('300', '300'),
      (300.7, '300'),
      (0, '1'),
      (1, '1'),
      (1000, '1000'),
      (1001, '1000'),
      (null, 'normal'),
      (true, 'normal'),
    ]) {
      expect(EditorOption.fontWeight.validate(value), expected);
    }
    for (final (value, expected) in <(Object?, EditorFontLigatures)>[
      (true, .on),
      ('true', .on),
      (false, .off),
      ('false', .off),
      ('', .off),
      (null, .off),
      ("'ss01'", const .new("'ss01'")),
      (const EditorFontLigatures("'ss01'"), const .new("'ss01'")),
    ]) {
      expect(EditorOption.fontLigatures.validate(value), expected);
    }
    for (final (value, expected) in <(Object?, EditorFontVariations)>[
      (true, .translate),
      ('true', .translate),
      (false, .off),
      ('false', .off),
      (null, .off),
      ("'wght' 1", const .new("'wght' 1")),
      (const EditorFontVariations("'wght' 1"), const .new("'wght' 1")),
    ]) {
      expect(EditorOption.fontVariations.validate(value), expected);
    }
    expect(EditorOption.fontFamily.validate(''), '');
    expect({
      const EditorFontLigatures('a'),
      EditorFontLigatures('a'.substring(0)),
    }, hasLength(1));
    expect({
      const EditorFontVariations('a'),
      EditorFontVariations('a'.substring(0)),
    }, hasLength(1));
    expect('${const EditorFontLigatures('a')}', 'a');
    expect('${const EditorFontVariations('a')}', 'a');
  });

  test('the number of an empty last line is dimmed on Linux alone', () {
    final original = operatingSystem;
    addTearDown(() => operatingSystem = original);
    for (final (system, expected) in const [
      (OperatingSystem.linux, RenderFinalNewline.dimmed),
      (OperatingSystem.macintosh, RenderFinalNewline.on),
      (OperatingSystem.windows, RenderFinalNewline.on),
    ]) {
      operatingSystem = system;
      expect(EditorOption.renderFinalNewline.defaultValue, expected);
    }
  });

  test('the font without settings is that of the system', () {
    addTearDown(() => operatingSystem = .linux);
    for (final (system, family, size) in <(OperatingSystem, String, double)>[
      (.macintosh, "Menlo, Monaco, 'Courier New', monospace", 12),
      (.windows, "Consolas, 'Courier New', monospace", 14),
      (.linux, "'Droid Sans Mono', monospace", 14),
    ]) {
      operatingSystem = system;
      final options = EditorOptions().validate();
      expect(options.get(.fontFamily), family);
      expect(options.get(.fontSize), size);
      expect(EditorOption.fontSize.validate(0), size);
      expect(EditorOption.fontFamily.validate(1), family);
    }
  });

  test('options about the font have what is used, with the zoom', () {
    const font = FontInfo.unknown();
    final options = _compute(
      EditorOptions(fontSize: 20, lineHeight: 30, fontVariations: .translate),
      _environment(fontInfo: font),
    );
    expect(options.get(.fontSize), 0);
    expect(options.get(.lineHeight), 0);
    expect(options.get(.fontVariations), const EditorFontVariations(''));
  });

  test('validation of the hover', () {
    for (final (value, delay, hidingDelay) in [
      (-1, 0, 0),
      (10000, 10000, 10000),
      (10001, 10000, 10001),
      (600001, 10000, 600000),
    ]) {
      expect(
        EditorOption.hover.validate({'delay': value, 'hidingDelay': value}),
        EditorHoverOptions(delay: delay, hidingDelay: hidingDelay),
      );
    }
  });

  test('validation of the quick suggestions', () {
    for (final (input, expected) in <(Object?, EditorQuickSuggestionsOptions)>[
      (true, const .all(.on)),
      (false, const .all(.off)),
      ('inline', const .all(.inline)),
      ('x', const .all(.offWhenInlineCompletions)),
      (1, const EditorQuickSuggestionsOptions()),
      (
        {'other': true, 'comments': 'x', 'strings': 'on'},
        const EditorQuickSuggestionsOptions(other: .on, strings: .on),
      ),
      (const EditorQuickSuggestionsOptions.all(.on), const .all(.on)),
    ]) {
      expect(EditorOption.quickSuggestions.validate(input), expected);
    }
  });

  test('the allowed characters and languages are set as a whole', () {
    for (final EditorOptions before in [
      EditorOptions.fromJson({
        'unicodeHighlight': {
          'allowedCharacters': {'x': true, 'y': 1},
          'allowedLocales': {'vi': true},
          'includeStrings': false,
        },
      }),
      EditorOptions(
        unicodeHighlight: const EditorUnicodeHighlightOptions(
          includeStrings: .never,
          allowedCharacters: {'x'},
          allowedLocales: {'vi'},
        ),
      ),
    ]) {
      EditorUnicodeHighlightOptions updated(Map<String, Object?> parts) =>
          before
              .updatedWith(EditorOptions.fromJson({'unicodeHighlight': parts}))
              .validate()
              .get(.unicodeHighlight);
      expect(updated({}).allowedCharacters, {'x'});
      expect(
        updated({
          'allowedCharacters': {'z': true},
        }),
        // The scopes that the settings name are read as from the settings.
        const EditorUnicodeHighlightOptions(
          includeStrings: .never,
          allowedCharacters: {'z'},
          allowedLocales: {'vi'},
        ),
      );
      expect(
        updated({'allowedLocales': <String, Object>{}}).allowedLocales,
        isEmpty,
      );
    }
  });

  test('a list is an object without parts', () {
    expect(
      EditorOption.unicodeHighlight.validate(const ['x']),
      const EditorUnicodeHighlightOptions(
        includeStrings: .inUntrustedWorkspace,
      ),
    );
    final parts = EditorOption.unicodeHighlight.validate(const {
      'allowedLocales': <Object?>[],
      'allowedCharacters': 1,
    });
    expect(parts.allowedLocales, isEmpty);
    expect(parts.allowedCharacters, isEmpty);
  });

  test('settings of earlier versions have the names of today', () {
    final options = EditorOptions.fromJson({
      'wordWrap': true,
      'minimap': {'enabled': false},
      'experimental': {
        'stickyScroll': {'maxLineCount': 3},
      },
    }).validate();
    expect(options.get(.wordWrap), EditorWordWrap.on);
    expect(options.get(.minimap).enabled, false);
    expect(options.get(.stickyScroll).maxLineCount, 3);
  });

  test('validation of the numbers of the lines', () {
    String render(int lineNumber) => 'L$lineNumber';
    for (final (input, expected) in <(Object?, EditorLineNumbers)>[
      ('on', .on),
      ('off', .off),
      ('relative', .relative),
      ('interval', .interval),
      ('On', .off),
      (true, .off),
      (null, .off),
      (EditorLineNumbers.relative, .relative),
      (EditorLineNumbers.custom(render), .custom(render)),
    ]) {
      expect(EditorOption.lineNumbers.validate(input), expected);
    }
    expect(EditorLineNumbers.custom(render), isNot(EditorLineNumbers.on));
    expect(EditorLineNumbers.custom(render).render!(3), 'L3');
  });

  test('the width of the decorations beside the lines', () {
    for (final (input, pixels) in <(Object?, int)>[
      (0, 0),
      (-1, 0),
      (7, 7),
      (7.9, 7),
      (1000, 1000),
      (1001, 1000),
      ('12', 12),
      ('12px', 12),
      ('wide', 10),
      (null, 10),
      // A character is 10 pixels wide.
      ('1ch', 10),
      ('1.55ch', 15),
      ('0ch', 0),
      ('200ch', 1000),
      // Not a multiple, but numbers with something behind them
      ('2.ch', 2),
      ('3 ch', 3),
      ('-2ch', 0),
      (const LineDecorationsWidth.pixels(1001), 1000),
      (const LineDecorationsWidth.pixels(-1), 0),
      (const LineDecorationsWidth.characters(2), 20),
    ]) {
      final options = _compute(
        EditorOptions.fromJson({
          'lineDecorationsWidth': input,
          'folding': false,
        }),
      );
      expect(
        options.get(.lineDecorationsWidth),
        LineDecorationsWidth.pixels(pixels),
        reason: '$input',
      );
      expect(options.get(.layoutInfo).decorationsWidth, pixels);
    }
  });

  test('the limit of the decorations beside the lines counts at once', () {
    expect(
      EditorOption.lineDecorationsWidth.validate(1001),
      const LineDecorationsWidth.pixels(1000),
    );
  });

  test('the width of the decorations beside the lines as text', () {
    expect('${const LineDecorationsWidth.characters(1.5)}', '1.5ch');
    expect('${const LineDecorationsWidth.pixels(7)}', isNot(contains('ch')));
  });

  test('a screen reader is used if the settings or the environment say so', () {
    AccessibilitySupport compute(
      Object? setting,
      AccessibilitySupport environment,
    ) => _compute(
      EditorOptions.fromJson({'accessibilitySupport': setting}),
      _environment(accessibilitySupport: environment),
    ).get(.accessibilitySupport);
    for (final AccessibilitySupport environment
        in AccessibilitySupport.values) {
      expect(compute('on', environment), AccessibilitySupport.enabled);
      expect(compute('off', environment), AccessibilitySupport.disabled);
      expect(compute('auto', environment), environment);
      expect(compute(true, environment), environment);
    }
  });

  test('a screen reader decides about the fonts and how lines are wrapped', () {
    final settings = EditorOptions(
      wrappingIndent: .indent,
      allowVariableFonts: true,
    );
    final other = settings.updatedWith(
      EditorOptions(
        allowVariableFontsInAccessibilityMode: true,
        allowVariableFonts: false,
      ),
    );
    for (final support in AccessibilitySupport.values) {
      final environment = _environment(accessibilitySupport: support);
      final options = _compute(settings, environment);
      final isEnabled = support == .enabled;
      expect(options.get(.allowVariableFonts), !isEnabled);
      expect(_compute(other, environment).get(.allowVariableFonts), isEnabled);
      expect(
        options.get(.wrappingIndent),
        isEnabled ? WrappingIndent.none : WrappingIndent.indent,
      );
      expect(
        options.get(.wrappingStrategy),
        isEnabled ? WrappingStrategy.advanced : WrappingStrategy.simple,
      );
    }
  });

  test('only a monospace font can have characters of two cells', () {
    for (final (fontInfo, expected) in [
      (createTestFontInfo(), FullwidthCharacterWidth.twoCells),
      (const FontInfo.unknown(), FullwidthCharacterWidth.font),
    ]) {
      final options = _compute(
        EditorOptions(fullwidthCharacterWidth: .twoCells),
        _environment(fontInfo: fontInfo),
      );
      expect(options.get(.fullwidthCharacterWidth), expected);
    }
  });

  test('a later option takes the place of an earlier one', () {
    final options = EditorOptions(readOnly: true, multiCursorLimit: 3)
        .updatedWith(EditorOptions(readOnly: false, useTabStops: false))
        .validate();
    expect(options.get(.readOnly), false);
    expect(options.get(.multiCursorLimit), 3);
    expect(options.get(.useTabStops), false);
  });

  test('settings change only the parts of an option that they name', () {
    final json = EditorOptions.fromJson({
      'padding': {'top': 10, 'bottom': 20},
      'minimap': {'size': 'fit', 'scale': 2, 'side': 'left'},
      'scrollbar': {'arrowSize': 3},
    });
    final values = EditorOptions(
      padding: const EditorPadding(top: 10, bottom: 20),
      minimap: const EditorMinimapOptions(size: .fit, scale: 2, side: .left),
      scrollbar: const EditorScrollbarOptions(arrowSize: 3),
    );
    final update = EditorOptions.fromJson({
      'padding': {'top': 1},
      'minimap': {'enabled': false, 'scale': 'x'},
      'scrollbar': {'verticalHasArrows': true},
    });
    for (final options in [json, values]) {
      final updated = options.updatedWith(update).validate();
      expect(updated.get(.padding), const EditorPadding(top: 1, bottom: 20));
      expect(
        updated.get(.minimap),
        const EditorMinimapOptions(enabled: false, size: .fit, side: .left),
      );
      expect(
        updated.get(.scrollbar),
        const EditorScrollbarOptions(arrowSize: 3, verticalHasArrows: true),
      );
      // A value has all parts.
      expect(
        options
            .updatedWith(EditorOptions(padding: const EditorPadding(top: 1)))
            .validate()
            .get(.padding),
        const EditorPadding(top: 1),
      );
      // Anything else takes the place of all parts.
      expect(
        options
            .updatedWith(EditorOptions.fromJson({'padding': null}))
            .validate()
            .get(.padding),
        const EditorPadding(),
      );
    }
    expect(
      EditorOptions().updatedWith(update).validate().get(.padding),
      const EditorPadding(top: 1),
    );
  });

  // Not compared with ==, which reads the same parts as the update.
  group('no part of an option is lost', () {
    void check<T>(
      EditorOption<T> option,
      List<(T, Object? Function(T))> parts,
      EditorOptions Function(T) optionsWith,
    ) {
      test('in $option', () {
        final values = [
          option.defaultValue,
          for (final (value, _) in parts) value,
        ];
        expect({...values}, hasLength(values.length), reason: 'all differ');
        for (final (value, read) in parts) {
          expect(read(value), isNot(read(option.defaultValue)));
          final updated = optionsWith(value)
              .updatedWith(
                EditorOptions.fromJson({option.name: <String, Object>{}}),
              )
              .validate()
              .get(option);
          expect(read(updated), read(value), reason: '$value');
        }
      });
    }

    check<EditorPadding>(.padding, [
      (const EditorPadding(top: 1), (it) => it.top),
      (const EditorPadding(bottom: 1), (it) => it.bottom),
    ], (value) => EditorOptions(padding: value));
    check<EditorMinimapOptions>(.minimap, [
      (const EditorMinimapOptions(enabled: false), (it) => it.enabled),
      (const EditorMinimapOptions(side: .left), (it) => it.side),
      (const EditorMinimapOptions(size: .fill), (it) => it.size),
      (const EditorMinimapOptions(showSlider: .always), (it) => it.showSlider),
      (
        const EditorMinimapOptions(renderCharacters: false),
        (it) => it.renderCharacters,
      ),
      (const EditorMinimapOptions(maxColumn: 7), (it) => it.maxColumn),
      (const EditorMinimapOptions(scale: 2), (it) => it.scale),
    ], (value) => EditorOptions(minimap: value));
    check<EditorStickyScrollOptions>(.stickyScroll, [
      (const EditorStickyScrollOptions(enabled: false), (it) => it.enabled),
      (
        const EditorStickyScrollOptions(maxLineCount: 7),
        (it) => it.maxLineCount,
      ),
      (
        const EditorStickyScrollOptions(defaultModel: .foldingProviderModel),
        (it) => it.defaultModel,
      ),
      (
        const EditorStickyScrollOptions(scrollWithEditor: false),
        (it) => it.scrollWithEditor,
      ),
    ], (value) => EditorOptions(stickyScroll: value));
    check<EditorScrollbarOptions>(.scrollbar, [
      (const EditorScrollbarOptions(arrowSize: 7), (it) => it.arrowSize),
      (
        const EditorScrollbarOptions(verticalHasArrows: true),
        (it) => it.verticalHasArrows,
      ),
      (
        const EditorScrollbarOptions(horizontalScrollbarSize: 7),
        (it) => it.horizontalScrollbarSize,
      ),
      (
        const EditorScrollbarOptions(verticalScrollbarSize: 7),
        (it) => it.verticalScrollbarSize,
      ),
      (
        const EditorScrollbarOptions(horizontal: .hidden),
        (it) => it.horizontal,
      ),
      (const EditorScrollbarOptions(vertical: .hidden), (it) => it.vertical),
      (const EditorScrollbarOptions(useShadows: false), (it) => it.useShadows),
      (
        const EditorScrollbarOptions(horizontalHasArrows: true),
        (it) => it.horizontalHasArrows,
      ),
      (
        const EditorScrollbarOptions(horizontalSliderSize: 7),
        (it) => it.horizontalSliderSize,
      ),
      (
        const EditorScrollbarOptions(verticalSliderSize: 7),
        (it) => it.verticalSliderSize,
      ),
      (
        const EditorScrollbarOptions(handleMouseWheel: false),
        (it) => it.handleMouseWheel,
      ),
      (
        const EditorScrollbarOptions(alwaysConsumeMouseWheel: false),
        (it) => it.alwaysConsumeMouseWheel,
      ),
      (
        const EditorScrollbarOptions(scrollByPage: true),
        (it) => it.scrollByPage,
      ),
      (
        const EditorScrollbarOptions(
          ignoreHorizontalScrollbarInContentHeight: true,
        ),
        (it) => it.ignoreHorizontalScrollbarInContentHeight,
      ),
    ], (value) => EditorOptions(scrollbar: value));
    check<EditorHoverOptions>(.hover, [
      (const EditorHoverOptions(enabled: .off), (it) => it.enabled),
      (const EditorHoverOptions(delay: 7), (it) => it.delay),
      (const EditorHoverOptions(hidingDelay: 7), (it) => it.hidingDelay),
      (const EditorHoverOptions(sticky: false), (it) => it.sticky),
      (const EditorHoverOptions(above: false), (it) => it.above),
      (
        const EditorHoverOptions(showLongLineWarning: false),
        (it) => it.showLongLineWarning,
      ),
    ], (value) => EditorOptions(hover: value));
    check<EditorCommentsOptions>(.comments, [
      (const EditorCommentsOptions(insertSpace: false), (it) => it.insertSpace),
      (
        const EditorCommentsOptions(ignoreEmptyLines: false),
        (it) => it.ignoreEmptyLines,
      ),
    ], (value) => EditorOptions(comments: value));
    check<EditorSmartSelectOptions>(.smartSelect, [
      (
        const EditorSmartSelectOptions(
          selectLeadingAndTrailingWhitespace: false,
        ),
        (it) => it.selectLeadingAndTrailingWhitespace,
      ),
      (
        const EditorSmartSelectOptions(selectSubwords: false),
        (it) => it.selectSubwords,
      ),
    ], (value) => EditorOptions(smartSelect: value));
    check<EditorSuggestOptions>(.suggest, [
      (const EditorSuggestOptions(insertMode: .replace), (it) => it.insertMode),
      (
        const EditorSuggestOptions(selectionMode: .never),
        (it) => it.selectionMode,
      ),
      (
        const EditorSuggestOptions(previewMode: .prefix),
        (it) => it.previewMode,
      ),
      (
        const EditorSuggestOptions(filterGraceful: false),
        (it) => it.filterGraceful,
      ),
      (
        const EditorSuggestOptions(snippetsPreventQuickSuggestions: true),
        (it) => it.snippetsPreventQuickSuggestions,
      ),
      (
        const EditorSuggestOptions(localityBonus: true),
        (it) => it.localityBonus,
      ),
      (
        const EditorSuggestOptions(shareSuggestSelections: true),
        (it) => it.shareSuggestSelections,
      ),
      (
        const EditorSuggestOptions(reopenOnDelete: true),
        (it) => it.reopenOnDelete,
      ),
      (const EditorSuggestOptions(showIcons: false), (it) => it.showIcons),
      (
        const EditorSuggestOptions(showStatusBar: true),
        (it) => it.showStatusBar,
      ),
      (const EditorSuggestOptions(preview: true), (it) => it.preview),
      (
        const EditorSuggestOptions(showInlineDetails: false),
        (it) => it.showInlineDetails,
      ),
      (
        const EditorSuggestOptions(fitWidthToDetails: true),
        (it) => it.fitWidthToDetails,
      ),
      (
        const EditorSuggestOptions(showDeprecated: false),
        (it) => it.showDeprecated,
      ),
      (
        const EditorSuggestOptions(matchOnWordStartOnly: false),
        (it) => it.matchOnWordStartOnly,
      ),
      (
        const EditorSuggestOptions(hiddenKinds: {.method}),
        (it) => it.hiddenKinds,
      ),
    ], (value) => EditorOptions(suggest: value));
    // Settings know only one color.
    check<EditorSuggestOptions>(.suggest, [
      (
        const EditorSuggestOptions(hiddenKinds: {.color, .customColor}),
        (it) => it.hiddenKinds,
      ),
    ], (_) => EditorOptions(suggest: const .new(hiddenKinds: {.customColor})));
    check<EditorFindOptions>(.find, [
      (
        const EditorFindOptions(cursorMoveOnType: false),
        (it) => it.cursorMoveOnType,
      ),
      (const EditorFindOptions(findOnType: false), (it) => it.findOnType),
      (
        const EditorFindOptions(seedSearchStringFromSelection: .never),
        (it) => it.seedSearchStringFromSelection,
      ),
      (
        const EditorFindOptions(autoFindInSelection: .always),
        (it) => it.autoFindInSelection,
      ),
      (
        const EditorFindOptions(globalFindClipboard: true),
        (it) => it.globalFindClipboard,
      ),
      (
        const EditorFindOptions(addExtraSpaceOnTop: false),
        (it) => it.addExtraSpaceOnTop,
      ),
      (const EditorFindOptions(loop: false), (it) => it.loop),
      (const EditorFindOptions(closeOnResult: true), (it) => it.closeOnResult),
      (const EditorFindOptions(history: .never), (it) => it.history),
      (
        const EditorFindOptions(replaceHistory: .never),
        (it) => it.replaceHistory,
      ),
    ], (value) => EditorOptions(find: value));
    check<EditorQuickSuggestionsOptions>(.quickSuggestions, [
      (const EditorQuickSuggestionsOptions(other: .off), (it) => it.other),
      (
        const EditorQuickSuggestionsOptions(comments: .inline),
        (it) => it.comments,
      ),
      (const EditorQuickSuggestionsOptions(strings: .on), (it) => it.strings),
    ], (value) => EditorOptions(quickSuggestions: value));
    check<EditorUnicodeHighlightOptions>(.unicodeHighlight, [
      (
        const EditorUnicodeHighlightOptions(nonBasicAscii: .never),
        (it) => it.nonBasicAscii,
      ),
      (
        const EditorUnicodeHighlightOptions(invisibleCharacters: false),
        (it) => it.invisibleCharacters,
      ),
      (
        const EditorUnicodeHighlightOptions(ambiguousCharacters: false),
        (it) => it.ambiguousCharacters,
      ),
      (
        const EditorUnicodeHighlightOptions(includeComments: .always),
        (it) => it.includeComments,
      ),
      (
        const EditorUnicodeHighlightOptions(includeStrings: .never),
        (it) => it.includeStrings,
      ),
      (
        const EditorUnicodeHighlightOptions(allowedCharacters: {'x'}),
        (it) => it.allowedCharacters,
      ),
      (
        const EditorUnicodeHighlightOptions(allowedLocales: {'vi'}),
        (it) => it.allowedLocales,
      ),
    ], (value) => EditorOptions(unicodeHighlight: value));
  });

  test('an option can get its default back', () {
    final options = EditorOptions(
      readOnly: true,
      multiCursorLimit: 3,
    ).without({.readOnly, .useTabStops});
    expect(options.validate().get(.readOnly), false);
    expect(options.validate().get(.multiCursorLimit), 3);
    expect(options.validate().get(.useTabStops), true);
  });

  group('computed options', () {
    test('have a default before anything is measured', () {
      expect(
        EditorOption.layoutInfo.defaultValue,
        const EditorLayoutInfo(width: 0, height: 0),
      );
      // As `FONT_INFO_DEFAULT` of upstream, but without a name.
      final FontInfo font = EditorOption.fontInfo.defaultValue;
      expect([
        font.pixelRatio,
        font.fontSize,
        font.lineHeight,
        font.letterSpacing,
        font.typicalHalfwidthCharacterWidth,
        font.typicalFullwidthCharacterWidth,
        font.spaceWidth,
        font.middotWidth,
        font.wsmiddotWidth,
        font.maxDigitWidth,
      ], everyElement(0));
      expect([
        font.fontFamily,
        font.fontWeight,
        font.fontFeatureSettings,
        font.fontVariationSettings,
      ], everyElement(''));
      expect([
        font.isMonospace,
        font.canUseHalfwidthRightwardsArrow,
        font.isTrusted,
      ], everyElement(false));
    });

    test('have an environment with one line on a plain screen', () {
      final environment = EnvironmentalOptions(
        outerWidth: 1,
        outerHeight: 1,
        fontInfo: createTestFontInfo(),
        emptySelectionClipboard: true,
      );
      expect(environment.pixelRatio, 1);
      expect(environment.accessibilitySupport, AccessibilitySupport.unknown);
      expect(environment.isDominatedByLongLines, false);
      expect(environment.viewLineCount, 1);
      expect(environment.lineNumbersDigitCount, 1);
      expect(environment.glyphMarginDecorationLaneCount, 1);
      expect(environment.tabFocusMode, false);
      expect(environment.memory, isNull);
    });

    test('come from the environment', () {
      final fontInfo = createTestFontInfo();
      final options = _compute(
        EditorOptions(),
        _environment(outerWidth: 640.7, outerHeight: 480.9, fontInfo: fontInfo),
      );
      expect(options.get(.fontInfo), same(fontInfo));
      final EditorLayoutInfo(:width, :height) = options.get(.layoutInfo);
      expect((width, height), (640, 480));
    });

    test('cannot be set', () {
      final options = _compute(
        EditorOptions.fromJson({
          'fontInfo': const FontInfo.unknown(),
          'layoutInfo': const EditorLayoutInfo(width: 1, height: 1),
          'unknown': 1,
        }),
      );
      expect(options.changesFrom(_compute(EditorOptions())), isNull);
    });

    test('change with the environment', () {
      final before = _compute(EditorOptions());
      List<EditorOption<Object?>> changes(EnvironmentalOptions environment) => [
        ...EditorOption.values.where(
          _compute(
            EditorOptions(),
            environment,
          ).changesFrom(before)!.hasChanged,
        ),
      ];
      expect(changes(_environment(outerHeight: 50)), [EditorOption.layoutInfo]);
      expect(changes(_environment(outerWidth: 50)), [EditorOption.layoutInfo]);
      expect(changes(_environment(fontInfo: const .unknown())), [
        EditorOption.fontSize,
        EditorOption.fontVariations,
        EditorOption.lineHeight,
        EditorOption.fontInfo,
        EditorOption.layoutInfo,
      ]);
      expect(changes(_environment(emptySelectionClipboard: false)), [
        EditorOption.emptySelectionClipboard,
      ]);
      expect(changes(_environment(tabFocusMode: true)), [
        EditorOption.tabFocusMode,
      ]);
    });
  });

  test('two fonts are equal if all of them is', () {
    FontInfo font({
      double pixelRatio = 1,
      String fontFamily = 'a',
      String fontWeight = 'b',
      double fontSize = 2,
      String fontFeatureSettings = 'c',
      String fontVariationSettings = 'd',
      int lineHeight = 3,
      double letterSpacing = 4,
      bool isMonospace = true,
      double typicalHalfwidthCharacterWidth = 5,
      double typicalFullwidthCharacterWidth = 6,
      bool canUseHalfwidthRightwardsArrow = true,
      double spaceWidth = 7,
      double middotWidth = 8,
      double wsmiddotWidth = 9,
      double maxDigitWidth = 10,
      bool isTrusted = true,
    }) => FontInfo(
      pixelRatio: pixelRatio,
      fontFamily: fontFamily,
      fontWeight: fontWeight,
      fontSize: fontSize,
      fontFeatureSettings: fontFeatureSettings,
      fontVariationSettings: fontVariationSettings,
      lineHeight: lineHeight,
      letterSpacing: letterSpacing,
      isMonospace: isMonospace,
      typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
      typicalFullwidthCharacterWidth: typicalFullwidthCharacterWidth,
      canUseHalfwidthRightwardsArrow: canUseHalfwidthRightwardsArrow,
      spaceWidth: spaceWidth,
      middotWidth: middotWidth,
      wsmiddotWidth: wsmiddotWidth,
      maxDigitWidth: maxDigitWidth,
      isTrusted: isTrusted,
    );

    expect(font(), font());
    expect(font().hashCode, font().hashCode);
    for (final (i, other) in [
      font(pixelRatio: 0),
      font(fontFamily: ''),
      font(fontWeight: ''),
      font(fontSize: 0),
      font(fontFeatureSettings: ''),
      font(fontVariationSettings: ''),
      font(lineHeight: 0),
      font(letterSpacing: 0),
      font(isMonospace: false),
      font(typicalHalfwidthCharacterWidth: 0),
      font(typicalFullwidthCharacterWidth: 0),
      font(canUseHalfwidthRightwardsArrow: false),
      font(spaceWidth: 0),
      font(middotWidth: 0),
      font(wsmiddotWidth: 0),
      font(maxDigitWidth: 0),
      font(isTrusted: false),
    ].indexed) {
      expect(other, isNot(font()), reason: '$i');
    }

    // The base class compares less, and does not take them for equal either.
    const bare = BareFontInfo(
      pixelRatio: 1,
      fontFamily: 'a',
      fontWeight: 'b',
      fontSize: 2,
      fontFeatureSettings: 'c',
      fontVariationSettings: 'd',
      lineHeight: 3,
      letterSpacing: 4,
    );
    expect(bare, isNot(font()));
    expect(font(), isNot(bare));
  });
}
