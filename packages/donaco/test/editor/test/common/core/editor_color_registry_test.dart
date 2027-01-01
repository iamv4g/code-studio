// No upstream test covers editorColorRegistry.ts.
import 'package:donaco/src/base/common/color.dart';
import 'package:donaco/src/editor/common/core/editor_color_registry.dart';
import 'package:donaco/src/platform/theme/common/color_registry.dart';
import 'package:donaco/src/platform/theme/common/theme.dart';
import 'package:test/test.dart';

import '../../../../platform/theme/test/common/test_theme_service.dart';

/// The colors that upstream gives in a dark, a light, a dark high contrast and a
/// light high contrast theme, as #RRGGBBAA. Written by upstream, not by the port.
const _kExpected = {
  'editor.lineHighlightBackground': [null, null, null, null],
  'editor.inactiveLineHighlightBackground': [null, null, null, null],
  'editor.lineHighlightBorder': [
    '#282828ff',
    '#eeeeeeff',
    '#f38518ff',
    '#0f4a85ff',
  ],
  'editor.rangeHighlightBackground': ['#ffffff0b', '#fdff0033', null, null],
  'editor.rangeHighlightBorder': [null, null, '#f38518ff', '#006bbdff'],
  'editor.symbolHighlightBackground': ['#ea5c0055', '#ea5c0055', null, null],
  'editor.symbolHighlightBorder': [null, null, '#f38518ff', '#006bbdff'],
  'editorCursor.foreground': [
    '#aeafadff',
    '#000000ff',
    '#ffffffff',
    '#0f4a85ff',
  ],
  'editorCursor.background': [null, null, null, null],
  'editorMultiCursor.primary.foreground': [
    '#aeafadff',
    '#000000ff',
    '#ffffffff',
    '#0f4a85ff',
  ],
  'editorMultiCursor.primary.background': [null, null, null, null],
  'editorMultiCursor.secondary.foreground': [
    '#aeafadff',
    '#000000ff',
    '#ffffffff',
    '#0f4a85ff',
  ],
  'editorMultiCursor.secondary.background': [null, null, null, null],
  'editorWhitespace.foreground': [
    '#e3e4e229',
    '#33333333',
    '#e3e4e229',
    '#ccccccff',
  ],
  'editorWordWrapIndicator.foreground': [
    '#e3e4e229',
    '#33333333',
    '#e3e4e229',
    '#ccccccff',
  ],
  'editorLineNumber.foreground': [
    '#858585ff',
    '#237893ff',
    '#ffffffff',
    '#292929ff',
  ],
  'editorIndentGuide.background': [
    '#e3e4e229',
    '#33333333',
    '#e3e4e229',
    '#ccccccff',
  ],
  'editorIndentGuide.activeBackground': [
    '#e3e4e229',
    '#33333333',
    '#e3e4e229',
    '#ccccccff',
  ],
  'editorIndentGuide.background1': [
    '#e3e4e229',
    '#33333333',
    '#e3e4e229',
    '#ccccccff',
  ],
  'editorIndentGuide.background2': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorIndentGuide.background3': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorIndentGuide.background4': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorIndentGuide.background5': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorIndentGuide.background6': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorIndentGuide.activeBackground1': [
    '#e3e4e229',
    '#33333333',
    '#e3e4e229',
    '#ccccccff',
  ],
  'editorIndentGuide.activeBackground2': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorIndentGuide.activeBackground3': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorIndentGuide.activeBackground4': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorIndentGuide.activeBackground5': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorIndentGuide.activeBackground6': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorActiveLineNumber.foreground': [
    '#c6c6c6ff',
    '#0b216fff',
    '#f38518ff',
    '#006bbdff',
  ],
  'editorLineNumber.activeForeground': [
    '#c6c6c6ff',
    '#0b216fff',
    '#f38518ff',
    '#006bbdff',
  ],
  'editorLineNumber.dimmedForeground': [null, null, null, null],
  'editorRuler.foreground': [
    '#5a5a5aff',
    '#d3d3d3ff',
    '#ffffffff',
    '#292929ff',
  ],
  'editorCodeLens.foreground': [
    '#999999ff',
    '#919191ff',
    '#999999ff',
    '#292929ff',
  ],
  'editorBracketMatch.background': [
    '#0064001a',
    '#0064001a',
    '#0064001a',
    '#00000000',
  ],
  'editorBracketMatch.border': [
    '#888888ff',
    '#b9b9b9ff',
    '#6fc3dfff',
    '#0f4a85ff',
  ],
  'editorBracketMatch.foreground': [null, null, null, null],
  'editorOverviewRuler.bracketMatchForeground': [
    '#a0a0a0ff',
    '#a0a0a0ff',
    '#a0a0a0ff',
    '#a0a0a0ff',
  ],
  'editor.wordHighlightBackground': ['#575757b8', '#57575740', null, null],
  'editor.wordHighlightStrongBackground': [
    '#004972b8',
    '#0e639c40',
    null,
    null,
  ],
  'editor.wordHighlightTextBackground': ['#575757b8', '#57575740', null, null],
  'editor.wordHighlightBorder': [null, null, '#f38518ff', '#006bbdff'],
  'editor.wordHighlightStrongBorder': [null, null, '#f38518ff', '#006bbdff'],
  'editor.wordHighlightTextBorder': [null, null, '#f38518ff', '#006bbdff'],
  'editorOverviewRuler.wordHighlightForeground': [
    '#a0a0a0cc',
    '#a0a0a0cc',
    '#a0a0a0cc',
    '#a0a0a0cc',
  ],
  'editorOverviewRuler.wordHighlightStrongForeground': [
    '#c0a0c0cc',
    '#c0a0c0cc',
    '#c0a0c0cc',
    '#c0a0c0cc',
  ],
  'editorOverviewRuler.wordHighlightTextForeground': [
    '#a0a0a0cc',
    '#a0a0a0cc',
    '#a0a0a0cc',
    '#a0a0a0cc',
  ],
  'editorOverviewRuler.border': [
    '#7f7f7f4d',
    '#7f7f7f4d',
    '#7f7f7f4d',
    '#666666ff',
  ],
  'editorOverviewRuler.background': [null, null, null, null],
  'editorGutter.background': [
    '#1e1e1eff',
    '#ffffffff',
    '#000000ff',
    '#ffffffff',
  ],
  'editorGutter.foldingControlForeground': [
    '#c5c5c5ff',
    '#424242ff',
    '#ffffffff',
    '#292929ff',
  ],
  'editorUnnecessaryCode.border': [null, null, '#ffffffcc', '#0f4a85ff'],
  'editorUnnecessaryCode.opacity': ['#000000aa', '#00000077', null, null],
  'editorGhostText.border': [null, null, '#ffffffcc', '#292929cc'],
  'editorGhostText.foreground': ['#ffffff56', '#00000077', null, null],
  'editorGhostText.background': [null, null, null, null],
  'editorOverviewRuler.rangeHighlightForeground': [
    '#007acc99',
    '#007acc99',
    '#007acc99',
    '#007acc99',
  ],
  'editorOverviewRuler.errorForeground': [
    '#ff1212b3',
    '#ff1212b3',
    '#ff3232ff',
    '#b5200dff',
  ],
  'editorOverviewRuler.warningForeground': [
    '#cca700ff',
    '#bf8803ff',
    '#ffcc00cc',
    '#ffcc00cc',
  ],
  'editorOverviewRuler.infoForeground': [
    '#59a4f9ff',
    '#0063d3ff',
    '#59a4f9cc',
    '#292929ff',
  ],
  'editorBracketHighlight.foreground1': [
    '#ffd700ff',
    '#0431faff',
    '#ffd700ff',
    '#0431faff',
  ],
  'editorBracketHighlight.foreground2': [
    '#da70d6ff',
    '#319331ff',
    '#da70d6ff',
    '#319331ff',
  ],
  'editorBracketHighlight.foreground3': [
    '#179fffff',
    '#7b3814ff',
    '#87cefaff',
    '#7b3814ff',
  ],
  'editorBracketHighlight.foreground4': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketHighlight.foreground5': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketHighlight.foreground6': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketHighlight.unexpectedBracket.foreground': [
    '#ff1212cc',
    '#ff1212cc',
    '#ff3232ff',
    '#b5200dff',
  ],
  'editorBracketPairGuide.background1': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.background2': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.background3': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.background4': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.background5': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.background6': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.activeBackground1': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.activeBackground2': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.activeBackground3': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.activeBackground4': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.activeBackground5': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorBracketPairGuide.activeBackground6': [
    '#00000000',
    '#00000000',
    '#00000000',
    '#00000000',
  ],
  'editorUnicodeHighlight.border': [
    '#cca700ff',
    '#bf8803ff',
    '#ffd370ff',
    '#895503ff',
  ],
  'editorUnicodeHighlight.background': [null, null, null, null],
};

/// For each kind of theme and each color to which others refer: the ones that
/// change when a theme sets it. Written by upstream, not by the port.
const Map<EditorColorScheme, Map<String, List<String>>> _kDependents = {
  .dark: {
    'editor.wordHighlightBackground': ['editor.wordHighlightTextBackground'],
    'editor.wordHighlightBorder': ['editor.wordHighlightTextBorder'],
    'editorOverviewRuler.selectionHighlightForeground': [
      'editorOverviewRuler.wordHighlightTextForeground',
    ],
    'foreground': [
      'descriptionForeground',
      'editorWidget.foreground',
      'editorWidget.border',
      'editorHoverWidget.foreground',
      'editorHoverWidget.border',
      'diffEditor.unchangedRegionForeground',
      'input.foreground',
      'input.placeholderForeground',
      'menu.separatorBackground',
    ],
    'icon.foreground': ['editorGutter.foldingControlForeground'],
    'focusBorder': ['inputOption.activeBackground'],
    'editor.background': [
      'editorStickyScroll.background',
      'editorStickyScrollGutter.background',
      'editor.selectionHighlightBackground',
      'minimap.selectionOccurrenceHighlight',
      'editorGutter.background',
    ],
    'editorWidget.background': [
      'editorHoverWidget.background',
      'editorHoverWidget.statusBarBackground',
      'editorActionList.background',
    ],
    'editorWidget.foreground': [
      'editorWidget.border',
      'editorHoverWidget.foreground',
      'editorHoverWidget.border',
    ],
    'editorWidget.border': ['editorHoverWidget.border'],
    'editorError.foreground': ['problemsErrorIcon.foreground'],
    'editorWarning.background': ['editorUnicodeHighlight.background'],
    'editorWarning.foreground': [
      'problemsWarningIcon.foreground',
      'minimap.warningHighlight',
      'editorOverviewRuler.warningForeground',
      'editorUnicodeHighlight.border',
    ],
    'editorInfo.foreground': [
      'problemsInfoIcon.foreground',
      'minimap.infoHighlight',
      'editorOverviewRuler.infoForeground',
    ],
    'editor.selectionBackground': [
      'editor.inactiveSelectionBackground',
      'editor.selectionHighlightBackground',
      'minimap.selectionOccurrenceHighlight',
      'minimap.selectionHighlight',
    ],
    'editor.selectionHighlightBackground': [
      'minimap.selectionOccurrenceHighlight',
    ],
    'editor.findMatchHighlightBackground': ['editor.symbolHighlightBackground'],
    'editorHoverWidget.background': ['editorHoverWidget.statusBarBackground'],
    'editorInlayHint.foreground': [
      'editorInlayHint.typeForeground',
      'editorInlayHint.parameterForeground',
    ],
    'editorInlayHint.background': [
      'editorInlayHint.typeBackground',
      'editorInlayHint.parameterBackground',
    ],
    'editorLightBulb.foreground': ['editorLightBulbAi.foreground'],
    'toolbar.hoverBackground': ['toolbar.activeBackground'],
    'editorOverviewRuler.findMatchForeground': ['minimap.findMatchHighlight'],
    'button.background': ['button.hoverBackground'],
    'list.activeSelectionBackground': ['quickInputList.focusBackground'],
    'list.activeSelectionForeground': ['quickInputList.focusForeground'],
    'list.activeSelectionIconForeground': [
      'quickInputList.focusIconForeground',
    ],
    'list.highlightForeground': [
      'list.focusHighlightForeground',
      'quickInputList.focusHighlightForeground',
    ],
    'list.focusHighlightForeground': [
      'quickInputList.focusHighlightForeground',
    ],
    'badge.background': [
      'editorInlayHint.background',
      'editorInlayHint.typeBackground',
      'editorInlayHint.parameterBackground',
    ],
    'scrollbar.shadow': ['editorStickyScroll.shadow'],
    'scrollbarSlider.background': ['minimapSlider.background'],
    'scrollbarSlider.hoverBackground': ['minimapSlider.hoverBackground'],
    'scrollbarSlider.activeBackground': ['minimapSlider.activeBackground'],
    'quickInput.list.focusBackground': ['quickInputList.focusBackground'],
    'editor.lineHighlightBackground': [
      'editor.inactiveLineHighlightBackground',
    ],
    'editorCursor.foreground': [
      'editorMultiCursor.primary.foreground',
      'editorMultiCursor.secondary.foreground',
    ],
    'editorCursor.background': [
      'editorMultiCursor.primary.background',
      'editorMultiCursor.secondary.background',
    ],
    'editorWhitespace.foreground': [
      'editorWordWrapIndicator.foreground',
      'editorIndentGuide.background',
      'editorIndentGuide.activeBackground',
      'editorIndentGuide.background1',
      'editorIndentGuide.activeBackground1',
    ],
    'editorIndentGuide.background': ['editorIndentGuide.background1'],
    'editorIndentGuide.activeBackground': [
      'editorIndentGuide.activeBackground1',
    ],
    'editorActiveLineNumber.foreground': ['editorLineNumber.activeForeground'],
    'sideBar.background': ['diffEditor.unchangedRegionBackground'],
  },
  .light: {
    'editor.wordHighlightBackground': ['editor.wordHighlightTextBackground'],
    'editor.wordHighlightBorder': ['editor.wordHighlightTextBorder'],
    'editorOverviewRuler.selectionHighlightForeground': [
      'editorOverviewRuler.wordHighlightTextForeground',
    ],
    'foreground': [
      'editorWidget.foreground',
      'editorWidget.border',
      'editorHoverWidget.foreground',
      'editorHoverWidget.border',
      'diffEditor.unchangedRegionForeground',
      'input.foreground',
      'input.placeholderForeground',
      'menu.separatorBackground',
    ],
    'icon.foreground': ['editorGutter.foldingControlForeground'],
    'focusBorder': ['inputOption.activeBackground'],
    'editor.background': [
      'editorStickyScroll.background',
      'editorStickyScrollGutter.background',
      'editor.selectionHighlightBackground',
      'minimap.selectionOccurrenceHighlight',
      'editorGutter.background',
    ],
    'editorWidget.background': [
      'editorHoverWidget.background',
      'editorHoverWidget.statusBarBackground',
      'editorActionList.background',
    ],
    'editorWidget.foreground': [
      'editorWidget.border',
      'editorHoverWidget.foreground',
      'editorHoverWidget.border',
    ],
    'editorWidget.border': ['editorHoverWidget.border'],
    'editorError.foreground': ['problemsErrorIcon.foreground'],
    'editorWarning.background': ['editorUnicodeHighlight.background'],
    'editorWarning.foreground': [
      'problemsWarningIcon.foreground',
      'minimap.warningHighlight',
      'editorOverviewRuler.warningForeground',
      'editorUnicodeHighlight.border',
    ],
    'editorInfo.foreground': [
      'problemsInfoIcon.foreground',
      'minimap.infoHighlight',
      'editorOverviewRuler.infoForeground',
    ],
    'editor.selectionBackground': [
      'editor.inactiveSelectionBackground',
      'editor.selectionHighlightBackground',
      'minimap.selectionOccurrenceHighlight',
      'minimap.selectionHighlight',
    ],
    'editor.selectionHighlightBackground': [
      'minimap.selectionOccurrenceHighlight',
    ],
    'editor.findMatchHighlightBackground': ['editor.symbolHighlightBackground'],
    'editorHoverWidget.background': ['editorHoverWidget.statusBarBackground'],
    'editorInlayHint.foreground': [
      'editorInlayHint.typeForeground',
      'editorInlayHint.parameterForeground',
    ],
    'editorInlayHint.background': [
      'editorInlayHint.typeBackground',
      'editorInlayHint.parameterBackground',
    ],
    'editorLightBulb.foreground': ['editorLightBulbAi.foreground'],
    'toolbar.hoverBackground': ['toolbar.activeBackground'],
    'editorOverviewRuler.findMatchForeground': ['minimap.findMatchHighlight'],
    'button.background': ['button.hoverBackground'],
    'list.activeSelectionBackground': [
      'list.focusHighlightForeground',
      'quickInputList.focusBackground',
      'quickInputList.focusHighlightForeground',
    ],
    'list.activeSelectionForeground': ['quickInputList.focusForeground'],
    'list.activeSelectionIconForeground': [
      'quickInputList.focusIconForeground',
    ],
    'list.focusHighlightForeground': [
      'quickInputList.focusHighlightForeground',
    ],
    'badge.background': [
      'editorInlayHint.background',
      'editorInlayHint.typeBackground',
      'editorInlayHint.parameterBackground',
    ],
    'scrollbar.shadow': ['editorStickyScroll.shadow'],
    'scrollbarSlider.background': ['minimapSlider.background'],
    'scrollbarSlider.hoverBackground': ['minimapSlider.hoverBackground'],
    'scrollbarSlider.activeBackground': ['minimapSlider.activeBackground'],
    'quickInput.list.focusBackground': ['quickInputList.focusBackground'],
    'editor.lineHighlightBackground': [
      'editor.inactiveLineHighlightBackground',
    ],
    'editorCursor.foreground': [
      'editorMultiCursor.primary.foreground',
      'editorMultiCursor.secondary.foreground',
    ],
    'editorCursor.background': [
      'editorMultiCursor.primary.background',
      'editorMultiCursor.secondary.background',
    ],
    'editorWhitespace.foreground': [
      'editorWordWrapIndicator.foreground',
      'editorIndentGuide.background',
      'editorIndentGuide.activeBackground',
      'editorIndentGuide.background1',
      'editorIndentGuide.activeBackground1',
    ],
    'editorIndentGuide.background': ['editorIndentGuide.background1'],
    'editorIndentGuide.activeBackground': [
      'editorIndentGuide.activeBackground1',
    ],
    'editorActiveLineNumber.foreground': ['editorLineNumber.activeForeground'],
    'sideBar.background': ['diffEditor.unchangedRegionBackground'],
  },
  .highContrastDark: {
    'editor.wordHighlightBackground': ['editor.wordHighlightTextBackground'],
    'editor.wordHighlightBorder': ['editor.wordHighlightTextBorder'],
    'editorOverviewRuler.selectionHighlightForeground': [
      'editorOverviewRuler.wordHighlightTextForeground',
    ],
    'foreground': [
      'descriptionForeground',
      'editorWidget.foreground',
      'editorHoverWidget.foreground',
      'diffEditor.unchangedRegionForeground',
      'input.foreground',
      'input.placeholderForeground',
      'inputOption.activeForeground',
    ],
    'icon.foreground': ['editorGutter.foldingControlForeground'],
    'focusBorder': [
      'contrastActiveBorder',
      'editor.selectionHighlightBorder',
      'editor.findMatchBackground',
      'editor.findMatchHighlightBackground',
      'editor.findMatchBorder',
      'editor.findMatchHighlightBorder',
      'editor.findRangeHighlightBorder',
      'editor.wordHighlightBorder',
      'editor.wordHighlightStrongBorder',
      'editor.wordHighlightTextBorder',
      'list.highlightForeground',
      'list.focusHighlightForeground',
      'minimap.findMatchHighlight',
      'quickInputList.focusHighlightForeground',
      'editor.rangeHighlightBorder',
      'editor.symbolHighlightBorder',
      'editorActiveLineNumber.foreground',
      'editorLineNumber.activeForeground',
    ],
    'contrastBorder': [
      'inputValidation.errorBorder',
      'editorStickyScroll.border',
      'editorWidget.border',
      'editorHoverWidget.border',
      'diffEditor.border',
      'widget.border',
      'input.border',
      'inputOption.activeBorder',
      'inputValidation.infoBorder',
      'menu.separatorBackground',
      'minimapSlider.background',
      'minimapSlider.hoverBackground',
      'minimapSlider.activeBackground',
      'scrollbarSlider.background',
      'scrollbarSlider.hoverBackground',
      'scrollbarSlider.activeBackground',
      'editorBracketMatch.border',
    ],
    'contrastActiveBorder': [
      'editor.selectionHighlightBorder',
      'editor.findMatchBackground',
      'editor.findMatchHighlightBackground',
      'editor.findMatchBorder',
      'editor.findMatchHighlightBorder',
      'editor.findRangeHighlightBorder',
      'editor.wordHighlightBorder',
      'editor.wordHighlightStrongBorder',
      'editor.wordHighlightTextBorder',
      'minimap.findMatchHighlight',
      'editor.rangeHighlightBorder',
      'editor.symbolHighlightBorder',
      'editorActiveLineNumber.foreground',
      'editorLineNumber.activeForeground',
    ],
    'editor.background': [
      'editorStickyScroll.background',
      'editorStickyScrollGutter.background',
      'editor.findMatchBackground',
      'editorGutter.background',
    ],
    'editorWidget.background': [
      'editorHoverWidget.background',
      'editorHoverWidget.statusBarBackground',
      'editorActionList.background',
    ],
    'editorWidget.foreground': ['editorHoverWidget.foreground'],
    'editorWidget.border': ['editorHoverWidget.border'],
    'editorError.foreground': ['problemsErrorIcon.foreground'],
    'editorWarning.background': ['editorUnicodeHighlight.background'],
    'editorWarning.foreground': [
      'problemsWarningIcon.foreground',
      'editorUnicodeHighlight.border',
    ],
    'editorWarning.border': [
      'minimap.warningHighlight',
      'editorOverviewRuler.warningForeground',
    ],
    'editorInfo.foreground': ['problemsInfoIcon.foreground'],
    'editorInfo.border': [
      'minimap.infoHighlight',
      'editorOverviewRuler.infoForeground',
    ],
    'editor.selectionBackground': [
      'editor.inactiveSelectionBackground',
      'minimap.selectionHighlight',
    ],
    'editor.selectionHighlightBackground': [
      'minimap.selectionOccurrenceHighlight',
    ],
    'editor.findMatchHighlightBorder': ['minimap.findMatchHighlight'],
    'editorInlayHint.foreground': [
      'editorInlayHint.typeForeground',
      'editorInlayHint.parameterForeground',
    ],
    'editorInlayHint.background': [
      'editorInlayHint.typeBackground',
      'editorInlayHint.parameterBackground',
    ],
    'editorLightBulb.foreground': ['editorLightBulbAi.foreground'],
    'button.background': ['button.hoverBackground'],
    'list.activeSelectionForeground': ['quickInputList.focusForeground'],
    'list.activeSelectionIconForeground': [
      'quickInputList.focusIconForeground',
    ],
    'list.highlightForeground': [
      'list.focusHighlightForeground',
      'quickInputList.focusHighlightForeground',
    ],
    'list.focusHighlightForeground': [
      'quickInputList.focusHighlightForeground',
    ],
    'scrollbar.shadow': ['editorStickyScroll.shadow'],
    'scrollbarSlider.background': ['minimapSlider.background'],
    'scrollbarSlider.hoverBackground': ['minimapSlider.hoverBackground'],
    'scrollbarSlider.activeBackground': ['minimapSlider.activeBackground'],
    'editor.lineHighlightBackground': [
      'editor.inactiveLineHighlightBackground',
    ],
    'editorCursor.foreground': [
      'editorMultiCursor.primary.foreground',
      'editorMultiCursor.secondary.foreground',
    ],
    'editorCursor.background': [
      'editorMultiCursor.primary.background',
      'editorMultiCursor.secondary.background',
    ],
    'editorWhitespace.foreground': [
      'editorWordWrapIndicator.foreground',
      'editorIndentGuide.background',
      'editorIndentGuide.activeBackground',
      'editorIndentGuide.background1',
      'editorIndentGuide.activeBackground1',
    ],
    'editorIndentGuide.background': ['editorIndentGuide.background1'],
    'editorIndentGuide.activeBackground': [
      'editorIndentGuide.activeBackground1',
    ],
    'editorActiveLineNumber.foreground': ['editorLineNumber.activeForeground'],
    'sideBar.background': ['diffEditor.unchangedRegionBackground'],
  },
  .highContrastLight: {
    'editor.wordHighlightBackground': ['editor.wordHighlightTextBackground'],
    'editor.wordHighlightBorder': ['editor.wordHighlightTextBorder'],
    'editorOverviewRuler.selectionHighlightForeground': [
      'editorOverviewRuler.wordHighlightTextForeground',
    ],
    'foreground': [
      'descriptionForeground',
      'editor.foreground',
      'editorWidget.foreground',
      'editorHoverWidget.foreground',
      'diffEditor.unchangedRegionForeground',
      'input.foreground',
      'inputValidation.errorForeground',
      'input.placeholderForeground',
      'inputOption.activeForeground',
      'keybindingLabel.foreground',
      'keybindingLabel.bottomBorder',
    ],
    'icon.foreground': ['editorGutter.foldingControlForeground'],
    'focusBorder': [
      'contrastActiveBorder',
      'editor.selectionHighlightBorder',
      'editor.findMatchBackground',
      'editor.findMatchHighlightBackground',
      'editor.findMatchBorder',
      'editor.findMatchHighlightBorder',
      'editor.findRangeHighlightBorder',
      'editor.wordHighlightBorder',
      'editor.wordHighlightStrongBorder',
      'editor.wordHighlightTextBorder',
      'list.highlightForeground',
      'list.focusHighlightForeground',
      'minimap.findMatchHighlight',
      'quickInputList.focusHighlightForeground',
      'editor.rangeHighlightBorder',
      'editor.symbolHighlightBorder',
      'editorActiveLineNumber.foreground',
      'editorLineNumber.activeForeground',
    ],
    'contrastBorder': [
      'inputValidation.errorBorder',
      'editorStickyScroll.border',
      'editorWidget.border',
      'editorHoverWidget.border',
      'diffEditor.border',
      'widget.border',
      'input.border',
      'inputOption.activeBorder',
      'inputValidation.infoBorder',
      'keybindingLabel.border',
      'menu.separatorBackground',
      'minimapSlider.background',
      'minimapSlider.hoverBackground',
      'minimapSlider.activeBackground',
      'scrollbarSlider.background',
      'scrollbarSlider.hoverBackground',
      'scrollbarSlider.activeBackground',
      'editor.lineHighlightBorder',
      'editorBracketMatch.border',
      'editorUnnecessaryCode.border',
    ],
    'contrastActiveBorder': [
      'editor.selectionHighlightBorder',
      'editor.findMatchBackground',
      'editor.findMatchHighlightBackground',
      'editor.findMatchBorder',
      'editor.findMatchHighlightBorder',
      'editor.findRangeHighlightBorder',
      'editor.wordHighlightBorder',
      'editor.wordHighlightStrongBorder',
      'editor.wordHighlightTextBorder',
      'minimap.findMatchHighlight',
      'editor.rangeHighlightBorder',
      'editor.symbolHighlightBorder',
      'editorActiveLineNumber.foreground',
      'editorLineNumber.activeForeground',
    ],
    'editor.background': [
      'editorStickyScroll.background',
      'editorStickyScrollGutter.background',
      'editor.findMatchBackground',
      'editorGutter.background',
    ],
    'editorWidget.background': [
      'editorHoverWidget.background',
      'editorHoverWidget.statusBarBackground',
      'editorActionList.background',
    ],
    'editorWidget.foreground': ['editorHoverWidget.foreground'],
    'editorWidget.border': ['editorHoverWidget.border'],
    'editorError.foreground': ['problemsErrorIcon.foreground'],
    'editorWarning.background': ['editorUnicodeHighlight.background'],
    'editorWarning.foreground': [
      'problemsWarningIcon.foreground',
      'editorUnicodeHighlight.border',
    ],
    'editorWarning.border': [
      'minimap.warningHighlight',
      'editorOverviewRuler.warningForeground',
    ],
    'editorInfo.foreground': ['problemsInfoIcon.foreground'],
    'editorInfo.border': [
      'minimap.infoHighlight',
      'editorOverviewRuler.infoForeground',
    ],
    'editor.selectionBackground': [
      'editor.inactiveSelectionBackground',
      'minimap.selectionHighlight',
    ],
    'editor.selectionHighlightBackground': [
      'minimap.selectionOccurrenceHighlight',
    ],
    'editor.findMatchHighlightBorder': ['minimap.findMatchHighlight'],
    'editorInlayHint.foreground': [
      'editorInlayHint.typeForeground',
      'editorInlayHint.parameterForeground',
    ],
    'editorInlayHint.background': [
      'editorInlayHint.typeBackground',
      'editorInlayHint.parameterBackground',
    ],
    'editorLightBulb.foreground': ['editorLightBulbAi.foreground'],
    'button.background': ['button.hoverBackground'],
    'list.activeSelectionForeground': ['quickInputList.focusForeground'],
    'list.activeSelectionIconForeground': [
      'quickInputList.focusIconForeground',
    ],
    'list.highlightForeground': [
      'list.focusHighlightForeground',
      'quickInputList.focusHighlightForeground',
    ],
    'list.focusHighlightForeground': [
      'quickInputList.focusHighlightForeground',
    ],
    'badge.background': [
      'editorInlayHint.background',
      'editorInlayHint.typeBackground',
      'editorInlayHint.parameterBackground',
    ],
    'scrollbar.shadow': ['editorStickyScroll.shadow'],
    'scrollbarSlider.background': ['minimapSlider.background'],
    'scrollbarSlider.hoverBackground': ['minimapSlider.hoverBackground'],
    'scrollbarSlider.activeBackground': ['minimapSlider.activeBackground'],
    'editor.lineHighlightBackground': [
      'editor.inactiveLineHighlightBackground',
    ],
    'editorCursor.foreground': [
      'editorMultiCursor.primary.foreground',
      'editorMultiCursor.secondary.foreground',
    ],
    'editorCursor.background': [
      'editorMultiCursor.primary.background',
      'editorMultiCursor.secondary.background',
    ],
    'editorWhitespace.foreground': [
      'editorWordWrapIndicator.foreground',
      'editorIndentGuide.background',
      'editorIndentGuide.activeBackground',
      'editorIndentGuide.background1',
      'editorIndentGuide.activeBackground1',
    ],
    'editorIndentGuide.background': ['editorIndentGuide.background1'],
    'editorIndentGuide.activeBackground': [
      'editorIndentGuide.activeBackground1',
    ],
    'editorActiveLineNumber.foreground': ['editorLineNumber.activeForeground'],
    'sideBar.background': ['diffEditor.unchangedRegionBackground'],
  },
};

void main() {
  test('every color has the default of upstream in every kind of theme', () {
    final platformIds = {for (final color in kPlatformColors) color.id};

    expect({
      for (final color in colorRegistry.colors)
        if (!platformIds.contains(color.id))
          color.id: [
            for (final kind in const <EditorColorScheme>[
              .dark,
              .light,
              .highContrastDark,
              .highContrastLight,
            ])
              DefaultColorTheme(
                colorRegistry,
                kind,
              ).getColor(color)?.formatHexA(),
          ],
    }, _kExpected);
  });

  test('a color that a theme sets reaches those that refer to it', () {
    final ids = [
      for (final color in colorRegistry.colors) color.id,
      'sideBar.background',
    ];

    for (final kind in EditorColorScheme.values) {
      List<String?> resolveAll([Map<String, String> colors = const {}]) {
        final theme = DefaultColorTheme(colorRegistry, kind, colors);
        return [
          for (final color in colorRegistry.colors)
            theme.getColor(color)?.formatHexA(),
        ];
      }

      final defaults = resolveAll();
      List<String> dependents(String id) => [
        for (final (index, value) in resolveAll({id: '#12345678'}).indexed)
          if (value != defaults[index] && ids[index] != id) ids[index],
      ];

      expect(
        [
          for (final id in ids)
            if (dependents(id).isNotEmpty) id,
        ],
        unorderedEquals(_kDependents[kind]!.keys),
        reason: '$kind',
      );
      for (final MapEntry(key: id, value: expected)
          in _kDependents[kind]!.entries) {
        expect(dependents(id), unorderedEquals(expected), reason: '$kind, $id');
      }
    }
  });

  test('the registry has the colors of the platform too', () {
    expect(colorRegistry.colors.take(kPlatformColors.length), kPlatformColors);
  });

  test('imeInputBackground covers what is below', () {
    EditorColor? background(String? lineHighlight) => imeInputBackground(
      TestColorTheme({
        'editor.background': '#111111',
        'editor.lineHighlightBackground': ?lineHighlight,
      }),
    );

    expect(background('#222222'), EditorColor.fromHex('#222222'));
    expect(background('#22222280'), EditorColor.fromHex('#22222280'));
    expect(background('#22222200'), EditorColor.fromHex('#111111'));
    expect(background(null), EditorColor.fromHex('#111111'));
    expect(imeInputBackground(TestColorTheme()), isNull);
  });
}
