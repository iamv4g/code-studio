// No upstream test covers the colors that the port has.
import 'package:donaco/src/platform/theme/common/color_registry.dart';
import 'package:donaco/src/platform/theme/common/theme.dart';
import 'package:test/test.dart';

import 'test_theme_service.dart';

/// The colors that upstream gives in a dark, a light, a dark high contrast and a
/// light high contrast theme, as #RRGGBBAA. Written by upstream, not by the port.
const _kExpected = {
  // baseColors.ts
  'foreground': ['#ccccccff', '#616161ff', '#ffffffff', '#292929ff'],
  'disabledForeground': ['#cccccc80', '#61616180', '#a5a5a5ff', '#7f7f7fff'],
  'errorForeground': ['#f48771ff', '#a1260dff', '#f48771ff', '#b5200dff'],
  'descriptionForeground': ['#ccccccb3', '#717171ff', '#ffffffb3', '#292929b3'],
  'icon.foreground': ['#c5c5c5ff', '#424242ff', '#ffffffff', '#292929ff'],
  'focusBorder': ['#007fd4ff', '#0090f1ff', '#f38518ff', '#006bbdff'],
  'contrastBorder': [null, null, '#6fc3dfff', '#0f4a85ff'],
  'contrastActiveBorder': [null, null, '#f38518ff', '#006bbdff'],
  'textLink.foreground': ['#3794ffff', '#006ab1ff', '#21a6ffff', '#0f4a85ff'],
  'textLink.activeForeground': [
    '#3794ffff',
    '#006ab1ff',
    '#21a6ffff',
    '#0f4a85ff',
  ],
  'textCodeBlock.background': [
    '#0a0a0a66',
    '#dcdcdc66',
    '#000000ff',
    '#f2f2f2ff',
  ],
  // editorColors.ts
  'editor.background': ['#1e1e1eff', '#ffffffff', '#000000ff', '#ffffffff'],
  'editor.foreground': ['#bbbbbbff', '#333333ff', '#ffffffff', '#292929ff'],
  'editorStickyScroll.background': [
    '#1e1e1eff',
    '#ffffffff',
    '#000000ff',
    '#ffffffff',
  ],
  'editorStickyScrollGutter.background': [
    '#1e1e1eff',
    '#ffffffff',
    '#000000ff',
    '#ffffffff',
  ],
  'editorStickyScrollHover.background': [
    '#2a2d2eff',
    '#f0f0f0ff',
    null,
    '#0f4a851a',
  ],
  'editorStickyScroll.border': [null, null, '#6fc3dfff', '#0f4a85ff'],
  'editorStickyScroll.shadow': ['#000000ff', '#ddddddff', null, null],
  'editorWidget.background': [
    '#252526ff',
    '#f3f3f3ff',
    '#0c141fff',
    '#ffffffff',
  ],
  'editorWidget.foreground': [
    '#ccccccff',
    '#616161ff',
    '#ffffffff',
    '#292929ff',
  ],
  'editorWidget.border': ['#cccccc33', '#61616133', '#6fc3dfff', '#0f4a85ff'],
  'editorWidget.resizeBorder': [null, null, null, null],
  'editorError.background': [null, null, null, null],
  'editorError.foreground': [
    '#f14c4cff',
    '#e51400ff',
    '#f48771ff',
    '#b5200dff',
  ],
  'editorError.border': [null, null, '#e47777cc', '#b5200dff'],
  'editorWarning.background': [null, null, null, null],
  'editorWarning.foreground': [
    '#cca700ff',
    '#bf8803ff',
    '#ffd370ff',
    '#895503ff',
  ],
  'editorWarning.border': [null, null, '#ffcc00cc', '#ffcc00cc'],
  'editorInfo.background': [null, null, null, null],
  'editorInfo.foreground': ['#59a4f9ff', '#0063d3ff', '#59a4f9ff', '#0063d3ff'],
  'editorInfo.border': [null, null, '#59a4f9cc', '#292929ff'],
  'editorHint.foreground': ['#eeeeeeb3', '#6c6c6cff', null, null],
  'editorHint.border': [null, null, '#eeeeeecc', '#292929ff'],
  'editorLink.activeForeground': [
    '#4e94ceff',
    '#0000ffff',
    '#00ffffff',
    '#292929ff',
  ],
  'editor.selectionBackground': [
    '#264f78ff',
    '#add6ffff',
    '#f3f518ff',
    '#0f4a85ff',
  ],
  'editor.selectionForeground': [null, null, '#000000ff', '#ffffffff'],
  'editor.inactiveSelectionBackground': [
    '#264f7880',
    '#add6ff80',
    '#f3f518b3',
    '#0f4a8580',
  ],
  'editor.selectionHighlightBackground': ['#1d3b5a99', '#dbedff99', null, null],
  'editor.selectionHighlightBorder': [null, null, '#f38518ff', '#006bbdff'],
  'editor.compositionBorder': [
    '#ffffffff',
    '#000000ff',
    '#ffffffff',
    '#000000ff',
  ],
  'editor.findMatchBackground': [
    '#515c6aff',
    '#a8ac94ff',
    '#914f0eff',
    '#4f98d1ff',
  ],
  'editor.findMatchForeground': [null, null, '#ffffffff', '#000000ff'],
  'editor.findMatchHighlightBackground': [
    '#ea5c0055',
    '#ea5c0055',
    '#f3851859',
    '#006bbd59',
  ],
  'editor.findMatchHighlightForeground': [null, null, '#ffffffff', '#000000ff'],
  'editor.findRangeHighlightBackground': ['#3a3d4166', '#b4b4b44d', null, null],
  'editor.findMatchBorder': [null, null, '#f38518ff', '#006bbdff'],
  'editor.findMatchHighlightBorder': [null, null, '#f38518ff', '#006bbdff'],
  'editor.findRangeHighlightBorder': [null, null, '#f3851866', '#006bbd66'],
  'editor.hoverHighlightBackground': [
    '#264f7840',
    '#add6ff26',
    '#add6ff26',
    null,
  ],
  'editorHoverWidget.background': [
    '#252526ff',
    '#f3f3f3ff',
    '#0c141fff',
    '#ffffffff',
  ],
  'editorHoverWidget.foreground': [
    '#ccccccff',
    '#616161ff',
    '#ffffffff',
    '#292929ff',
  ],
  'editorHoverWidget.linkForeground': [null, null, null, null],
  'editorHoverWidget.border': [
    '#cccccc33',
    '#61616133',
    '#6fc3dfff',
    '#0f4a85ff',
  ],
  'editorHoverWidget.statusBarBackground': [
    '#2c2c2dff',
    '#e7e7e7ff',
    '#0c141fff',
    '#ffffffff',
  ],
  'editorInlayHint.foreground': [
    '#969696ff',
    '#969696ff',
    '#ffffffff',
    '#000000ff',
  ],
  'editorInlayHint.background': [
    '#4d4d4d1a',
    '#c4c4c41a',
    '#ffffff1a',
    '#0f4a851a',
  ],
  'editorInlayHint.typeForeground': [
    '#969696ff',
    '#969696ff',
    '#ffffffff',
    '#000000ff',
  ],
  'editorInlayHint.typeBackground': [
    '#4d4d4d1a',
    '#c4c4c41a',
    '#ffffff1a',
    '#0f4a851a',
  ],
  'editorInlayHint.parameterForeground': [
    '#969696ff',
    '#969696ff',
    '#ffffffff',
    '#000000ff',
  ],
  'editorInlayHint.parameterBackground': [
    '#4d4d4d1a',
    '#c4c4c41a',
    '#ffffff1a',
    '#0f4a851a',
  ],
  'editorLightBulb.foreground': [
    '#ffcc00ff',
    '#ddb100ff',
    '#ffcc00ff',
    '#007accff',
  ],
  'editorLightBulbAutoFix.foreground': [
    '#75beffff',
    '#007accff',
    '#75beffff',
    '#007accff',
  ],
  'editorLightBulbAi.foreground': [
    '#ffcc00ff',
    '#ddb100ff',
    '#ffcc00ff',
    '#007accff',
  ],
  'editor.snippetTabstopHighlightBackground': [
    '#7c7c7c4d',
    '#0a326433',
    '#7c7c7c4d',
    '#0a326433',
  ],
  'editor.snippetTabstopHighlightBorder': [null, null, null, null],
  'editor.snippetFinalTabstopHighlightBackground': [null, null, null, null],
  'editor.snippetFinalTabstopHighlightBorder': [
    '#525252ff',
    '#0a326480',
    '#525252ff',
    '#292929ff',
  ],
  'diffEditor.insertedTextBackground': ['#9ccc2c33', '#9ccc2c40', null, null],
  'diffEditor.removedTextBackground': ['#ff000033', '#ff000033', null, null],
  'diffEditor.insertedLineBackground': ['#9bb95533', '#9bb95533', null, null],
  'diffEditor.removedLineBackground': ['#ff000033', '#ff000033', null, null],
  'diffEditorGutter.insertedLineBackground': [null, null, null, null],
  'diffEditorGutter.removedLineBackground': [null, null, null, null],
  'diffEditorOverview.insertedForeground': [null, null, null, null],
  'diffEditorOverview.removedForeground': [null, null, null, null],
  'diffEditor.insertedTextBorder': [null, null, '#33ff2eff', '#374e06ff'],
  'diffEditor.removedTextBorder': [null, null, '#ff008fff', '#ad0707ff'],
  'diffEditor.border': [null, null, '#6fc3dfff', '#0f4a85ff'],
  'diffEditor.diagonalFill': ['#cccccc33', '#22222233', null, null],
  'diffEditor.unchangedRegionBackground': [null, null, null, null],
  'diffEditor.unchangedRegionForeground': [
    '#ccccccff',
    '#616161ff',
    '#ffffffff',
    '#292929ff',
  ],
  'diffEditor.unchangedCodeBackground': ['#74747429', '#b8b8b829', null, null],
  'widget.shadow': ['#0000005c', '#00000029', null, null],
  'widget.border': [null, null, '#6fc3dfff', '#0f4a85ff'],
  'toolbar.hoverBackground': ['#5a5d5e50', '#b8b8b850', null, null],
  'toolbar.activeBackground': ['#63666750', '#a6a6a650', null, null],
  'editorOverviewRuler.findMatchForeground': [
    '#d186167e',
    '#d186167e',
    '#ab5a00ff',
    '#ab5a00ff',
  ],
  'editorOverviewRuler.selectionHighlightForeground': [
    '#a0a0a0cc',
    '#a0a0a0cc',
    '#a0a0a0cc',
    '#a0a0a0cc',
  ],
  'problemsErrorIcon.foreground': [
    '#f14c4cff',
    '#e51400ff',
    '#f48771ff',
    '#b5200dff',
  ],
  'problemsWarningIcon.foreground': [
    '#cca700ff',
    '#bf8803ff',
    '#ffd370ff',
    '#895503ff',
  ],
  'problemsInfoIcon.foreground': [
    '#59a4f9ff',
    '#0063d3ff',
    '#59a4f9ff',
    '#0063d3ff',
  ],
  // inputColors.ts
  'input.background': ['#3c3c3cff', '#ffffffff', '#000000ff', '#ffffffff'],
  'input.foreground': ['#ccccccff', '#616161ff', '#ffffffff', '#292929ff'],
  'input.border': [null, null, '#6fc3dfff', '#0f4a85ff'],
  'inputOption.activeBorder': [
    '#007accff',
    '#007accff',
    '#6fc3dfff',
    '#0f4a85ff',
  ],
  'inputOption.hoverBackground': ['#5a5d5e80', '#b8b8b850', null, null],
  'inputOption.activeBackground': [
    '#007fd466',
    '#0090f133',
    '#00000000',
    '#00000000',
  ],
  'inputOption.activeForeground': [
    '#ffffffff',
    '#000000ff',
    '#ffffffff',
    '#292929ff',
  ],
  'input.placeholderForeground': [
    '#cccccc80',
    '#61616180',
    '#ffffffb3',
    '#292929b3',
  ],
  'inputValidation.infoBorder': [
    '#007accff',
    '#007accff',
    '#6fc3dfff',
    '#0f4a85ff',
  ],
  'inputValidation.errorBackground': [
    '#5a1d1dff',
    '#f2dedeff',
    '#000000ff',
    '#ffffffff',
  ],
  'inputValidation.errorForeground': [null, null, null, '#292929ff'],
  'inputValidation.errorBorder': [
    '#be1100ff',
    '#be1100ff',
    '#6fc3dfff',
    '#0f4a85ff',
  ],
  'button.foreground': ['#ffffffff', '#ffffffff', '#ffffffff', '#ffffffff'],
  'button.background': ['#0e639cff', '#007accff', '#000000ff', '#0f4a85ff'],
  'button.hoverBackground': [
    '#1177bbff',
    '#0062a3ff',
    '#000000ff',
    '#0f4a85ff',
  ],
  'keybindingLabel.background': [
    '#8080802b',
    '#dddddd66',
    '#00000000',
    '#00000000',
  ],
  'keybindingLabel.foreground': [
    '#ccccccff',
    '#555555ff',
    '#ffffffff',
    '#292929ff',
  ],
  'keybindingLabel.border': [
    '#33333399',
    '#cccccc66',
    '#6fc3dfff',
    '#0f4a85ff',
  ],
  'keybindingLabel.bottomBorder': [
    '#44444499',
    '#bbbbbb66',
    '#6fc3dfff',
    '#292929ff',
  ],
  // listColors.ts
  'list.focusBackground': [null, null, null, null],
  'list.activeSelectionBackground': [
    '#04395eff',
    '#0060c0ff',
    null,
    '#0f4a851a',
  ],
  'list.activeSelectionForeground': ['#ffffffff', '#ffffffff', null, null],
  'list.activeSelectionIconForeground': [null, null, null, null],
  'list.inactiveSelectionBackground': [
    '#37373dff',
    '#e4e6f1ff',
    null,
    '#0f4a851a',
  ],
  'list.hoverBackground': ['#2a2d2eff', '#f0f0f0ff', '#ffffff1a', '#0f4a851a'],
  'list.highlightForeground': [
    '#2aaaffff',
    '#0066bfff',
    '#f38518ff',
    '#006bbdff',
  ],
  'list.focusHighlightForeground': [
    '#2aaaffff',
    '#bbe7ffff',
    '#f38518ff',
    '#006bbdff',
  ],
  'editorActionList.background': [
    '#252526ff',
    '#f3f3f3ff',
    '#0c141fff',
    '#ffffffff',
  ],
  // menuColors.ts
  'menu.separatorBackground': [
    '#cccccc33',
    '#61616133',
    '#6fc3dfff',
    '#0f4a85ff',
  ],
  // minimapColors.ts
  'minimap.findMatchHighlight': [
    '#d18616cc',
    '#d18616cc',
    '#f38518ff',
    '#006bbdff',
  ],
  'minimap.selectionOccurrenceHighlight': [
    '#1d3b5a99',
    '#dbedff99',
    null,
    null,
  ],
  'minimap.selectionHighlight': [
    '#264f78ff',
    '#add6ffff',
    '#f3f518ff',
    '#0f4a85ff',
  ],
  'minimap.infoHighlight': ['#59a4f9ff', '#0063d3ff', '#59a4f9cc', '#292929ff'],
  'minimap.warningHighlight': [
    '#cca700ff',
    '#bf8803ff',
    '#ffcc00cc',
    '#ffcc00cc',
  ],
  'minimap.errorHighlight': [
    '#ff1212b3',
    '#ff1212b3',
    '#ff3232ff',
    '#b5200dff',
  ],
  'minimap.background': [null, null, null, null],
  'minimap.foregroundOpacity': [
    '#000000ff',
    '#000000ff',
    '#000000ff',
    '#000000ff',
  ],
  'minimapSlider.background': [
    '#79797933',
    '#64646433',
    '#6fc3df4d',
    '#0f4a8533',
  ],
  'minimapSlider.hoverBackground': [
    '#64646459',
    '#64646459',
    '#6fc3df66',
    '#0f4a8566',
  ],
  'minimapSlider.activeBackground': [
    '#bfbfbf33',
    '#0000004d',
    '#6fc3df80',
    '#0f4a8580',
  ],
  // miscColors.ts
  'badge.background': ['#4d4d4dff', '#c4c4c4ff', '#000000ff', '#0f4a85ff'],
  'scrollbar.shadow': ['#000000ff', '#ddddddff', null, null],
  'scrollbarSlider.background': [
    '#79797966',
    '#64646466',
    '#6fc3df99',
    '#0f4a8566',
  ],
  'scrollbarSlider.hoverBackground': [
    '#646464b3',
    '#646464b3',
    '#6fc3dfcc',
    '#0f4a85cc',
  ],
  'scrollbarSlider.activeBackground': [
    '#bfbfbf66',
    '#00000099',
    '#6fc3dfff',
    '#0f4a85ff',
  ],
  'scrollbar.background': [null, null, null, null],
  // quickpickColors.ts
  'quickInput.list.focusBackground': [null, null, null, null],
  'quickInputList.focusForeground': ['#ffffffff', '#ffffffff', null, null],
  'quickInputList.focusIconForeground': [null, null, null, null],
  'quickInputList.focusBackground': ['#04395eff', '#0060c0ff', null, null],
  'quickInputList.focusHighlightForeground': [
    '#2aaaffff',
    '#bbe7ffff',
    '#f38518ff',
    '#006bbdff',
  ],
};

void main() {
  test('every color has the default of upstream in every kind of theme', () {
    final registry = ColorRegistry(kPlatformColors);

    expect({
      for (final color in registry.colors)
        color.id: [
          for (final kind in const <EditorColorScheme>[
            .dark,
            .light,
            .highContrastDark,
            .highContrastLight,
          ])
            DefaultColorTheme(registry, kind).getColor(color)?.formatHexA(),
        ],
    }, _kExpected);
  });

  test('a default can refer to a color that only the application has', () {
    final registry = ColorRegistry(kPlatformColors)
      ..register(const .all('sideBar.background', .hex('#123456')));

    expect(
      DefaultColorTheme(registry)
          .getColor(kDiffUnchangedRegionBackground)
          ?.formatHex(),
      '#123456',
    );
  });
}
