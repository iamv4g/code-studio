import '../color_utils.dart';
import 'base_colors.dart';
import 'misc_colors.dart';

// ----- editor

/// Editor background color.
const kEditorBackground = ColorContribution(
  'editor.background',
  dark: .hex('#1E1E1E'),
  light: .hex('#ffffff'),
  hcDark: .hex('#000000'),
  hcLight: .hex('#ffffff'),
);

/// Editor default foreground color.
const kEditorForeground = ColorContribution(
  'editor.foreground',
  dark: .hex('#BBBBBB'),
  light: .hex('#333333'),
  hcDark: .hex('#ffffff'),
  hcLight: kForeground,
);

/// Background color of sticky scroll in the editor
const kEditorStickyScrollBackground = ColorContribution.all(
  'editorStickyScroll.background',
  kEditorBackground,
);

/// Background color of the gutter part of sticky scroll in the editor
const kEditorStickyScrollGutterBackground = ColorContribution.all(
  'editorStickyScrollGutter.background',
  kEditorBackground,
);

/// Background color of sticky scroll on hover in the editor
const kEditorStickyScrollHoverBackground = ColorContribution(
  'editorStickyScrollHover.background',
  dark: .hex('#2A2D2E'),
  light: .hex('#F0F0F0'),
  hcDark: null,
  hcLight: .transparent(.hex('#0F4A85'), 0.1),
);

/// Border color of sticky scroll in the editor
const kEditorStickyScrollBorder = ColorContribution(
  'editorStickyScroll.border',
  dark: null,
  light: null,
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

/// Shadow color of sticky scroll in the editor
const kEditorStickyScrollShadow = ColorContribution.all(
  'editorStickyScroll.shadow',
  kScrollbarShadow,
);

/// Background color of editor widgets, such as find/replace.
const kEditorWidgetBackground = ColorContribution(
  'editorWidget.background',
  dark: .hex('#252526'),
  light: .hex('#F3F3F3'),
  hcDark: .hex('#0C141F'),
  hcLight: .hex('#ffffff'),
);

/// Foreground color of editor widgets, such as find/replace.
const kEditorWidgetForeground = ColorContribution.all(
  'editorWidget.foreground',
  kForeground,
);

/// Border color of editor widgets. The color is only used if the widget chooses
/// to have a border and if the color is not overridden by a widget.
const kEditorWidgetBorder = ColorContribution(
  'editorWidget.border',
  dark: .transparent(kEditorWidgetForeground, 0.2),
  light: .transparent(kEditorWidgetForeground, 0.2),
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

/// Border color of the resize bar of editor widgets. The color is only used if
/// the widget chooses to have a resize border and if the color is not
/// overridden by a widget.
const kEditorWidgetResizeBorder = ColorContribution.all(
  'editorWidget.resizeBorder',
  null,
);

/// Background color of error text in the editor. The color must not be opaque
/// so as not to hide underlying decorations.
const kEditorErrorBackground = ColorContribution.all(
  'editorError.background',
  null,
);

/// Foreground color of error squigglies in the editor.
const kEditorErrorForeground = ColorContribution(
  'editorError.foreground',
  dark: .hex('#F14C4C'),
  light: .hex('#E51400'),
  hcDark: .hex('#F48771'),
  hcLight: .hex('#B5200D'),
);

/// If set, color of double underlines for errors in the editor.
const kEditorErrorBorder = ColorContribution(
  'editorError.border',
  dark: null,
  light: null,
  hcDark: .transparent(.hex('#E47777'), 0.8),
  hcLight: .hex('#B5200D'),
);

/// Background color of warning text in the editor. The color must not be opaque
/// so as not to hide underlying decorations.
const kEditorWarningBackground = ColorContribution.all(
  'editorWarning.background',
  null,
);

/// Foreground color of warning squigglies in the editor.
const kEditorWarningForeground = ColorContribution(
  'editorWarning.foreground',
  dark: .hex('#CCA700'),
  light: .hex('#BF8803'),
  hcDark: .hex('#FFD370'),
  hcLight: .hex('#895503'),
);

/// If set, color of double underlines for warnings in the editor.
const kEditorWarningBorder = ColorContribution(
  'editorWarning.border',
  dark: null,
  light: null,
  hcDark: .transparent(.hex('#FFCC00'), 0.8),
  hcLight: .transparent(.hex('#FFCC00'), 0.8),
);

/// Background color of info text in the editor. The color must not be opaque so
/// as not to hide underlying decorations.
const kEditorInfoBackground = ColorContribution.all(
  'editorInfo.background',
  null,
);

/// Foreground color of info squigglies in the editor.
const kEditorInfoForeground = ColorContribution(
  'editorInfo.foreground',
  dark: .hex('#59a4f9'),
  light: .hex('#0063d3'),
  hcDark: .hex('#59a4f9'),
  hcLight: .hex('#0063d3'),
);

/// If set, color of double underlines for infos in the editor.
const kEditorInfoBorder = ColorContribution(
  'editorInfo.border',
  dark: null,
  light: null,
  hcDark: .transparent(.hex('#59a4f9'), 0.8),
  hcLight: .hex('#292929'),
);

/// Foreground color of hint squigglies in the editor.
const kEditorHintForeground = ColorContribution(
  'editorHint.foreground',
  dark: .transparent(.hex('#eeeeee'), 0.7),
  light: .hex('#6c6c6c'),
  hcDark: null,
  hcLight: null,
);

/// If set, color of double underlines for hints in the editor.
const kEditorHintBorder = ColorContribution(
  'editorHint.border',
  dark: null,
  light: null,
  hcDark: .transparent(.hex('#eeeeee'), 0.8),
  hcLight: .hex('#292929'),
);

/// Color of active links.
const kEditorActiveLinkForeground = ColorContribution(
  'editorLink.activeForeground',
  dark: .hex('#4E94CE'),
  light: .hex('#0000ff'),
  hcDark: .hex('#00ffff'),
  hcLight: .hex('#292929'),
);

// ----- editor selection

/// Color of the editor selection.
const kEditorSelectionBackground = ColorContribution(
  'editor.selectionBackground',
  dark: .hex('#264F78'),
  light: .hex('#ADD6FF'),
  hcDark: .hex('#f3f518'),
  hcLight: .hex('#0F4A85'),
);

/// Color of the selected text for high contrast.
const kEditorSelectionForeground = ColorContribution(
  'editor.selectionForeground',
  dark: null,
  light: null,
  hcDark: .hex('#000000'),
  hcLight: .hex('#ffffff'),
);

/// Color of the selection in an inactive editor. The color must not be opaque
/// so as not to hide underlying decorations.
const kEditorInactiveSelection = ColorContribution(
  'editor.inactiveSelectionBackground',
  dark: .transparent(kEditorSelectionBackground, 0.5),
  light: .transparent(kEditorSelectionBackground, 0.5),
  hcDark: .transparent(kEditorSelectionBackground, 0.7),
  hcLight: .transparent(kEditorSelectionBackground, 0.5),
);

/// Color for regions with the same content as the selection. The color must not
/// be opaque so as not to hide underlying decorations.
const kEditorSelectionHighlight = ColorContribution(
  'editor.selectionHighlightBackground',
  dark: .lessProminent(
    kEditorSelectionBackground,
    kEditorBackground,
    factor: 0.3,
    transparency: 0.6,
  ),
  light: .lessProminent(
    kEditorSelectionBackground,
    kEditorBackground,
    factor: 0.3,
    transparency: 0.6,
  ),
  hcDark: null,
  hcLight: null,
);

/// Border color for regions with the same content as the selection.
const kEditorSelectionHighlightBorder = ColorContribution(
  'editor.selectionHighlightBorder',
  dark: null,
  light: null,
  hcDark: kActiveContrastBorder,
  hcLight: kActiveContrastBorder,
);

/// The border color for an IME composition.
const kEditorCompositionBorder = ColorContribution(
  'editor.compositionBorder',
  dark: .hex('#ffffff'),
  light: .hex('#000000'),
  hcDark: .hex('#ffffff'),
  hcLight: .hex('#000000'),
);

// ----- editor find

/// Color of the current search match.
const kEditorFindMatch = ColorContribution(
  'editor.findMatchBackground',
  dark: .hex('#515C6A'),
  light: .hex('#A8AC94'),
  hcDark: .opaque(.transparent(kActiveContrastBorder, 0.6), kEditorBackground),
  hcLight: .opaque(
    .transparent(kActiveContrastBorder, 0.69),
    kEditorBackground,
  ),
);

/// Text color of the current search match.
const kEditorFindMatchForeground = ColorContribution(
  'editor.findMatchForeground',
  dark: null,
  light: null,
  hcDark: .hex('#ffffff'),
  hcLight: .hex('#000000'),
);

/// Color of the other search matches. The color must not be opaque so as not to
/// hide underlying decorations.
const kEditorFindMatchHighlight = ColorContribution(
  'editor.findMatchHighlightBackground',
  dark: .hex('#EA5C0055'),
  light: .hex('#EA5C0055'),
  hcDark: .transparent(kActiveContrastBorder, 0.35),
  hcLight: .transparent(kActiveContrastBorder, 0.35),
);

/// Foreground color of the other search matches.
const kEditorFindMatchHighlightForeground = ColorContribution(
  'editor.findMatchHighlightForeground',
  dark: null,
  light: null,
  hcDark: .hex('#ffffff'),
  hcLight: .hex('#000000'),
);

/// Color of the range limiting the search. The color must not be opaque so as
/// not to hide underlying decorations.
const kEditorFindRangeHighlight = ColorContribution(
  'editor.findRangeHighlightBackground',
  dark: .hex('#3a3d4166'),
  light: .hex('#b4b4b44d'),
  hcDark: null,
  hcLight: null,
);

/// Border color of the current search match.
const kEditorFindMatchBorder = ColorContribution(
  'editor.findMatchBorder',
  dark: null,
  light: null,
  hcDark: kActiveContrastBorder,
  hcLight: kActiveContrastBorder,
);

/// Border color of the other search matches.
const kEditorFindMatchHighlightBorder = ColorContribution(
  'editor.findMatchHighlightBorder',
  dark: null,
  light: null,
  hcDark: kActiveContrastBorder,
  hcLight: kActiveContrastBorder,
);

/// Border color of the range limiting the search. The color must not be opaque
/// so as not to hide underlying decorations.
const kEditorFindRangeHighlightBorder = ColorContribution(
  'editor.findRangeHighlightBorder',
  dark: null,
  light: null,
  hcDark: .transparent(kActiveContrastBorder, 0.4),
  hcLight: .transparent(kActiveContrastBorder, 0.4),
);

// ----- editor hover

/// Highlight below the word for which a hover is shown. The color must not be
/// opaque so as not to hide underlying decorations.
const kEditorHoverHighlight = ColorContribution(
  'editor.hoverHighlightBackground',
  dark: .hex('#264f7840'),
  light: .hex('#ADD6FF26'),
  hcDark: .hex('#ADD6FF26'),
  hcLight: null,
);

/// Background color of the editor hover.
const kEditorHoverBackground = ColorContribution.all(
  'editorHoverWidget.background',
  kEditorWidgetBackground,
);

/// Foreground color of the editor hover.
const kEditorHoverForeground = ColorContribution.all(
  'editorHoverWidget.foreground',
  kEditorWidgetForeground,
);

/// Foreground color of links in hovers. When not set, the text link colors are
/// used.
const kEditorHoverLinkForeground = ColorContribution.all(
  'editorHoverWidget.linkForeground',
  null,
);

/// Border color of the editor hover.
const kEditorHoverBorder = ColorContribution.all(
  'editorHoverWidget.border',
  kEditorWidgetBorder,
);

/// Background color of the editor hover status bar.
const kEditorHoverStatusBarBackground = ColorContribution(
  'editorHoverWidget.statusBarBackground',
  dark: .lighten(kEditorHoverBackground, 0.2),
  light: .darken(kEditorHoverBackground, 0.05),
  hcDark: kEditorWidgetBackground,
  hcLight: kEditorWidgetBackground,
);

// ----- editor inlay hint

/// Foreground color of inline hints
const kEditorInlayHintForeground = ColorContribution(
  'editorInlayHint.foreground',
  dark: .hex('#969696'),
  light: .hex('#969696'),
  hcDark: .hex('#ffffff'),
  hcLight: .hex('#000000'),
);

/// Background color of inline hints
const kEditorInlayHintBackground = ColorContribution(
  'editorInlayHint.background',
  dark: .transparent(kBadgeBackground, 0.10),
  light: .transparent(kBadgeBackground, 0.10),
  hcDark: .transparent(.hex('#ffffff'), 0.10),
  hcLight: .transparent(kBadgeBackground, 0.10),
);

/// Foreground color of inline hints for types
const kEditorInlayHintTypeForeground = ColorContribution.all(
  'editorInlayHint.typeForeground',
  kEditorInlayHintForeground,
);

/// Background color of inline hints for types
const kEditorInlayHintTypeBackground = ColorContribution.all(
  'editorInlayHint.typeBackground',
  kEditorInlayHintBackground,
);

/// Foreground color of inline hints for parameters
const kEditorInlayHintParameterForeground = ColorContribution.all(
  'editorInlayHint.parameterForeground',
  kEditorInlayHintForeground,
);

/// Background color of inline hints for parameters
const kEditorInlayHintParameterBackground = ColorContribution.all(
  'editorInlayHint.parameterBackground',
  kEditorInlayHintBackground,
);

// ----- editor lightbulb

/// The color used for the lightbulb actions icon.
const kEditorLightBulbForeground = ColorContribution(
  'editorLightBulb.foreground',
  dark: .hex('#FFCC00'),
  light: .hex('#DDB100'),
  hcDark: .hex('#FFCC00'),
  hcLight: .hex('#007ACC'),
);

/// The color used for the lightbulb auto fix actions icon.
const kEditorLightBulbAutoFixForeground = ColorContribution(
  'editorLightBulbAutoFix.foreground',
  dark: .hex('#75BEFF'),
  light: .hex('#007ACC'),
  hcDark: .hex('#75BEFF'),
  hcLight: .hex('#007ACC'),
);

/// The color used for the lightbulb AI icon.
const kEditorLightBulbAiForeground = ColorContribution.all(
  'editorLightBulbAi.foreground',
  kEditorLightBulbForeground,
);

// ----- editor snippet

/// Highlight background color of a snippet tabstop.
const kSnippetTabstopHighlightBackground = ColorContribution(
  'editor.snippetTabstopHighlightBackground',
  dark: .transparent(.hex('#7c7c7c'), 0.3),
  light: .transparent(.hex('#0a3264'), 0.2),
  hcDark: .transparent(.hex('#7c7c7c'), 0.3),
  hcLight: .transparent(.hex('#0a3264'), 0.2),
);

/// Highlight border color of a snippet tabstop.
const kSnippetTabstopHighlightBorder = ColorContribution.all(
  'editor.snippetTabstopHighlightBorder',
  null,
);

/// Highlight background color of the final tabstop of a snippet.
const kSnippetFinalTabstopHighlightBackground = ColorContribution.all(
  'editor.snippetFinalTabstopHighlightBackground',
  null,
);

/// Highlight border color of the final tabstop of a snippet.
const kSnippetFinalTabstopHighlightBorder = ColorContribution(
  'editor.snippetFinalTabstopHighlightBorder',
  dark: .hex('#525252'),
  light: .transparent(.hex('#0a3264'), 0.5),
  hcDark: .hex('#525252'),
  hcLight: .hex('#292929'),
);

// ----- diff editor

const kDefaultInsertColor = ColorValue.transparent(.hex('#9bb955'), 0.2);
const kDefaultRemoveColor = ColorValue.transparent(.hex('#ff0000'), 0.2);

/// Background color for text that got inserted. The color must not be opaque so
/// as not to hide underlying decorations.
const kDiffInserted = ColorContribution(
  'diffEditor.insertedTextBackground',
  dark: .hex('#9ccc2c33'),
  light: .hex('#9ccc2c40'),
  hcDark: null,
  hcLight: null,
);

/// Background color for text that got removed. The color must not be opaque so
/// as not to hide underlying decorations.
const kDiffRemoved = ColorContribution(
  'diffEditor.removedTextBackground',
  dark: .hex('#ff000033'),
  light: .hex('#ff000033'),
  hcDark: null,
  hcLight: null,
);

/// Background color for lines that got inserted. The color must not be opaque
/// so as not to hide underlying decorations.
const kDiffInsertedLine = ColorContribution(
  'diffEditor.insertedLineBackground',
  dark: kDefaultInsertColor,
  light: kDefaultInsertColor,
  hcDark: null,
  hcLight: null,
);

/// Background color for lines that got removed. The color must not be opaque so
/// as not to hide underlying decorations.
const kDiffRemovedLine = ColorContribution(
  'diffEditor.removedLineBackground',
  dark: kDefaultRemoveColor,
  light: kDefaultRemoveColor,
  hcDark: null,
  hcLight: null,
);

/// Background color for the margin where lines got inserted.
const kDiffInsertedLineGutter = ColorContribution.all(
  'diffEditorGutter.insertedLineBackground',
  null,
);

/// Background color for the margin where lines got removed.
const kDiffRemovedLineGutter = ColorContribution.all(
  'diffEditorGutter.removedLineBackground',
  null,
);

/// Diff overview ruler foreground for inserted content.
const kDiffOverviewRulerInserted = ColorContribution.all(
  'diffEditorOverview.insertedForeground',
  null,
);

/// Diff overview ruler foreground for removed content.
const kDiffOverviewRulerRemoved = ColorContribution.all(
  'diffEditorOverview.removedForeground',
  null,
);

/// Outline color for the text that got inserted.
const kDiffInsertedOutline = ColorContribution(
  'diffEditor.insertedTextBorder',
  dark: null,
  light: null,
  hcDark: .hex('#33ff2eff'),
  hcLight: .hex('#374E06'),
);

/// Outline color for text that got removed.
const kDiffRemovedOutline = ColorContribution(
  'diffEditor.removedTextBorder',
  dark: null,
  light: null,
  hcDark: .hex('#FF008F'),
  hcLight: .hex('#AD0707'),
);

/// Border color between the two text editors.
const kDiffBorder = ColorContribution(
  'diffEditor.border',
  dark: null,
  light: null,
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

/// Color of the diff editor's diagonal fill. The diagonal fill is used in
/// side-by-side diff views.
const kDiffDiagonalFill = ColorContribution(
  'diffEditor.diagonalFill',
  dark: .hex('#cccccc33'),
  light: .hex('#22222233'),
  hcDark: null,
  hcLight: null,
);

/// The background color of unchanged blocks in the diff editor.
const kDiffUnchangedRegionBackground = ColorContribution.all(
  'diffEditor.unchangedRegionBackground',
  ColorIdentifier('sideBar.background'),
);

/// The foreground color of unchanged blocks in the diff editor.
const kDiffUnchangedRegionForeground = ColorContribution.all(
  'diffEditor.unchangedRegionForeground',
  kForeground,
);

/// The background color of unchanged code in the diff editor.
const kDiffUnchangedTextBackground = ColorContribution(
  'diffEditor.unchangedCodeBackground',
  dark: .hex('#74747429'),
  light: .hex('#b8b8b829'),
  hcDark: null,
  hcLight: null,
);

// ----- widget

/// Shadow color of widgets such as find/replace inside the editor.
const kWidgetShadow = ColorContribution(
  'widget.shadow',
  dark: .transparent(.hex('#000000'), 0.36),
  light: .transparent(.hex('#000000'), 0.16),
  hcDark: null,
  hcLight: null,
);

/// Border color of widgets such as find/replace inside the editor.
const kWidgetBorder = ColorContribution(
  'widget.border',
  dark: null,
  light: null,
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

// ----- toolbar

/// Toolbar background when hovering over actions using the mouse
const kToolbarHoverBackground = ColorContribution(
  'toolbar.hoverBackground',
  dark: .hex('#5a5d5e50'),
  light: .hex('#b8b8b850'),
  hcDark: null,
  hcLight: null,
);

/// Toolbar background when holding the mouse over actions
const kToolbarActiveBackground = ColorContribution(
  'toolbar.activeBackground',
  dark: .lighten(kToolbarHoverBackground, 0.1),
  light: .darken(kToolbarHoverBackground, 0.1),
  hcDark: null,
  hcLight: null,
);

// ----- merge

/// Overview ruler marker color for find matches. The color must not be opaque
/// so as not to hide underlying decorations.
const kOverviewRulerFindMatchForeground = ColorContribution(
  'editorOverviewRuler.findMatchForeground',
  dark: .hex('#d186167e'),
  light: .hex('#d186167e'),
  hcDark: .hex('#AB5A00'),
  hcLight: .hex('#AB5A00'),
);

/// Overview ruler marker color for selection highlights. The color must not be
/// opaque so as not to hide underlying decorations.
const kOverviewRulerSelectionHighlightForeground = ColorContribution.all(
  'editorOverviewRuler.selectionHighlightForeground',
  .hex('#A0A0A0CC'),
);

// ----- problems

/// The color used for the problems error icon.
const kProblemsErrorIconForeground = ColorContribution.all(
  'problemsErrorIcon.foreground',
  kEditorErrorForeground,
);

/// The color used for the problems warning icon.
const kProblemsWarningIconForeground = ColorContribution.all(
  'problemsWarningIcon.foreground',
  kEditorWarningForeground,
);

/// The color used for the problems info icon.
const kProblemsInfoIconForeground = ColorContribution.all(
  'problemsInfoIcon.foreground',
  kEditorInfoForeground,
);

/// The colors of this file, for the registry.
const List<ColorContribution> kEditorColors = [
  kEditorBackground,
  kEditorForeground,
  kEditorStickyScrollBackground,
  kEditorStickyScrollGutterBackground,
  kEditorStickyScrollHoverBackground,
  kEditorStickyScrollBorder,
  kEditorStickyScrollShadow,
  kEditorWidgetBackground,
  kEditorWidgetForeground,
  kEditorWidgetBorder,
  kEditorWidgetResizeBorder,
  kEditorErrorBackground,
  kEditorErrorForeground,
  kEditorErrorBorder,
  kEditorWarningBackground,
  kEditorWarningForeground,
  kEditorWarningBorder,
  kEditorInfoBackground,
  kEditorInfoForeground,
  kEditorInfoBorder,
  kEditorHintForeground,
  kEditorHintBorder,
  kEditorActiveLinkForeground,
  kEditorSelectionBackground,
  kEditorSelectionForeground,
  kEditorInactiveSelection,
  kEditorSelectionHighlight,
  kEditorSelectionHighlightBorder,
  kEditorCompositionBorder,
  kEditorFindMatch,
  kEditorFindMatchForeground,
  kEditorFindMatchHighlight,
  kEditorFindMatchHighlightForeground,
  kEditorFindRangeHighlight,
  kEditorFindMatchBorder,
  kEditorFindMatchHighlightBorder,
  kEditorFindRangeHighlightBorder,
  kEditorHoverHighlight,
  kEditorHoverBackground,
  kEditorHoverForeground,
  kEditorHoverLinkForeground,
  kEditorHoverBorder,
  kEditorHoverStatusBarBackground,
  kEditorInlayHintForeground,
  kEditorInlayHintBackground,
  kEditorInlayHintTypeForeground,
  kEditorInlayHintTypeBackground,
  kEditorInlayHintParameterForeground,
  kEditorInlayHintParameterBackground,
  kEditorLightBulbForeground,
  kEditorLightBulbAutoFixForeground,
  kEditorLightBulbAiForeground,
  kSnippetTabstopHighlightBackground,
  kSnippetTabstopHighlightBorder,
  kSnippetFinalTabstopHighlightBackground,
  kSnippetFinalTabstopHighlightBorder,
  kDiffInserted,
  kDiffRemoved,
  kDiffInsertedLine,
  kDiffRemovedLine,
  kDiffInsertedLineGutter,
  kDiffRemovedLineGutter,
  kDiffOverviewRulerInserted,
  kDiffOverviewRulerRemoved,
  kDiffInsertedOutline,
  kDiffRemovedOutline,
  kDiffBorder,
  kDiffDiagonalFill,
  kDiffUnchangedRegionBackground,
  kDiffUnchangedRegionForeground,
  kDiffUnchangedTextBackground,
  kWidgetShadow,
  kWidgetBorder,
  kToolbarHoverBackground,
  kToolbarActiveBackground,
  kOverviewRulerFindMatchForeground,
  kOverviewRulerSelectionHighlightForeground,
  kProblemsErrorIconForeground,
  kProblemsWarningIconForeground,
  kProblemsInfoIconForeground,
];
