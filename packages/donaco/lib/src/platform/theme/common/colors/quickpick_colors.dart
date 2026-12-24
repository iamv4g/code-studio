import '../color_utils.dart';
import 'list_colors.dart';

/// Please use quickInputList.focusBackground instead
const _kDeprecatedQuickInputListFocusBackground = ColorContribution.all(
  'quickInput.list.focusBackground',
  null,
);

/// Quick picker foreground color for the focused item.
const kQuickInputListFocusForeground = ColorContribution.all(
  'quickInputList.focusForeground',
  kListActiveSelectionForeground,
);

/// Quick picker icon foreground color for the focused item.
const kQuickInputListFocusIconForeground = ColorContribution.all(
  'quickInputList.focusIconForeground',
  kListActiveSelectionIconForeground,
);

/// Quick picker background color for the focused item.
const kQuickInputListFocusBackground = ColorContribution(
  'quickInputList.focusBackground',
  dark: .oneOf([
    _kDeprecatedQuickInputListFocusBackground,
    kListActiveSelectionBackground,
  ]),
  light: .oneOf([
    _kDeprecatedQuickInputListFocusBackground,
    kListActiveSelectionBackground,
  ]),
  hcDark: null,
  hcLight: null,
);

/// Quick picker foreground color of the match highlights on the focused item.
const kQuickInputListFocusHighlightForeground = ColorContribution.all(
  'quickInputList.focusHighlightForeground',
  kListFocusHighlightForeground,
);

/// The colors of this file, for the registry.
const List<ColorContribution> kQuickpickColors = [
  _kDeprecatedQuickInputListFocusBackground,
  kQuickInputListFocusForeground,
  kQuickInputListFocusIconForeground,
  kQuickInputListFocusBackground,
  kQuickInputListFocusHighlightForeground,
];
