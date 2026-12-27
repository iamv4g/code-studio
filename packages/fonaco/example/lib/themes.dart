import 'package:donaco/donaco.dart';

/// The light and the dark theme of VS Code, as far as the colors have defaults.
class Themes() implements IThemeService {
  final _onDidChange = Emitter<IColorTheme>();

  @override
  IColorTheme colorTheme = const _DefaultTheme(.dark);

  @override
  Event<IColorTheme> get onDidColorThemeChange => _onDidChange.event;

  bool get isDark => colorTheme.type == .dark;

  void toggle() {
    colorTheme = _DefaultTheme(isDark ? .light : .dark);
    _onDidChange.fire(colorTheme);
  }

  void dispose() => _onDidChange.dispose();
}

class const _DefaultTheme(@override final EditorColorScheme type)
    implements IColorTheme {
  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      useDefault ? colorRegistry.resolveDefaultColor(color, this) : null;

  @override
  bool defines(ThemeColor color) => false;
}
