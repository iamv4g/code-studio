import '../color_utils.dart';

/// Overall foreground color. This color is only used if not overridden by a
/// component.
const kForeground = ColorContribution(
  'foreground',
  dark: .hex('#CCCCCC'),
  light: .hex('#616161'),
  hcDark: .hex('#FFFFFF'),
  hcLight: .hex('#292929'),
);

/// Overall foreground for disabled elements. This color is only used if not
/// overridden by a component.
const kDisabledForeground = ColorContribution(
  'disabledForeground',
  dark: .hex('#CCCCCC80'),
  light: .hex('#61616180'),
  hcDark: .hex('#A5A5A5'),
  hcLight: .hex('#7F7F7F'),
);

/// Overall foreground color for error messages. This color is only used if not
/// overridden by a component.
const kErrorForeground = ColorContribution(
  'errorForeground',
  dark: .hex('#F48771'),
  light: .hex('#A1260D'),
  hcDark: .hex('#F48771'),
  hcLight: .hex('#B5200D'),
);

/// Foreground color for description text providing additional information, for
/// example for a label.
const kDescriptionForeground = ColorContribution(
  'descriptionForeground',
  dark: .transparent(kForeground, 0.7),
  light: .hex('#717171'),
  hcDark: .transparent(kForeground, 0.7),
  hcLight: .transparent(kForeground, 0.7),
);

/// The default color for icons in the workbench.
const kIconForeground = ColorContribution(
  'icon.foreground',
  dark: .hex('#C5C5C5'),
  light: .hex('#424242'),
  hcDark: .hex('#FFFFFF'),
  hcLight: .hex('#292929'),
);

/// Overall border color for focused elements. This color is only used if not
/// overridden by a component.
const kFocusBorder = ColorContribution(
  'focusBorder',
  dark: .hex('#007FD4'),
  light: .hex('#0090F1'),
  hcDark: .hex('#F38518'),
  hcLight: .hex('#006BBD'),
);

/// An extra border around elements to separate them from others for greater
/// contrast.
const kContrastBorder = ColorContribution(
  'contrastBorder',
  dark: null,
  light: null,
  hcDark: .hex('#6FC3DF'),
  hcLight: .hex('#0F4A85'),
);

/// An extra border around active elements to separate them from others for
/// greater contrast.
const kActiveContrastBorder = ColorContribution(
  'contrastActiveBorder',
  dark: null,
  light: null,
  hcDark: kFocusBorder,
  hcLight: kFocusBorder,
);

// ------ text link

/// Foreground color for links in text.
const kTextLinkForeground = ColorContribution(
  'textLink.foreground',
  dark: .hex('#3794FF'),
  light: .hex('#006AB1'),
  hcDark: .hex('#21A6FF'),
  hcLight: .hex('#0F4A85'),
);

/// Foreground color for links in text when clicked on and on mouse hover.
const kTextLinkActiveForeground = ColorContribution(
  'textLink.activeForeground',
  dark: .hex('#3794FF'),
  light: .hex('#006AB1'),
  hcDark: .hex('#21A6FF'),
  hcLight: .hex('#0F4A85'),
);

// ------ text code block

/// Background color for code blocks in text.
const kTextCodeBlockBackground = ColorContribution(
  'textCodeBlock.background',
  dark: .hex('#0a0a0a66'),
  light: .hex('#dcdcdc66'),
  hcDark: .hex('#000000'),
  hcLight: .hex('#F2F2F2'),
);

/// The colors of this file, for the registry.
const List<ColorContribution> kBaseColors = [
  kForeground,
  kDisabledForeground,
  kErrorForeground,
  kDescriptionForeground,
  kIconForeground,
  kFocusBorder,
  kContrastBorder,
  kActiveContrastBorder,
  kTextLinkForeground,
  kTextLinkActiveForeground,
  kTextCodeBlockBackground,
];
