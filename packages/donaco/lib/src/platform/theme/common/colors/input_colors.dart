import '../color_utils.dart';
import 'base_colors.dart';

// ----- input

/// Input box background.
const kInputBackground = ColorContribution(
  'input.background',
  dark: .hex('#3C3C3C'),
  light: .hex('#ffffff'),
  hcDark: .hex('#000000'),
  hcLight: .hex('#ffffff'),
);

/// Input box foreground.
const kInputForeground = ColorContribution.all('input.foreground', kForeground);

/// Input box border.
const kInputBorder = ColorContribution(
  'input.border',
  dark: null,
  light: null,
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

/// Border color of activated options in input fields.
const kInputActiveOptionBorder = ColorContribution(
  'inputOption.activeBorder',
  dark: .hex('#007ACC'),
  light: .hex('#007ACC'),
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

/// Background color of options in input fields that the mouse is over.
const kInputActiveOptionHoverBackground = ColorContribution(
  'inputOption.hoverBackground',
  dark: .hex('#5a5d5e80'),
  light: .hex('#b8b8b850'),
  hcDark: null,
  hcLight: null,
);

/// Background hover color of options in input fields.
const kInputActiveOptionBackground = ColorContribution(
  'inputOption.activeBackground',
  dark: .transparent(kFocusBorder, 0.4),
  light: .transparent(kFocusBorder, 0.2),
  hcDark: .hex('#00000000'),
  hcLight: .hex('#00000000'),
);

/// Foreground color of activated options in input fields.
const kInputActiveOptionForeground = ColorContribution(
  'inputOption.activeForeground',
  dark: .hex('#ffffff'),
  light: .hex('#000000'),
  hcDark: kForeground,
  hcLight: kForeground,
);

/// Input box foreground color for placeholder text.
const kInputPlaceholderForeground = ColorContribution(
  'input.placeholderForeground',
  dark: .transparent(kForeground, 0.5),
  light: .transparent(kForeground, 0.5),
  hcDark: .transparent(kForeground, 0.7),
  hcLight: .transparent(kForeground, 0.7),
);

// ----- input validation

/// Input validation border color for information severity.
const kInputValidationInfoBorder = ColorContribution(
  'inputValidation.infoBorder',
  dark: .hex('#007acc'),
  light: .hex('#007acc'),
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

/// Input validation background color for error severity.
const kInputValidationErrorBackground = ColorContribution(
  'inputValidation.errorBackground',
  dark: .hex('#5A1D1D'),
  light: .hex('#F2DEDE'),
  hcDark: .hex('#000000'),
  hcLight: .hex('#ffffff'),
);

/// Input validation foreground color for error severity.
const kInputValidationErrorForeground = ColorContribution(
  'inputValidation.errorForeground',
  dark: null,
  light: null,
  hcDark: null,
  hcLight: kForeground,
);

/// Input validation border color for error severity.
const kInputValidationErrorBorder = ColorContribution(
  'inputValidation.errorBorder',
  dark: .hex('#BE1100'),
  light: .hex('#BE1100'),
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

// ------ button

/// Button foreground color.
const kButtonForeground = ColorContribution.all(
  'button.foreground',
  .hex('#ffffff'),
);

/// Button background color.
const kButtonBackground = ColorContribution(
  'button.background',
  dark: .hex('#0E639C'),
  light: .hex('#007ACC'),
  hcDark: .hex('#000000'),
  hcLight: .hex('#0F4A85'),
);

/// Button background color when hovering.
const kButtonHoverBackground = ColorContribution(
  'button.hoverBackground',
  dark: .lighten(kButtonBackground, 0.2),
  light: .darken(kButtonBackground, 0.2),
  hcDark: kButtonBackground,
  hcLight: kButtonBackground,
);

// ------ keybinding label

/// Keybinding label background color. The keybinding label is used to represent
/// a keyboard shortcut.
const kKeybindingLabelBackground = ColorContribution(
  'keybindingLabel.background',
  dark: .transparent(.hex('#808080'), 0.17),
  light: .transparent(.hex('#dddddd'), 0.4),
  hcDark: .hex('#00000000'),
  hcLight: .hex('#00000000'),
);

/// Keybinding label foreground color. The keybinding label is used to represent
/// a keyboard shortcut.
const kKeybindingLabelForeground = ColorContribution(
  'keybindingLabel.foreground',
  dark: .hex('#CCCCCC'),
  light: .hex('#555555'),
  hcDark: .hex('#ffffff'),
  hcLight: kForeground,
);

/// Keybinding label border color. The keybinding label is used to represent a
/// keyboard shortcut.
const kKeybindingLabelBorder = ColorContribution(
  'keybindingLabel.border',
  dark: .transparent(.hex('#333333'), 0.6),
  light: .transparent(.hex('#cccccc'), 0.4),
  hcDark: .hex('#6fc3df'),
  hcLight: kContrastBorder,
);

/// Keybinding label border bottom color. The keybinding label is used to
/// represent a keyboard shortcut.
const kKeybindingLabelBottomBorder = ColorContribution(
  'keybindingLabel.bottomBorder',
  dark: .transparent(.hex('#444444'), 0.6),
  light: .transparent(.hex('#bbbbbb'), 0.4),
  hcDark: .hex('#6fc3df'),
  hcLight: kForeground,
);

/// The colors of this file, for the registry.
const List<ColorContribution> kInputColors = [
  kInputBackground,
  kInputForeground,
  kInputBorder,
  kInputActiveOptionBorder,
  kInputActiveOptionHoverBackground,
  kInputActiveOptionBackground,
  kInputActiveOptionForeground,
  kInputPlaceholderForeground,
  kInputValidationInfoBorder,
  kInputValidationErrorBackground,
  kInputValidationErrorForeground,
  kInputValidationErrorBorder,
  kButtonForeground,
  kButtonBackground,
  kButtonHoverBackground,
  kKeybindingLabelBackground,
  kKeybindingLabelForeground,
  kKeybindingLabelBorder,
  kKeybindingLabelBottomBorder,
];
