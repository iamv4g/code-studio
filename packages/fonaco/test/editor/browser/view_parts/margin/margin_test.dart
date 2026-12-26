@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/margin/margin.dart';

import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  late Margin margin;
  void create(
    Map<String, String> colors, {
    EditorOptions? options,
    double pixelRatio = 2,
  }) {
    final ownEditor = editor = TestEditor(
      'a',
      options: options,
      pixelRatio: pixelRatio,
      hasOnlyLines: true,
    );
    editor.context.theme.value = DefaultColorTheme(
      colorRegistry,
      .dark,
      colors,
    );
    final ownMargin = margin = Margin(editor.context);
    addTearDown(() {
      ownMargin.dispose();
      ownEditor.dispose();
    });
  }

  int contentLeft() =>
      editor.configuration.options.get(.layoutInfo).contentLeft;

  group('Margin', () {
    test('has a color of its own beside the text', () async {
      create(const {'editorGutter.background': '#ff0000'});
      final picture = await editor.drawPart(margin);
      final all = Rect.fromLTWH(
        0,
        0,
        picture.width.toDouble(),
        picture.height.toDouble(),
      );
      expect(
        picture.inkIn(all),
        Rect.fromLTWH(0, 0, contentLeft().toDouble(), all.height),
      );
      expect(picture.colorAt(0, 0), const Color(0xFFFF0000));
    });

    test('paints nothing if it has the color of the editor', () async {
      Future<bool> isPainted(Map<String, String> colors) async {
        create(colors);
        return !(await editor.drawPart(margin)).isRowEmpty(12);
      }

      expect(await isPainted(const {}), isFalse);
      const editorColor = 'editor.background';
      const ownColor = 'editorGutter.background';
      expect(
        await isPainted(const {editorColor: '#102030', ownColor: '#102030'}),
        isFalse,
      );
      expect(
        await isPainted(const {editorColor: '#102030', ownColor: '#102031'}),
        isTrue,
      );
      // It lies on that of the editor, through which something shines.
      expect(
        await isPainted(const {
          editorColor: '#10203080',
          ownColor: '#10203080',
        }),
        isTrue,
      );
    });

    test('ends at a whole pixel of the screen', () async {
      for (final pixelRatio in const [1.25, 1.5, 1.75]) {
        for (final width in const [10, 11, 12, 13]) {
          create(
            const {'editorGutter.background': '#ff0000'},
            options: EditorOptions(lineDecorationsWidth: .pixels(width)),
            pixelRatio: pixelRatio,
          );
          final picture = await editor.drawPart(margin, scale: pixelRatio);
          expect(
            {for (var x = 0; x < picture.width; x++) picture.colorAt(x, 20)},
            {const Color(0xFFFF0000), const Color(0x00000000)},
            reason: '$pixelRatio $width',
          );
        }
      }
    });

    test('changes only with the theme and the settings', () {
      create(const {});
      bool hasChanged() {
        final result = margin.shouldRender;
        margin.onDidRender();
        return result;
      }

      hasChanged();
      editor.layout.setScrollPosition(.immediate, scrollTop: 1);
      editor.viewModel.hasFocus = true;
      expect(hasChanged(), isFalse);
      editor.changeTheme(.light);
      expect(hasChanged(), isTrue);
      editor.configuration.updateOptions(EditorOptions(lineNumbers: .off));
      expect(hasChanged(), isTrue);
    });
  });
}
