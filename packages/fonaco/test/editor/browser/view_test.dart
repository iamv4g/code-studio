@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view.dart';

import '../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../support/test_editor.dart';
import '../../support/test_font.dart';

class _BrokenTheme() extends DefaultColorTheme {
  this : super(colorRegistry);

  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      throw StateError('No colors');
}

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

  int contentLeft() =>
      editor.configuration.options.get(.layoutInfo).contentLeft;

  group('EditorView', () {
    test('draws the text beside the margin, on its background', () async {
      create('x');
      final picture = await editor.draw();
      final Rgba(:r, :g, :b) = editor.context.theme
          .getColor(kEditorBackground)!
          .rgba;
      final background = Color.fromRGBO(r, g, b, 1);
      expect(picture.colorAt(0, 100), background);
      expect(picture.colorAt(399, 239), background);
      final columns = [
        for (var x = 0; x < 380; x++)
          if ([for (var y = 0; y < 24; y++) picture.colorAt(x, y)]
              .any((color) => color != background))
            x,
      ];
      expect(columns.first, greaterThanOrEqualTo(contentLeft()));
      expect(columns.last, lessThan(contentLeft() + 12));
    });

    test('draws nothing of the text over the margin', () async {
      create('x' * 100);
      editor.view.render();
      editor.layout.setScrollPosition(.immediate, scrollLeft: 100);
      final picture = await editor.draw();
      final background = picture.colorAt(0, 100);
      for (var x = 0; x < contentLeft(); x++) {
        expect(picture.colorAt(x, 12), background);
      }
    });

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
      editor.view.render();

      // A cursor that moves concerns no part yet.
      count = 0;
      editor.viewModel.setSelections('test', const [Selection(2, 1, 2, 1)]);
      expect(count, 0);
      editor.changeTheme(.light);
      expect(count, 1);
    });

    test('is laid out anew when its font comes late', () async {
      create('abc', options: EditorOptions(fontFamily: 'Later'));
      final before = editor.view.getLineWidth(1)!;
      expect(before, isNot(closeTo(36, 1e-3)));
      final squares = await editor.draw();
      var count = 0;
      editor.view.onNeedsRender = () => count++;

      await loadTestFont('Later');
      await Future<void>.delayed(Duration.zero);
      expect(count, greaterThan(0));
      expect(editor.view.getLineWidth(1), closeTo(36, 1e-3));
      final letters = await editor.draw();
      create('abc');
      final expected = await editor.draw();
      bool isSame(TestPicture a, TestPicture b) => [
        for (var x = 0; x < 380; x++)
          for (var y = 0; y < 24; y++) a.colorAt(x, y) == b.colorAt(x, y),
      ].every((it) => it);
      expect(isSame(letters, expected), isTrue);
      expect(isSame(squares, expected), isFalse);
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

    test('scrolls to a place in one picture', () {
      create(List.filled(200, 'x' * 100).join('\n'));
      editor.view.render();
      var paints = 0;
      editor.view.scrollLayer.addListener(() => paints++);
      editor.viewModel.revealRange('keyboard', const Range(150, 90, 150, 90));
      editor.view.render();
      expect(editor.layout.currentScrollTop, greaterThan(140 * 24 - 240));
      expect(editor.layout.currentScrollLeft, greaterThan(500));
      expect(editor.view.scrollbar.shouldRender, isFalse);
      expect(paints, greaterThan(0));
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

    test('draws the text as high as its lines are', () async {
      create('x');
      final picture = await editor.draw();
      final background = picture.colorAt(0, 100);
      final left = contentLeft();
      final rows = [
        for (var y = 0; y < 24; y++)
          if ([for (var x = left; x < left + 12; x++) picture.colorAt(x, y)]
              .any((color) => color != background))
            y,
      ];
      final alone = TestEditor('x', hasOnlyLines: true);
      addTearDown(alone.dispose);
      final ink = (await alone.draw()).inkIn(const .fromLTWH(0, 0, 12, 24))!;
      expect((rows.first, rows.last + 1), (ink.top, ink.bottom));
    });

    test('takes the colors of another theme', () async {
      create('');
      final dark = (await editor.draw()).colorAt(200, 100);
      editor.changeTheme(.light);
      final light = (await editor.draw()).colorAt(200, 100);
      expect(light.computeLuminance(), greaterThan(dark.computeLuminance()));
    });

    test('fills the room of the text with it, and nothing else', () async {
      create(List.filled(30, 'x' * 100).join('\n'));
      editor.configuration.updateOptions(
        EditorOptions.fromJson({
          'lineNumbers': 'off',
          'minimap': {'enabled': false},
          'scrollbar': {'vertical': 'hidden', 'horizontal': 'hidden'},
        }),
      );
      final EditorLayoutInfo(:contentLeft, :contentWidth, :height) = editor
          .configuration
          .options
          .get(.layoutInfo);
      final picture = await editor.draw();
      final background = picture.colorAt(0, 0);
      // The first and the last column and row of the picture with text
      var (left, top, right, bottom) = (picture.width, picture.height, 0, 0);
      for (var y = 0; y < picture.height; y++) {
        for (var x = 0; x < picture.width; x++) {
          if (picture.colorAt(x, y) != background) {
            left = math.min(left, x);
            top = math.min(top, y);
            right = math.max(right, x);
            bottom = math.max(bottom, y);
          }
        }
      }
      // A character is 12 wide, a line 24 high.
      expect(left, inInclusiveRange(contentLeft, contentLeft + 12));
      expect(top, inInclusiveRange(0, 24));
      expect(
        right,
        inInclusiveRange(
          contentLeft + contentWidth - 12,
          contentLeft + contentWidth - 1,
        ),
      );
      expect(bottom, inInclusiveRange(height - 24, height - 1));
    });

    test('reports what fails besides the lines, and tries it again', () {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      create('abc');
      editor.view.render();
      editor.setTheme(_BrokenTheme());
      errors.clear();
      expect(editor.view.render(), isFalse);
      expect(errors, hasLength(1));
      expect(editor.view.needsRender, isTrue);
      editor.changeTheme(.dark);
      expect(editor.view.render(), isFalse);
      expect(errors, hasLength(1));
      expect(editor.view.needsRender, isFalse);
    });

    test('leaves a frame to the one that is being prepared', () {
      final inner = <bool>[];
      editor = TestEditor(
        'abc',
        styleOfDecoration: (_) {
          inner.add(editor.view.render());
          return null;
        },
      );
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 3),
          options: ModelDecorationOptions(
            description: 'test',
            inlineClassName: 'other',
          ),
        ),
      ]);
      expect(editor.view.render(), isFalse);
      expect(inner, [false]);
      expect(editor.view.needsRender, isFalse);
    });

    test('knows where a place of the text is', () {
      create('abc\n${'x' * 80}', options: EditorOptions(wordWrap: .on));
      expect(editor.view.getOffsetForColumn(const Position(1, 3)), 24);
      // At once, also after a change.
      editor.model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'yy'),
      ]);
      expect(editor.view.getOffsetForColumn(const Position(1, 5)), 48);
      expect(editor.view.getLineWidth(1), 60);
      // The last part of a wrapped line.
      final width = editor.view.getLineWidth(2)!;
      expect(width, lessThan(80 * 12));
      expect(width, greaterThan(0));
    });

    test('knows nothing of a place that is not in view', () {
      create(List.filled(100, 'x').join('\n'));
      expect(editor.view.getOffsetForColumn(const Position(90, 1)), isNull);
      expect(editor.view.getLineWidth(90), isNull);
    });
  });
}
