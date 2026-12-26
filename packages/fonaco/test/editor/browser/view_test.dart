@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_editor.dart';
import '../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  tearDown(() => editor.dispose());

  TestEditor create(String text, {EditorOptions? options}) =>
      editor = TestEditor(
        text,
        options: (options ?? EditorOptions()).updatedWith(
          EditorOptions(minimap: const EditorMinimapOptions(enabled: false)),
        ),
      );

  group('EditorView', () {
    test('asks for a picture only when something changes', () {
      create('a\nb');
      var count = 0;
      editor.view.onNeedsRender = () => count++;
      editor.view.render();
      // What it changes itself is in the same picture.
      expect(count, 0);
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x'),
      ]);
      expect(count, greaterThan(0));
    });

    test('does not go on for ever when each picture changes something', () {
      create(List.filled(200, 'x').join('\n'));
      editor.view.render();
      var paints = 0;
      editor.view.scrollLayer.addListener(() {
        if (++paints < 10) {
          editor.layout.setScrollPosition(.immediate, scrollTop: paints * 24);
        }
      });
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      editor.view.render();
      expect(paints, 3);
    });

    test('takes the colors of another theme', () async {
      create('');
      final dark = (await editor.draw()).colorAt(200, 100);
      editor.changeTheme(.light);
      final light = (await editor.draw()).colorAt(200, 100);
      expect(light.computeLuminance(), greaterThan(dark.computeLuminance()));
    });
  });
}
