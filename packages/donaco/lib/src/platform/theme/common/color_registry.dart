import 'color_utils.dart';
import 'colors/base_colors.dart';
import 'colors/editor_colors.dart';
import 'colors/input_colors.dart';
import 'colors/list_colors.dart';
import 'colors/menu_colors.dart';
import 'colors/minimap_colors.dart';
import 'colors/misc_colors.dart';
import 'colors/quickpick_colors.dart';

export 'color_utils.dart';
export 'colors/base_colors.dart';
export 'colors/editor_colors.dart';
export 'colors/input_colors.dart';
export 'colors/list_colors.dart';
export 'colors/menu_colors.dart';
export 'colors/minimap_colors.dart';
export 'colors/misc_colors.dart';
export 'colors/quickpick_colors.dart';

/// The colors of the platform that the editor uses.
const List<ColorContribution> kPlatformColors = [
  ...kBaseColors,
  ...kEditorColors,
  ...kInputColors,
  ...kListColors,
  ...kMenuColors,
  ...kMinimapColors,
  ...kMiscColors,
  ...kQuickpickColors,
];
