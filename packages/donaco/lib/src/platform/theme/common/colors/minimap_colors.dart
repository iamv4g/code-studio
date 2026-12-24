import '../color_utils.dart';
import 'editor_colors.dart';
import 'misc_colors.dart';

/// Minimap marker color for find matches. In light and dark themes, the default
/// uses the overview ruler search match color at 80% opacity.
const kMinimapFindMatch = ColorContribution(
  'minimap.findMatchHighlight',
  dark: .withOpacity(kOverviewRulerFindMatchForeground, 0.8),
  light: .withOpacity(kOverviewRulerFindMatchForeground, 0.8),
  hcDark: kEditorFindMatchHighlightBorder,
  hcLight: kEditorFindMatchHighlightBorder,
);

/// Minimap marker color for repeating editor selections.
const kMinimapSelectionOccurrenceHighlight = ColorContribution.all(
  'minimap.selectionOccurrenceHighlight',
  kEditorSelectionHighlight,
);

/// Minimap marker color for the editor selection.
const kMinimapSelection = ColorContribution.all(
  'minimap.selectionHighlight',
  kEditorSelectionBackground,
);

/// Minimap marker color for infos.
const kMinimapInfo = ColorContribution(
  'minimap.infoHighlight',
  dark: kEditorInfoForeground,
  light: kEditorInfoForeground,
  hcDark: kEditorInfoBorder,
  hcLight: kEditorInfoBorder,
);

/// Minimap marker color for warnings.
const kMinimapWarning = ColorContribution(
  'minimap.warningHighlight',
  dark: kEditorWarningForeground,
  light: kEditorWarningForeground,
  hcDark: kEditorWarningBorder,
  hcLight: kEditorWarningBorder,
);

/// Minimap marker color for errors.
const kMinimapError = ColorContribution(
  'minimap.errorHighlight',
  dark: .transparent(.hex('#ff1212'), 0.7),
  light: .transparent(.hex('#ff1212'), 0.7),
  hcDark: .hex('#ff3232'),
  hcLight: .hex('#B5200D'),
);

/// Minimap background color.
const kMinimapBackground = ColorContribution.all('minimap.background', null);

/// Opacity of foreground elements rendered in the minimap. For example,
/// "#000000c0" will render the elements with 75% opacity.
const kMinimapForegroundOpacity = ColorContribution.all(
  'minimap.foregroundOpacity',
  .hex('#000f'),
);

/// Minimap slider background color.
const kMinimapSliderBackground = ColorContribution.all(
  'minimapSlider.background',
  .transparent(kScrollbarSliderBackground, 0.5),
);

/// Minimap slider background color when hovering.
const kMinimapSliderHoverBackground = ColorContribution.all(
  'minimapSlider.hoverBackground',
  .transparent(kScrollbarSliderHoverBackground, 0.5),
);

/// Minimap slider background color when clicked on.
const kMinimapSliderActiveBackground = ColorContribution.all(
  'minimapSlider.activeBackground',
  .transparent(kScrollbarSliderActiveBackground, 0.5),
);

/// The colors of this file, for the registry.
const List<ColorContribution> kMinimapColors = [
  kMinimapFindMatch,
  kMinimapSelectionOccurrenceHighlight,
  kMinimapSelection,
  kMinimapInfo,
  kMinimapWarning,
  kMinimapError,
  kMinimapBackground,
  kMinimapForegroundOpacity,
  kMinimapSliderBackground,
  kMinimapSliderHoverBackground,
  kMinimapSliderActiveBackground,
];
