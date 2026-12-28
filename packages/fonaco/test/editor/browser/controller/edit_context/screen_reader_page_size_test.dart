@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/screen_reader_page_size.dart';

import '../../../../support/test_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  int? sizeOf(
    OperatingSystem system, {
    AccessibilitySupport support = .enabled,
    int? size,
    bool isWeb = false,
  }) {
    final previous = operatingSystem;
    operatingSystem = system;
    addTearDown(() => operatingSystem = previous);
    final editor = TestEditor(
      '',
      options: EditorOptions(
        accessibilitySupport: support,
        accessibilityPageSize: size,
      ),
    );
    addTearDown(editor.dispose);
    return screenReaderPageSizeOf(editor.viewModel.options, isWeb: isWeb);
  }

  test('a page is for macOS and the web', () {
    expect(sizeOf(.macintosh), 500);
    expect(sizeOf(.windows), isNull);
    expect(sizeOf(.linux), isNull);
    expect(sizeOf(.linux, isWeb: true), 500);
  });

  test('the application can have another one everywhere', () {
    for (final system in OperatingSystem.values) {
      expect(sizeOf(system, size: 20), 20);
    }
  });

  test('there is none when nobody listens', () {
    for (final isWeb in [true, false]) {
      expect(
        sizeOf(.macintosh, support: .disabled, size: 20, isWeb: isWeb),
        isNull,
      );
    }
  });
}
