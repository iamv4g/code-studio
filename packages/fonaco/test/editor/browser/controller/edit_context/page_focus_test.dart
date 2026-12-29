import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';

import '../../../../support/page_field_native.dart'
    if (dart.library.js_interop) '../../../../support/page_field_web.dart';

// A test for the web finds no file outside of this package.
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

void main() {
  testWidgets('an editor in a page keeps the focus with its field', (
    tester,
  ) async {
    // The engine puts such a field into the page for each connection. In a test
    // no connection reaches the engine.
    final view = PageField.ofView();
    final field = PageField('textarea', {
      'class': 'flt-text-editing',
    }, parent: view)..focus();
    addTearDown(field.remove);
    final fonts = SystemFontMeasurements();
    final services = EditorServices(
      fontMeasurements: fonts,
      themes: _Themes(),
      scheduleAtNextAnimationFrame: scheduleAtNextFrame,
      clipboard: systemClipboard,
    );
    addTearDown(() {
      services.dispose();
      fonts.dispose();
    });
    final text = services.createText('one');
    addTearDown(text.dispose);
    final editor = CodeEditor(services, text: text);
    addTearDown(editor.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: CodeEditorView(editor: editor),
      ),
    );
    await tester.tapAt(const Offset(200, 10), kind: .mouse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(editor.hasTextFocus, isTrue);

    view.focus();
    expect(view.hasFocus, isTrue);
    await tester.pump(Duration.zero);
    expect(field.hasFocus, isTrue);

    await tester.pumpWidget(const SizedBox());
    view.focus();
    await tester.pump(const Duration(seconds: 1));
    expect(view.hasFocus, isTrue);
  }, skip: !kIsWeb);
}
