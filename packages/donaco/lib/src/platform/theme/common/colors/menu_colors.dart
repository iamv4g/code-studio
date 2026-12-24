import '../color_utils.dart';
import 'base_colors.dart';

/// Color of a separator menu item in menus.
const kMenuSeparatorBackground = ColorContribution(
  'menu.separatorBackground',
  dark: .transparent(kForeground, 0.2),
  light: .transparent(kForeground, 0.2),
  hcDark: kContrastBorder,
  hcLight: kContrastBorder,
);

/// The colors of this file, for the registry.
const List<ColorContribution> kMenuColors = [kMenuSeparatorBackground];
