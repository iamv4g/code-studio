import '../../base/common/color.dart';
import '../../base/common/themables.dart';
import '../../platform/theme/common/theme.dart';
import '../../platform/theme/common/theme_service.dart';

/// The color theme of an editor. The parts of its view keep this object, whose
/// [value] can change.
class EditorTheme(var IColorTheme value) {
  EditorColorScheme get type => value.type;

  EditorColor? getColor(ThemeColor color) => value.getColor(color);
}
