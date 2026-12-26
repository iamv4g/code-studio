import '../color_utils.dart';
import 'base_colors.dart';

// ----- badge

/// Badge background color. Badges are small information labels, e.g. for search
/// results count.
const kBadgeBackground = ColorContribution(
  'badge.background',
  dark: .hex('#4D4D4D'),
  light: .hex('#C4C4C4'),
  hcDark: .hex('#000000'),
  hcLight: .hex('#0F4A85'),
);

// ----- scrollbar

/// Scrollbar shadow to indicate that the view is scrolled.
const kScrollbarShadow = ColorContribution(
  'scrollbar.shadow',
  dark: .hex('#000000'),
  light: .hex('#DDDDDD'),
  hcDark: null,
  hcLight: null,
);

/// Scrollbar slider background color.
const kScrollbarSliderBackground = ColorContribution(
  'scrollbarSlider.background',
  dark: .transparent(.hex('#797979'), 0.4),
  light: .transparent(.hex('#646464'), 0.4),
  hcDark: .transparent(kContrastBorder, 0.6),
  hcLight: .transparent(kContrastBorder, 0.4),
);

/// Scrollbar slider background color when hovering.
const kScrollbarSliderHoverBackground = ColorContribution(
  'scrollbarSlider.hoverBackground',
  dark: .transparent(.hex('#646464'), 0.7),
  light: .transparent(.hex('#646464'), 0.7),
  hcDark: .transparent(kContrastBorder, 0.8),
  hcLight: .transparent(kContrastBorder, 0.8),
);

/// Scrollbar slider background color when clicked on.
const kScrollbarSliderActiveBackground = ColorContribution(
  'scrollbarSlider.activeBackground',
  dark: .transparent(.hex('#BFBFBF'), 0.4),
  light: .transparent(.hex('#000000'), 0.6),
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

/// Scrollbar track background color.
const kScrollbarBackground = ColorContribution(
  'scrollbar.background',
  dark: null,
  light: null,
  hcDark: null,
  hcLight: null,
);

/// The colors of this file, for the registry.
const List<ColorContribution> kMiscColors = [
  kBadgeBackground,
  kScrollbarShadow,
  kScrollbarSliderBackground,
  kScrollbarSliderHoverBackground,
  kScrollbarSliderActiveBackground,
  kScrollbarBackground,
];
