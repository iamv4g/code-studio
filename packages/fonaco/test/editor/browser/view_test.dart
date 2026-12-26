@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view.dart';

import '../../support/test_editor.dart';
import '../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  var isDisposed = false;
  tearDown(() {
    editor.dispose(hasView: !isDisposed);
    isDisposed = false;
  });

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
      expect(count, 0);
      editor.changeTheme(.light);
      expect(count, 1);
    });

    test('goes on to show the same lines when they are wrapped', () {
      create(List.filled(200, 'x' * 100).join('\n'));
      editor.layout.setScrollPosition(.immediate, scrollTop: 50 * 24);
      editor.view.render();
      editor.configuration.updateOptions(EditorOptions(wordWrap: .on));
      final top = editor.viewModel.coordinatesConverter
          .convertViewPositionToModelPosition(
            Position(editor.layout.currentScrollTop ~/ 24 + 1, 1),
          );
      expect(top, const Position(51, 1));
    });

    test('hears of nothing and asks for nothing after its end', () {
      create(List.filled(200, 'x').join('\n'));
      final EditorView(:scrollbar, :textLayer, :scrollLayer, :wheel) =
          editor.view;
      editor.view.render();
      wheel.release(const Offset(0, 1000));
      expect(editor.isWaitingForFrame, isTrue);
      editor.view.dispose();
      isDisposed = true;
      expect(editor.isWaitingForFrame, isFalse);
      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(scrollbar.shouldRender, isFalse);
      for (final layer in [textLayer, scrollLayer]) {
        expect(() => layer.addListener(() {}), throwsA(isA<Error>()));
      }
    });

    test('asks for no frame before it is shown', () {
      editor = TestEditor(List.filled(200, 'x').join('\n'), isShown: false);
      expect(editor.view.isShown, isFalse);
      editor.view.render();
      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      editor.view.render();
      expect(editor.isWaitingForFrame, isFalse);
    });

    test('asks for no frame while it is not shown', () {
      create(List.filled(200, 'x').join('\n'));
      editor.view.render();
      editor.nextFrame(1000);
      editor.nextFrame(1000);
      expect(editor.isWaitingForFrame, isFalse);
      editor.view.wheel.release(const Offset(0, 1000));
      editor.nextFrame();
      expect(editor.view.scrollbar.contains(const Offset(390, 100)), isTrue);

      editor.view.isShown = false;
      expect(editor.view.wheel.isGoingOn, isFalse);
      expect(editor.isWaitingForFrame, isFalse);
      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      editor.view.render();
      expect(editor.isWaitingForFrame, isFalse);

      // The scrollbars go on where they are by now.
      editor.view.isShown = true;
      expect(editor.isWaitingForFrame, isTrue);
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
      var count = 0;
      editor.view.onNeedsRender = () => count++;
      editor.view.render();
      expect((paints, count), (3, 0));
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
