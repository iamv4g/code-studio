import '../../../base/common/color.dart';
import '../../../platform/theme/common/color_registry.dart';
import '../../../platform/theme/common/theme_service.dart';

// Definition of the editor colors

/// Background color for the highlight of line at the cursor position.
const kEditorLineHighlight = ColorContribution.all(
  'editor.lineHighlightBackground',
  null,
);

/// Background color for the highlight of line at the cursor position when the
/// editor is not focused.
const kEditorInactiveLineHighlight = ColorContribution.all(
  'editor.inactiveLineHighlightBackground',
  kEditorLineHighlight,
);

/// Background color for the border around the line at the cursor position.
const kEditorLineHighlightBorder = ColorContribution(
  'editor.lineHighlightBorder',
  dark: .hex('#282828'),
  light: .hex('#eeeeee'),
  hcDark: .hex('#f38518'),
  hcLight: kContrastBorder,
);

/// Background color of highlighted ranges, like by quick open and find
/// features. The color must not be opaque so as not to hide underlying
/// decorations.
const kEditorRangeHighlight = ColorContribution(
  'editor.rangeHighlightBackground',
  dark: .hex('#ffffff0b'),
  light: .hex('#fdff0033'),
  hcDark: null,
  hcLight: null,
);

/// Background color of the border around highlighted ranges.
const kEditorRangeHighlightBorder = ColorContribution(
  'editor.rangeHighlightBorder',
  dark: null,
  light: null,
  hcDark: kActiveContrastBorder,
  hcLight: kActiveContrastBorder,
);

/// Background color of highlighted symbol, like for go to definition or go
/// next/previous symbol. The color must not be opaque so as not to hide
/// underlying decorations.
const kEditorSymbolHighlight = ColorContribution(
  'editor.symbolHighlightBackground',
  dark: kEditorFindMatchHighlight,
  light: kEditorFindMatchHighlight,
  hcDark: null,
  hcLight: null,
);

/// Background color of the border around highlighted symbols.
const kEditorSymbolHighlightBorder = ColorContribution(
  'editor.symbolHighlightBorder',
  dark: null,
  light: null,
  hcDark: kActiveContrastBorder,
  hcLight: kActiveContrastBorder,
);

/// Color of the editor cursor.
const kEditorCursorForeground = ColorContribution(
  'editorCursor.foreground',
  dark: .hex('#AEAFAD'),
  light: .hex('#000000'),
  hcDark: .hex('#ffffff'),
  hcLight: .hex('#0F4A85'),
);

/// The background color of the editor cursor. Allows customizing the color of a
/// character overlapped by a block cursor.
const kEditorCursorBackground = ColorContribution.all(
  'editorCursor.background',
  null,
);

/// Color of the primary editor cursor when multiple cursors are present.
const kEditorMultiCursorPrimaryForeground = ColorContribution.all(
  'editorMultiCursor.primary.foreground',
  kEditorCursorForeground,
);

/// The background color of the primary editor cursor when multiple cursors are
/// present. Allows customizing the color of a character overlapped by a block
/// cursor.
const kEditorMultiCursorPrimaryBackground = ColorContribution.all(
  'editorMultiCursor.primary.background',
  kEditorCursorBackground,
);

/// Color of secondary editor cursors when multiple cursors are present.
const kEditorMultiCursorSecondaryForeground = ColorContribution.all(
  'editorMultiCursor.secondary.foreground',
  kEditorCursorForeground,
);

/// The background color of secondary editor cursors when multiple cursors are
/// present. Allows customizing the color of a character overlapped by a block
/// cursor.
const kEditorMultiCursorSecondaryBackground = ColorContribution.all(
  'editorMultiCursor.secondary.background',
  kEditorCursorBackground,
);

/// Color of whitespace characters in the editor.
const kEditorWhitespaces = ColorContribution(
  'editorWhitespace.foreground',
  dark: .hex('#e3e4e229'),
  light: .hex('#33333333'),
  hcDark: .hex('#e3e4e229'),
  hcLight: .hex('#CCCCCC'),
);

/// Color of the indicator shown at the end of a soft wrapped line in the
/// editor.
const kEditorWordWrapIndicator = ColorContribution.all(
  'editorWordWrapIndicator.foreground',
  kEditorWhitespaces,
);

/// Color of editor line numbers.
const kEditorLineNumbers = ColorContribution(
  'editorLineNumber.foreground',
  dark: .hex('#858585'),
  light: .hex('#237893'),
  hcDark: .hex('#ffffff'),
  hcLight: .hex('#292929'),
);

/// Color of the editor indentation guides.
///
/// 'editorIndentGuide.background' is deprecated. Use
/// 'editorIndentGuide.background1' instead.
const kDeprecatedEditorIndentGuides = ColorContribution.all(
  'editorIndentGuide.background',
  kEditorWhitespaces,
);

/// Color of the active editor indentation guides.
///
/// 'editorIndentGuide.activeBackground' is deprecated. Use
/// 'editorIndentGuide.activeBackground1' instead.
const kDeprecatedEditorActiveIndentGuides = ColorContribution.all(
  'editorIndentGuide.activeBackground',
  kEditorWhitespaces,
);

/// Color of the editor indentation guides (1).
const kEditorIndentGuide1 = ColorContribution.all(
  'editorIndentGuide.background1',
  kDeprecatedEditorIndentGuides,
);

/// Color of the editor indentation guides (2).
const kEditorIndentGuide2 = ColorContribution.all(
  'editorIndentGuide.background2',
  .hex('#00000000'),
);

/// Color of the editor indentation guides (3).
const kEditorIndentGuide3 = ColorContribution.all(
  'editorIndentGuide.background3',
  .hex('#00000000'),
);

/// Color of the editor indentation guides (4).
const kEditorIndentGuide4 = ColorContribution.all(
  'editorIndentGuide.background4',
  .hex('#00000000'),
);

/// Color of the editor indentation guides (5).
const kEditorIndentGuide5 = ColorContribution.all(
  'editorIndentGuide.background5',
  .hex('#00000000'),
);

/// Color of the editor indentation guides (6).
const kEditorIndentGuide6 = ColorContribution.all(
  'editorIndentGuide.background6',
  .hex('#00000000'),
);

/// Color of the active editor indentation guides (1).
const kEditorActiveIndentGuide1 = ColorContribution.all(
  'editorIndentGuide.activeBackground1',
  kDeprecatedEditorActiveIndentGuides,
);

/// Color of the active editor indentation guides (2).
const kEditorActiveIndentGuide2 = ColorContribution.all(
  'editorIndentGuide.activeBackground2',
  .hex('#00000000'),
);

/// Color of the active editor indentation guides (3).
const kEditorActiveIndentGuide3 = ColorContribution.all(
  'editorIndentGuide.activeBackground3',
  .hex('#00000000'),
);

/// Color of the active editor indentation guides (4).
const kEditorActiveIndentGuide4 = ColorContribution.all(
  'editorIndentGuide.activeBackground4',
  .hex('#00000000'),
);

/// Color of the active editor indentation guides (5).
const kEditorActiveIndentGuide5 = ColorContribution.all(
  'editorIndentGuide.activeBackground5',
  .hex('#00000000'),
);

/// Color of the active editor indentation guides (6).
const kEditorActiveIndentGuide6 = ColorContribution.all(
  'editorIndentGuide.activeBackground6',
  .hex('#00000000'),
);

/// Color of editor active line number
///
/// Id is deprecated. Use 'editorLineNumber.activeForeground' instead.
const _kDeprecatedEditorActiveLineNumber = ColorContribution(
  'editorActiveLineNumber.foreground',
  dark: .hex('#c6c6c6'),
  light: .hex('#0B216F'),
  hcDark: kActiveContrastBorder,
  hcLight: kActiveContrastBorder,
);

/// Color of editor active line number
const kEditorActiveLineNumber = ColorContribution.all(
  'editorLineNumber.activeForeground',
  _kDeprecatedEditorActiveLineNumber,
);

/// Color of the final editor line when editor.renderFinalNewline is set to
/// dimmed.
const kEditorDimmedLineNumber = ColorContribution.all(
  'editorLineNumber.dimmedForeground',
  null,
);

/// Color of the editor rulers.
const kEditorRuler = ColorContribution(
  'editorRuler.foreground',
  dark: .hex('#5A5A5A'),
  light: .hex('#d3d3d3'),
  hcDark: .hex('#ffffff'),
  hcLight: .hex('#292929'),
);

/// Foreground color of editor CodeLens
const kEditorCodeLensForeground = ColorContribution(
  'editorCodeLens.foreground',
  dark: .hex('#999999'),
  light: .hex('#919191'),
  hcDark: .hex('#999999'),
  hcLight: .hex('#292929'),
);

/// Background color behind matching brackets
const kEditorBracketMatchBackground = ColorContribution(
  'editorBracketMatch.background',
  dark: .hex('#0064001a'),
  light: .hex('#0064001a'),
  hcDark: .hex('#0064001a'),
  hcLight: .hex('#0000'),
);

/// Color for matching brackets boxes
const kEditorBracketMatchBorder = ColorContribution(
  'editorBracketMatch.border',
  dark: .hex('#888'),
  light: .hex('#B9B9B9'),
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

/// Foreground color for matching brackets
const kEditorBracketMatchForeground = ColorContribution.all(
  'editorBracketMatch.foreground',
  null,
);

/// The marks of matching brackets in the overview ruler. Upstream registers it with
/// the contribution.
const kEditorOverviewRulerBracketMatchForeground = ColorContribution.all(
  'editorOverviewRuler.bracketMatchForeground',
  .hex('#A0A0A0'),
);

// The marks of the other places with a symbol. Upstream registers these with the
// contribution.

/// Background color of a symbol where it is read. The color must not be opaque so as not
/// to hide underlying decorations.
const kEditorWordHighlightBackground = ColorContribution(
  'editor.wordHighlightBackground',
  dark: .hex('#575757B8'),
  light: .hex('#57575740'),
  hcDark: null,
  hcLight: null,
);

/// Background color of a symbol where it is written. The color must not be opaque so as
/// not to hide underlying decorations.
const kEditorWordHighlightStrongBackground = ColorContribution(
  'editor.wordHighlightStrongBackground',
  dark: .hex('#004972B8'),
  light: .hex('#0e639c40'),
  hcDark: null,
  hcLight: null,
);

/// Background color of a place with the same text as a symbol. The color must not be
/// opaque so as not to hide underlying decorations.
const kEditorWordHighlightTextBackground = ColorContribution.all(
  'editor.wordHighlightTextBackground',
  kEditorWordHighlightBackground,
);

/// Border color of a symbol where it is read.
const kEditorWordHighlightBorder = ColorContribution(
  'editor.wordHighlightBorder',
  dark: null,
  light: null,
  hcDark: kActiveContrastBorder,
  hcLight: kActiveContrastBorder,
);

/// Border color of a symbol where it is written.
const kEditorWordHighlightStrongBorder = ColorContribution(
  'editor.wordHighlightStrongBorder',
  dark: null,
  light: null,
  hcDark: kActiveContrastBorder,
  hcLight: kActiveContrastBorder,
);

/// Border color of a place with the same text as a symbol.
const kEditorWordHighlightTextBorder = ColorContribution.all(
  'editor.wordHighlightTextBorder',
  kEditorWordHighlightBorder,
);

/// The marks of symbols in the overview ruler. The color must not be opaque so as not to
/// hide underlying decorations.
const kEditorOverviewRulerWordHighlightForeground = ColorContribution.all(
  'editorOverviewRuler.wordHighlightForeground',
  .hex('#A0A0A0CC'),
);

/// The marks in the overview ruler where a symbol is written. The color must not be opaque
/// so as not to hide underlying decorations.
const kEditorOverviewRulerWordHighlightStrongForeground = ColorContribution.all(
  'editorOverviewRuler.wordHighlightStrongForeground',
  .hex('#C0A0C0CC'),
);

/// The marks in the overview ruler of places with the same text as a symbol. The color
/// must not be opaque so as not to hide underlying decorations.
const kEditorOverviewRulerWordHighlightTextForeground = ColorContribution.all(
  'editorOverviewRuler.wordHighlightTextForeground',
  kOverviewRulerSelectionHighlightForeground,
);

/// Color of the overview ruler border.
const kEditorOverviewRulerBorder = ColorContribution(
  'editorOverviewRuler.border',
  dark: .hex('#7f7f7f4d'),
  light: .hex('#7f7f7f4d'),
  hcDark: .hex('#7f7f7f4d'),
  hcLight: .hex('#666666'),
);

/// Background color of the editor overview ruler.
const kEditorOverviewRulerBackground = ColorContribution.all(
  'editorOverviewRuler.background',
  null,
);

/// Background color of the editor gutter. The gutter contains the glyph margins
/// and the line numbers.
const kEditorGutter = ColorContribution.all(
  'editorGutter.background',
  kEditorBackground,
);

/// Color of the folding control in the editor gutter.
const kEditorGutterFoldingControlForeground = ColorContribution.all(
  'editorGutter.foldingControlForeground',
  kIconForeground,
);

/// Border color of unnecessary (unused) source code in the editor.
const kEditorUnnecessaryCodeBorder = ColorContribution(
  'editorUnnecessaryCode.border',
  dark: null,
  light: null,
  hcDark: .transparent(.hex('#fff'), 0.8),
  hcLight: kContrastBorder,
);

/// Opacity of unnecessary (unused) source code in the editor. For example,
/// "#000000c0" will render the code with 75% opacity. For high contrast themes,
/// use the 'editorUnnecessaryCode.border' theme color to underline unnecessary
/// code instead of fading it out.
const kEditorUnnecessaryCodeOpacity = ColorContribution(
  'editorUnnecessaryCode.opacity',
  dark: .hex('#000a'),
  light: .hex('#0007'),
  hcDark: null,
  hcLight: null,
);

/// Border color of ghost text in the editor.
const kGhostTextBorder = ColorContribution(
  'editorGhostText.border',
  dark: null,
  light: null,
  hcDark: .transparent(.hex('#fff'), 0.8),
  hcLight: .transparent(.hex('#292929'), 0.8),
);

/// Foreground color of the ghost text in the editor.
const kGhostTextForeground = ColorContribution(
  'editorGhostText.foreground',
  dark: .hex('#ffffff56'),
  light: .hex('#0007'),
  hcDark: null,
  hcLight: null,
);

/// Background color of the ghost text in the editor.
const kGhostTextBackground = ColorContribution.all(
  'editorGhostText.background',
  null,
);

/// Overview ruler marker color for range highlights. The color must not be
/// opaque so as not to hide underlying decorations.
const kOverviewRulerRangeHighlight = ColorContribution.all(
  'editorOverviewRuler.rangeHighlightForeground',
  .transparent(.hex('#007acc'), 0.6),
);

/// Overview ruler marker color for errors.
const kOverviewRulerError = ColorContribution(
  'editorOverviewRuler.errorForeground',
  dark: .transparent(.hex('#ff1212'), 0.7),
  light: .transparent(.hex('#ff1212'), 0.7),
  hcDark: .hex('#ff3232'),
  hcLight: .hex('#B5200D'),
);

/// Overview ruler marker color for warnings.
const kOverviewRulerWarning = ColorContribution(
  'editorOverviewRuler.warningForeground',
  dark: kEditorWarningForeground,
  light: kEditorWarningForeground,
  hcDark: kEditorWarningBorder,
  hcLight: kEditorWarningBorder,
);

/// Overview ruler marker color for infos.
const kOverviewRulerInfo = ColorContribution(
  'editorOverviewRuler.infoForeground',
  dark: kEditorInfoForeground,
  light: kEditorInfoForeground,
  hcDark: kEditorInfoBorder,
  hcLight: kEditorInfoBorder,
);

/// Foreground color of brackets (1). Requires enabling bracket pair
/// colorization.
const kEditorBracketHighlightingForeground1 = ColorContribution(
  'editorBracketHighlight.foreground1',
  dark: .hex('#FFD700'),
  light: .hex('#0431FAFF'),
  hcDark: .hex('#FFD700'),
  hcLight: .hex('#0431FAFF'),
);

/// Foreground color of brackets (2). Requires enabling bracket pair
/// colorization.
const kEditorBracketHighlightingForeground2 = ColorContribution(
  'editorBracketHighlight.foreground2',
  dark: .hex('#DA70D6'),
  light: .hex('#319331FF'),
  hcDark: .hex('#DA70D6'),
  hcLight: .hex('#319331FF'),
);

/// Foreground color of brackets (3). Requires enabling bracket pair
/// colorization.
const kEditorBracketHighlightingForeground3 = ColorContribution(
  'editorBracketHighlight.foreground3',
  dark: .hex('#179FFF'),
  light: .hex('#7B3814FF'),
  hcDark: .hex('#87CEFA'),
  hcLight: .hex('#7B3814FF'),
);

/// Foreground color of brackets (4). Requires enabling bracket pair
/// colorization.
const kEditorBracketHighlightingForeground4 = ColorContribution.all(
  'editorBracketHighlight.foreground4',
  .hex('#00000000'),
);

/// Foreground color of brackets (5). Requires enabling bracket pair
/// colorization.
const kEditorBracketHighlightingForeground5 = ColorContribution.all(
  'editorBracketHighlight.foreground5',
  .hex('#00000000'),
);

/// Foreground color of brackets (6). Requires enabling bracket pair
/// colorization.
const kEditorBracketHighlightingForeground6 = ColorContribution.all(
  'editorBracketHighlight.foreground6',
  .hex('#00000000'),
);

/// Foreground color of unexpected brackets.
const kEditorBracketHighlightingUnexpectedBracketForeground = ColorContribution(
  'editorBracketHighlight.unexpectedBracket.foreground',
  dark: .transparent(.hex('#ff1212'), 0.8),
  light: .transparent(.hex('#ff1212'), 0.8),
  hcDark: .hex('#ff3232'),
  hcLight: .hex('#B5200D'),
);

/// Background color of inactive bracket pair guides (1). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideBackground1 = ColorContribution.all(
  'editorBracketPairGuide.background1',
  .hex('#00000000'),
);

/// Background color of inactive bracket pair guides (2). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideBackground2 = ColorContribution.all(
  'editorBracketPairGuide.background2',
  .hex('#00000000'),
);

/// Background color of inactive bracket pair guides (3). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideBackground3 = ColorContribution.all(
  'editorBracketPairGuide.background3',
  .hex('#00000000'),
);

/// Background color of inactive bracket pair guides (4). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideBackground4 = ColorContribution.all(
  'editorBracketPairGuide.background4',
  .hex('#00000000'),
);

/// Background color of inactive bracket pair guides (5). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideBackground5 = ColorContribution.all(
  'editorBracketPairGuide.background5',
  .hex('#00000000'),
);

/// Background color of inactive bracket pair guides (6). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideBackground6 = ColorContribution.all(
  'editorBracketPairGuide.background6',
  .hex('#00000000'),
);

/// Background color of active bracket pair guides (1). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideActiveBackground1 = ColorContribution.all(
  'editorBracketPairGuide.activeBackground1',
  .hex('#00000000'),
);

/// Background color of active bracket pair guides (2). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideActiveBackground2 = ColorContribution.all(
  'editorBracketPairGuide.activeBackground2',
  .hex('#00000000'),
);

/// Background color of active bracket pair guides (3). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideActiveBackground3 = ColorContribution.all(
  'editorBracketPairGuide.activeBackground3',
  .hex('#00000000'),
);

/// Background color of active bracket pair guides (4). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideActiveBackground4 = ColorContribution.all(
  'editorBracketPairGuide.activeBackground4',
  .hex('#00000000'),
);

/// Background color of active bracket pair guides (5). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideActiveBackground5 = ColorContribution.all(
  'editorBracketPairGuide.activeBackground5',
  .hex('#00000000'),
);

/// Background color of active bracket pair guides (6). Requires enabling
/// bracket pair guides.
const kEditorBracketPairGuideActiveBackground6 = ColorContribution.all(
  'editorBracketPairGuide.activeBackground6',
  .hex('#00000000'),
);

/// Border color used to highlight unicode characters.
const kEditorUnicodeHighlightBorder = ColorContribution.all(
  'editorUnicodeHighlight.border',
  kEditorWarningForeground,
);

/// Background color used to highlight unicode characters.
const kEditorUnicodeHighlightBackground = ColorContribution.all(
  'editorUnicodeHighlight.background',
  kEditorWarningBackground,
);

const _kColors = [
  kEditorLineHighlight,
  kEditorInactiveLineHighlight,
  kEditorLineHighlightBorder,
  kEditorRangeHighlight,
  kEditorRangeHighlightBorder,
  kEditorSymbolHighlight,
  kEditorSymbolHighlightBorder,
  kEditorCursorForeground,
  kEditorCursorBackground,
  kEditorMultiCursorPrimaryForeground,
  kEditorMultiCursorPrimaryBackground,
  kEditorMultiCursorSecondaryForeground,
  kEditorMultiCursorSecondaryBackground,
  kEditorWhitespaces,
  kEditorWordWrapIndicator,
  kEditorLineNumbers,
  kDeprecatedEditorIndentGuides,
  kDeprecatedEditorActiveIndentGuides,
  kEditorIndentGuide1,
  kEditorIndentGuide2,
  kEditorIndentGuide3,
  kEditorIndentGuide4,
  kEditorIndentGuide5,
  kEditorIndentGuide6,
  kEditorActiveIndentGuide1,
  kEditorActiveIndentGuide2,
  kEditorActiveIndentGuide3,
  kEditorActiveIndentGuide4,
  kEditorActiveIndentGuide5,
  kEditorActiveIndentGuide6,
  _kDeprecatedEditorActiveLineNumber,
  kEditorActiveLineNumber,
  kEditorDimmedLineNumber,
  kEditorRuler,
  kEditorCodeLensForeground,
  kEditorBracketMatchBackground,
  kEditorBracketMatchBorder,
  kEditorBracketMatchForeground,
  kEditorOverviewRulerBracketMatchForeground,
  kEditorWordHighlightBackground,
  kEditorWordHighlightStrongBackground,
  kEditorWordHighlightTextBackground,
  kEditorWordHighlightBorder,
  kEditorWordHighlightStrongBorder,
  kEditorWordHighlightTextBorder,
  kEditorOverviewRulerWordHighlightForeground,
  kEditorOverviewRulerWordHighlightStrongForeground,
  kEditorOverviewRulerWordHighlightTextForeground,
  kEditorOverviewRulerBorder,
  kEditorOverviewRulerBackground,
  kEditorGutter,
  kEditorGutterFoldingControlForeground,
  kEditorUnnecessaryCodeBorder,
  kEditorUnnecessaryCodeOpacity,
  kGhostTextBorder,
  kGhostTextForeground,
  kGhostTextBackground,
  kOverviewRulerRangeHighlight,
  kOverviewRulerError,
  kOverviewRulerWarning,
  kOverviewRulerInfo,
  kEditorBracketHighlightingForeground1,
  kEditorBracketHighlightingForeground2,
  kEditorBracketHighlightingForeground3,
  kEditorBracketHighlightingForeground4,
  kEditorBracketHighlightingForeground5,
  kEditorBracketHighlightingForeground6,
  kEditorBracketHighlightingUnexpectedBracketForeground,
  kEditorBracketPairGuideBackground1,
  kEditorBracketPairGuideBackground2,
  kEditorBracketPairGuideBackground3,
  kEditorBracketPairGuideBackground4,
  kEditorBracketPairGuideBackground5,
  kEditorBracketPairGuideBackground6,
  kEditorBracketPairGuideActiveBackground1,
  kEditorBracketPairGuideActiveBackground2,
  kEditorBracketPairGuideActiveBackground3,
  kEditorBracketPairGuideActiveBackground4,
  kEditorBracketPairGuideActiveBackground5,
  kEditorBracketPairGuideActiveBackground6,
  kEditorUnicodeHighlightBorder,
  kEditorUnicodeHighlightBackground,
];

/// All colors of the editor that themes can set.
///
/// A contribution registers its own colors when the application adds it.
final colorRegistry = ColorRegistry(const [...kPlatformColors, ..._kColors]);

/// The background of the input area while an input method composes text, for a
/// view that has such an area.
EditorColor? imeInputBackground(IColorTheme theme) {
  final lineHighlight = theme.getColor(kEditorLineHighlight);
  return lineHighlight != null && !lineHighlight.isTransparent
      ? lineHighlight
      : theme.getColor(kEditorBackground);
}
