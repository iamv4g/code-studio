import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';

/// Creates editors with what this package alone has, for the tests that also run in a
/// browser: there a test finds no file of another package.
class PlainEditors() {
  late final EditorServices services;

  this {
    final fonts = SystemFontMeasurements();
    services = EditorServices(
      fontMeasurements: fonts,
      themes: _Themes(),
      scheduleAtNextAnimationFrame: scheduleAtNextFrame,
      clipboard: systemClipboard,
    );
    addTearDown(() {
      services.dispose();
      fonts.dispose();
    });
  }

  CodeEditor create(String text) {
    final model = services.createText(text);
    addTearDown(model.dispose);
    final editor = CodeEditor(services, text: model);
    addTearDown(editor.dispose);
    return editor;
  }
}

class _Themes() implements IThemeService {
  @override
  final IColorTheme colorTheme = const _Theme();

  @override
  Event<IColorTheme> get onDidColorThemeChange => Event.none;
}

class const _Theme() implements IColorTheme {
  @override
  EditorColorScheme get type => .dark;

  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      colorRegistry.resolveDefaultColor(color, this);

  @override
  bool defines(ThemeColor color) => false;
}
