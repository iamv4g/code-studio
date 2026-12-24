import '../color_utils.dart';
import 'base_colors.dart';
import 'editor_colors.dart';

/// List/Tree background color for the focused item when the list/tree is
/// active. An active list/tree has keyboard focus, an inactive does not.
const kListFocusBackground = ColorContribution.all(
  'list.focusBackground',
  null,
);

/// List/Tree background color for the selected item when the list/tree is
/// active. An active list/tree has keyboard focus, an inactive does not.
const kListActiveSelectionBackground = ColorContribution(
  'list.activeSelectionBackground',
  dark: .hex('#04395E'),
  light: .hex('#0060C0'),
  hcDark: null,
  hcLight: .transparent(.hex('#0F4A85'), 0.1),
);

/// List/Tree foreground color for the selected item when the list/tree is
/// active. An active list/tree has keyboard focus, an inactive does not.
const kListActiveSelectionForeground = ColorContribution(
  'list.activeSelectionForeground',
  dark: .hex('#ffffff'),
  light: .hex('#ffffff'),
  hcDark: null,
  hcLight: null,
);

/// List/Tree icon foreground color for the selected item when the list/tree is
/// active. An active list/tree has keyboard focus, an inactive does not.
const kListActiveSelectionIconForeground = ColorContribution.all(
  'list.activeSelectionIconForeground',
  null,
);

/// List/Tree background color for the selected item when the list/tree is
/// inactive. An active list/tree has keyboard focus, an inactive does not.
const kListInactiveSelectionBackground = ColorContribution(
  'list.inactiveSelectionBackground',
  dark: .hex('#37373D'),
  light: .hex('#E4E6F1'),
  hcDark: null,
  hcLight: .transparent(.hex('#0F4A85'), 0.1),
);

/// List/Tree background when hovering over items using the mouse.
const kListHoverBackground = ColorContribution(
  'list.hoverBackground',
  dark: .hex('#2A2D2E'),
  light: .hex('#F0F0F0'),
  hcDark: .transparent(.hex('#ffffff'), 0.1),
  hcLight: .transparent(.hex('#0F4A85'), 0.1),
);

/// List/Tree foreground color of the match highlights when searching inside the
/// list/tree.
const kListHighlightForeground = ColorContribution(
  'list.highlightForeground',
  dark: .hex('#2AAAFF'),
  light: .hex('#0066BF'),
  hcDark: kFocusBorder,
  hcLight: kFocusBorder,
);

/// List/Tree foreground color of the match highlights on actively focused items
/// when searching inside the list/tree.
const kListFocusHighlightForeground = ColorContribution(
  'list.focusHighlightForeground',
  dark: kListHighlightForeground,
  light: .ifDefinedThenElse(
    kListActiveSelectionBackground,
    kListHighlightForeground,
    .hex('#BBE7FF'),
  ),
  hcDark: kListHighlightForeground,
  hcLight: kListHighlightForeground,
);

// ------ action list

/// Action List background color.
const kEditorActionListBackground = ColorContribution.all(
  'editorActionList.background',
  kEditorWidgetBackground,
);

/// The colors of this file, for the registry.
const List<ColorContribution> kListColors = [
  kListFocusBackground,
  kListActiveSelectionBackground,
  kListActiveSelectionForeground,
  kListActiveSelectionIconForeground,
  kListInactiveSelectionBackground,
  kListHoverBackground,
  kListHighlightForeground,
  kListFocusHighlightForeground,
  kEditorActionListBackground,
];
