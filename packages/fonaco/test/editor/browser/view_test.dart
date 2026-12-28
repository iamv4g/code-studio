@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/view/view_part.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';
import 'package:fonaco/src/editor/browser/view_parts/line_numbers/line_numbers.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import '../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../support/test_editor.dart';
import '../../support/test_font.dart';
import '../../support/text_canvas.dart';

class _BrokenTheme() extends DefaultColorTheme {
  this : super(colorRegistry);

  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      throw StateError('No colors');
}

/// A theme that lacks something on demand.
class _FragileTheme() extends DefaultColorTheme {
  this : super(colorRegistry);

  /// Only a color that is computed from another one needs the type.
  bool hasType = true;
  bool hasShadow = true;
  bool hasSelection = true;
  bool hasCursor = true;

  @override
  EditorColorScheme get type => hasType ? super.type : throw 'No type';

  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      switch (color) {
        kScrollbarShadow when !hasShadow => throw 'No shadow',
        kEditorInactiveSelection when !hasSelection => throw 'No selection',
        kEditorCursorForeground when !hasCursor => throw 'No cursor',
        _ => _colors[color.id] ??= super.getColor(color),
      };
  final Map<String, EditorColor?> _colors = {};
}

/// A part that only says how wide its lines are.
class _LinePart(super.context) extends ViewPart {
  double widthOf(num width) => snapLine(width);

  @override
  void paint(Canvas canvas, Size size) {}
}

/// Keeps the rectangles that are painted.
class _RectCanvas() extends TextCanvas {
  final List<Rect> rects = [];

  @override
  void drawRect(Rect rect, Paint paint) => rects.add(rect);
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

  test('ViewPart has lines of whole pixels of the screen', () {
    for (final (ratio, width, pixels) in const [
      (1.0, 0, 1),
      (1.0, 1, 1),
      (1.0, 3, 3),
      (1.5, 1, 1),
      (1.5, 3, 4),
      (1.75, 1, 1),
      (1.75, 2, 3),
      (2.0, 1, 2),
      (0.5, 1, 1),
    ]) {
      final own = TestEditor('', pixelRatio: ratio);
      final part = _LinePart(own.context);
      expect(part.widthOf(width), pixels / ratio, reason: '$width at $ratio');
      part.dispose();
      own.dispose();
    }
    create('');
  });

  group('EditorView', () {
    test('draws the text beside the margin, on its background', () async {
      create(
        'x',
        options: EditorOptions(renderLineHighlight: .none, lineNumbers: .off),
      );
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

    test('has no seam at the margin when something shines through', () async {
      editor = TestEditor(
        '',
        width: 800,
        options: EditorOptions(
          renderLineHighlight: .none,
          overviewRulerLanes: 0,
        ),
      );
      expect(
        editor.configuration.options.get(.layoutInfo).minimap.minimapWidth,
        greaterThan(0),
      );
      editor.setTheme(
        DefaultColorTheme(colorRegistry, .dark, const {
          'editor.background': '#10203080',
        }),
      );
      final picture = await editor.draw();
      final color = picture.colorAt(contentLeft(), 100);
      for (final y in [0, 100, 239]) {
        for (final x in [contentLeft() - 1, contentLeft(), 799]) {
          // The last is below the minimap.
          expect(picture.colorAt(x, y), color, reason: '$x, $y');
        }
      }
      // Twice the color that lets half of it through
      expect(color.a, closeTo(0.75, 0.01));
    });

    test('paints its background once when nothing shines through', () {
      create('', options: EditorOptions(renderLineHighlight: .none));
      List<Rect> painted() {
        editor.view.render();
        final canvas = _RectCanvas();
        editor.view.backgroundLayer.paint(canvas, editor.size);
        return canvas.rects;
      }

      expect(painted(), [Offset.zero & editor.size]);
      editor.setTheme(
        DefaultColorTheme(colorRegistry, .dark, const {
          'editor.background': '#102030fe',
        }),
      );
      expect(painted(), hasLength(2));
    });

    test('draws nothing of the text over the margin', () async {
      create('x' * 100, options: EditorOptions(lineNumbers: .off));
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

      // The line of the cursor is highlighted, not its column.
      count = 0;
      editor.viewModel.setSelections('test', const [Selection(1, 2, 1, 2)]);
      expect(count, 0);
      editor.viewModel.setSelections('test', const [Selection(2, 1, 2, 1)]);
      expect(count, 1);
      editor.view.render();
      count = 0;
      editor.changeTheme(.light);
      expect(count, 1);
    });

    test('has new numbers when another font has the same widths', () async {
      create('abc');
      editor.view.render();
      final LineNumbersOverlay(:texts) = editor.view.lineNumbers;
      await loadTestFont('Somewhere else');
      await Future<void>.delayed(Duration.zero);
      editor.view.render();
      final after = editor.view.lineNumbers.texts;
      expect(after.values, texts.values);
      expect(after.keys.single, isNot(texts.keys.single));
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

    test('leaves the zones of the editor where they are', () {
      create('one\ntwo');
      editor.view.zones.changeZones(
        (change) => change.add(ViewZone(afterLineNumber: 1)),
      );
      final whitespaces = editor.layout.whitespaces;
      expect(whitespaces, hasLength(1));
      editor.view
        ..render()
        ..dispose();
      isDisposed = true;
      expect(editor.layout.whitespaces, whitespaces);
    });

    test('hears of nothing and asks for nothing after its end', () {
      create(List.filled(200, 'x').join('\n'));
      final EditorView(:scrollbar, :layers, :wheel, :mouseStyle) = editor.view;
      editor.view.render();
      final numbers = textsOf(editor.view.lineNumbers.texts).keys.toList();
      expect(numbers, isNotEmpty);
      wheel.release(const Offset(0, 1000));
      expect(editor.isWaitingForFrame, isTrue);
      editor.view.dispose();
      isDisposed = true;
      expect(editor.isWaitingForFrame, isFalse);
      expect([
        for (final number in numbers) number.debugDisposed,
      ], everyElement(isTrue));
      editor.layout.setScrollPosition(.immediate, scrollTop: 100);
      expect(scrollbar.shouldRender, isFalse);
      for (final listenable in [...layers, mouseStyle]) {
        expect(() => listenable.addListener(() {}), throwsA(isA<Error>()));
      }
    });

    test('ends a drag that scrolls', () {
      create(List.filled(200, 'x').join('\n'));
      editor.view.render();
      final mouse = editor.view.mouse!
        ..onMouseDown(const MouseInput(x: 200, y: 50, button: .left))
        ..onMouseMove(const MouseInput(x: 200, y: 300, button: .left));
      editor.nextFrame();
      expect(editor.isWaitingForFrame, isTrue);
      editor.view.dispose();
      isDisposed = true;
      expect(mouse.isActive, isFalse);
      expect(editor.isWaitingForFrame, isFalse);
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
      create('x', options: EditorOptions(renderLineHighlight: .none));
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

    test('draws nothing of the margin over the text', () async {
      create(
        '',
        options: EditorOptions(
          renderLineHighlight: .none,
          lineNumbers: .custom((_) => 'x' * 30),
        ),
      );
      final picture = await editor.draw();
      final background = picture.colorAt(0, 100);
      bool isEmpty(int from, int to) => ![
        for (var x = from; x < to; x++)
          for (var y = 0; y < 24; y++) picture.colorAt(x, y) == background,
      ].contains(false);
      final left = contentLeft();
      expect(isEmpty(left - 12, left), isFalse);
      expect(isEmpty(left, left + 100), isTrue);
    });

    test(
      'has the numbers above the line of the cursor and the margin',
      () async {
        create('8\n8', options: EditorOptions(renderLineHighlight: .all));
        editor.setTheme(
          DefaultColorTheme(colorRegistry, .dark, const {
            'editorGutter.background': '#0000ff',
            'editor.inactiveLineHighlightBackground': '#00ff00',
            'editorLineNumber.foreground': '#ffffff',
            'editorLineNumber.activeForeground': '#ffff00',
          }),
        );
        editor.view.render();
        final picture = await editor.drawLayer(editor.view.marginLayer);
        Set<Color> colorsIn(int from, int to) => {
          for (var y = from; y < to; y++)
            for (var x = 0; x < contentLeft(); x++) picture.colorAt(x, y),
        };
        expect(
          colorsIn(3, 21),
          containsAll(const [Color(0xFF00FF00), Color(0xFFFFFF00)]),
        );
        expect(
          colorsIn(24, 48),
          containsAll(const [Color(0xFF0000FF), Color(0xFFFFFFFF)]),
        );
        // Up to the edges
        final bottom = editor.size.height.toInt() - 1;
        for (final x in [0, contentLeft() - 1]) {
          for (final y in [0, bottom]) {
            expect(picture.colorAt(x, y).a, 1, reason: '$x $y');
          }
        }
      },
    );

    test('puts a number where its line is', () async {
      create('a\nb', options: EditorOptions(renderLineHighlight: .none));
      Future<List<int>> rows() async {
        editor.view.render();
        final picture = await editor.drawLayer(editor.view.marginLayer);
        return [
          for (var y = 24; y < 100; y++)
            if (!picture.isRowEmpty(y)) y,
        ];
      }

      final before = await rows();
      var paints = 0;
      editor.view.marginLayer.addListener(() => paints++);
      // No event says that the line is higher now.
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(description: 'test', lineHeight: 2),
        ),
      ]);
      final after = await rows();
      expect(paints, 1);
      expect(after.last, before.last + 24);
    });

    test('puts what is behind a line where that is', () async {
      create('a\nb', options: EditorOptions(scrollBeyondLastLine: false));
      editor.viewModel.setSelections('test', const [Selection(2, 1, 2, 1)]);
      final before = await editor.draw();
      final color = before.colorAt(300, 24);
      var paints = 0;
      editor.view.backgroundLayer.addListener(() => paints++);
      expect(before.colorAt(300, 48), isNot(color));
      // The text is less high than the editor, so that nothing scrolls.
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 1, 2, 1),
          options: ModelDecorationOptions(description: 'test', lineHeight: 2),
        ),
      ]);
      final after = await editor.draw();
      expect(after.colorAt(300, 71), color);
      expect(paints, 1);
      // A line can also get another place alone, or another height.
      for (final (lineNumber, lineHeight) in const [(1, 1.5), (2, 1.5)]) {
        editor.model.deltaDecorations([], [
          ModelDeltaDecoration(
            range: Range(lineNumber, 1, lineNumber, 1),
            options: ModelDecorationOptions(
              description: 'test',
              lineHeight: lineHeight,
            ),
          ),
        ]);
      }
      editor.view.render();
      expect(paints, 2);
      editor.view.render();
      expect(paints, 2);
    });

    group('has everything where the lines are after', () {
      /// Most by two lines, so that other lines stand where some stood before.
      final changes = <String, void Function(TestEditor)>{
        'a line above the view gets higher': (editor) =>
            editor.model.deltaDecorations([], [
              ModelDeltaDecoration(
                range: const Range(2, 1, 2, 1),
                options: ModelDecorationOptions(
                  description: 'test',
                  lineHeight: 3,
                ),
              ),
            ]),
        // So that the same lines stay in view
        'a line above the view gets a little higher': (editor) =>
            editor.model.deltaDecorations([], [
              ModelDeltaDecoration(
                range: const Range(2, 1, 2, 1),
                options: ModelDecorationOptions(
                  description: 'test',
                  lineHeight: 1.125,
                ),
              ),
            ]),
        'a zone comes above the view': (editor) =>
            editor.viewModel.changeWhitespace(
              (accessor) => accessor.insertWhitespace(
                2,
                ordinal: 0,
                height: 48,
                minWidth: 0,
              ),
            ),
        'all lines get another height': (editor) =>
            editor.configuration.updateOptions(EditorOptions(lineHeight: 20)),
      };
      for (final MapEntry(key: name, value: change) in changes.entries) {
        // A selection has all that is behind the text painted again.
        for (final hasSelection in const [false, true]) {
          test(
            '$name, ${hasSelection ? 'with' : 'without'} selection',
            () async {
              TestEditor create() {
                final result = TestEditor(
                  [for (var i = 1; i <= 60; i++) ' ab $i'].join('\n'),
                  options: EditorOptions(
                    cursorBlinking: .solid,
                    renderWhitespace: .all,
                    renderLineHighlight: .all,
                  ),
                  boxStyleOfDecoration: (_) =>
                      const DecorationStyle(background: Color(0xFFFF0000)),
                );
                result.viewModel
                  ..hasFocus = true
                  ..setSelections('test', [
                    Selection(14, 2, 14, hasSelection ? 4 : 2),
                    const Selection(16, 3, 16, 3),
                  ]);
                result.model.deltaDecorations([], [
                  for (final lineNumber in const [15, 17])
                    ModelDeltaDecoration(
                      range: Range(lineNumber, 2, lineNumber, 4),
                      options: ModelDecorationOptions(
                        description: 'test',
                        className: 'decorated',
                      ),
                    ),
                ]);
                return result;
              }

              /// All but the scrollbars, which come and go with time, and the blocks, of
              /// which there are none.
              List<EditorLayer> layersOf(TestEditor editor) => [
                for (final layer in editor.view.layers)
                  if (layer != editor.view.scrollLayer &&
                      layer != editor.view.blockLayer)
                    layer,
              ];
              List<Color> colorsOf(TestPicture picture) => [
                for (var y = 0; y < picture.height; y++)
                  for (var x = 0; x < picture.width; x++) picture.colorAt(x, y),
              ];

              final own = editor = create();
              own.layout.setScrollPosition(.immediate, scrollTop: 250);
              own.view.render();
              // As on the screen, a picture stays until its layer asks for another.
              final shown = <EditorLayer, TestPicture?>{
                for (final layer in layersOf(own))
                  layer: await own.drawLayer(layer),
              };
              for (final layer in shown.keys) {
                layer.addListener(() => shown[layer] = null);
              }
              final before = [
                for (final picture in shown.values) colorsOf(picture!),
              ];
              change(own);
              own.view.render();

              // This one has it all from the start.
              final fresh = create();
              addTearDown(fresh.dispose);
              change(fresh);
              fresh.layout.setScrollPosition(
                .immediate,
                scrollTop: own.layout.currentScrollTop.toDouble(),
              );
              fresh.view.render();
              for (final (i, layer) in layersOf(fresh).indexed) {
                final MapEntry(key: ownLayer, value: picture) = shown.entries
                    .elementAt(i);
                final now = colorsOf(picture ?? await own.drawLayer(ownLayer));
                // The marks can stay where they are in so small a ruler.
                if (layer != fresh.view.overviewRulerLayer) {
                  expect(
                    listEquals(now, before[i]),
                    isFalse,
                    reason: 'layer $i has not changed',
                  );
                }
                expect(
                  listEquals(now, colorsOf(await fresh.drawLayer(layer))),
                  isTrue,
                  reason: 'layer $i differs',
                );
              }
            },
          );
        }
      }
    });

    test('looks the same behind a very high zone', () async {
      editor =
          TestEditor(
              List.filled(60, 'ab').join('\n'),
              options: EditorOptions(cursorBlinking: .solid),
            )
            ..viewModel.hasFocus = true
            ..viewModel.setSelections('test', const [
              Selection(14, 2, 14, 2),
              Selection(16, 1, 16, 3),
            ]);
      editor.layout.setScrollPosition(.immediate, scrollTop: 250);

      /// The colors of all but the scrollbars and the marks, which are where the lines
      /// are in the whole text.
      Future<List<List<Color>>> draw() async {
        editor.view.render();
        final result = <List<Color>>[];
        final EditorView(:layers, :scrollLayer, :overviewRulerLayer) =
            editor.view;
        for (final layer in layers) {
          if (layer != scrollLayer && layer != overviewRulerLayer) {
            final picture = await editor.drawLayer(layer);
            result.add([
              for (var y = 0; y < picture.height; y++)
                for (var x = 0; x < picture.width; x++) picture.colorAt(x, y),
            ]);
          }
        }
        return result;
      }

      final before = await draw();
      final linesBefore = editor.layout.getLinesViewportData();
      // So high that the places of the lines are counted from another one, but are
      // the same numbers.
      final lineHeight = editor.layout.getLineHeightForLineNumber(1);
      final height = 500000 ~/ lineHeight * lineHeight;
      editor.viewModel.changeWhitespace(
        (accessor) => accessor.insertWhitespace(
          2,
          ordinal: 0,
          height: height,
          minWidth: 0,
        ),
      );
      editor.layout.setScrollPosition(.immediate, scrollTop: height + 250);
      final after = await draw();
      final lines = editor.layout.getLinesViewportData();
      expect(lines.startLineNumber, linesBefore.startLineNumber);
      expect(lines.relativeVerticalOffset, linesBefore.relativeVerticalOffset);
      expect(lines.bigNumbersDelta, isNot(linesBefore.bigNumbersDelta));
      for (final (i, colors) in after.indexed) {
        expect(listEquals(colors, before[i]), isTrue, reason: 'layer $i');
      }
    });

    group('makes no more than has changed', () {
      const lineCount = 10;

      /// Of what is behind the text, of the margin, the text, the cursors, the
      /// ruler, the scrollbars and the blocks.
      late List<int> paints;
      setUp(() => paints = [0, 0, 0, 0, 0, 0, 0]);

      void createText({EditorOptions? options}) {
        create(List.filled(100, 'ab cd').join('\n'), options: options);
        editor.view.render();
        for (final (i, layer) in editor.view.layers.indexed) {
          layer.addListener(() => paints[i]++);
        }
      }

      List<LineText?> texts() => [
        for (var i = 1; i <= 30; i++) editor.view.lines.getLineText(i),
      ];

      /// The lines that the next frame makes anew.
      List<int> madeLines() {
        final before = texts();
        editor.view.render();
        return [
          for (final (i, text) in texts().indexed)
            if (text != null && !before.contains(text)) i + 1,
        ];
      }

      test('for a letter', () {
        createText();
        editor.viewModel.setSelections('test', const [Selection(3, 2, 3, 2)]);
        editor.view.render();
        paints.fillRange(0, 7, 0);
        editor.viewModel.type('x', 'keyboard');
        expect(editor.model.getLineContent(3), 'axb cd');
        expect(madeLines(), [3]);
        expect(paints, [0, 0, 1, 0, 0, 0, 0]);
        expect(editor.view.needsRender, isFalse);
      });

      test('for a letter with the focus', () {
        createText();
        editor.viewModel.hasFocus = true;
        editor.viewModel.setSelections('test', const [Selection(3, 2, 3, 2)]);
        editor.view.render();
        paints.fillRange(0, 7, 0);
        editor.viewModel.type('x', 'keyboard');
        expect(madeLines(), [3]);
        expect(paints, [0, 0, 1, 1, 0, 0, 0]);
      });

      test('for a scroll by a line', () {
        createText();
        editor.layout.setScrollPosition(.immediate, scrollTop: 24);
        expect(madeLines(), [lineCount + 1]);
        expect(paints, [1, 1, 1, 0, 0, 1, 0]);
        // The margin stays when the text goes to the side.
        editor.layout.setScrollPosition(.immediate, scrollLeft: 1);
        editor.view.render();
        expect(paints[1], 1);
      });

      test('for a selection', () {
        createText();
        editor.viewModel.setSelections('test', const [Selection(2, 1, 4, 3)]);
        expect(madeLines(), isEmpty);
        // The cursor has its mark at another place.
        expect(paints, [1, 1, 0, 0, 1, 0, 0]);
        // The cursor alone, without its line
        editor.viewModel.setSelections('test', const [Selection(4, 3, 4, 3)]);
        editor.view.render();
        editor.viewModel.setSelections('test', const [Selection(4, 4, 4, 4)]);
        expect(madeLines(), isEmpty);
        expect(paints, [2, 1, 0, 0, 1, 0, 0]);
      });

      test('for a selection with its white space', () {
        createText(
          options: EditorOptions(
            renderWhitespace: .selection,
            experimentalWhitespaceRendering: .off,
          ),
        );
        editor.viewModel.setSelections('test', const [Selection(2, 1, 4, 5)]);
        expect(madeLines(), [2, 3, 4]);
        editor.viewModel.setSelections('test', const [Selection(2, 1, 5, 5)]);
        expect(madeLines(), [4, 5]);
        expect(paints, [2, 2, 2, 0, 2, 0, 0]);
      });

      test('for a selection with a color of its own for the text', () {
        createText();
        editor.changeTheme(
          .highContrastDark,
          colors: const {'editor.selectionForeground': '#ff0000'},
        );
        editor.view.render();
        paints.fillRange(0, 7, 0);
        editor.viewModel.setSelections('test', const [Selection(2, 1, 4, 5)]);
        expect(madeLines(), [2, 3, 4]);
        expect(paints, [1, 1, 1, 0, 1, 0, 0]);
      });

      test('at rest', () {
        createText();
        editor.viewModel.hasFocus = true;
        editor.view.render();
        paints.fillRange(0, 7, 0);
        expect(editor.isWaitingForFrame, isFalse);
        expect(editor.view.needsRender, isFalse);
        expect(editor.view.render(), isFalse);
        expect(paints, [0, 0, 0, 0, 0, 0, 0]);
      });
    });

    test('asks the lines again when the font comes late', () async {
      create(
        'abc',
        options: EditorOptions(
          fontFamily: 'Later than that',
          roundedSelection: false,
        ),
      );
      editor.changeTheme(
        .dark,
        colors: const {'editor.inactiveSelectionBackground': '#ff0000'},
      );
      editor.viewModel.setSelections('test', const [Selection(1, 1, 1, 4)]);
      Future<int> width() async {
        final picture = await editor.draw();
        return [
          for (var x = 0; x < 380; x++)
            if (picture.colorAt(x, 0) == const Color(0xFFFF0000)) x,
        ].length;
      }

      expect(await width(), greaterThan(40));
      final number = editor.view.lineNumbers.texts.keys.single;
      await loadTestFont('Later than that');
      await Future<void>.delayed(Duration.zero);
      expect(await width(), 36);
      expect(editor.view.lineNumbers.texts.keys.single, isNot(number));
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
      // A mouse that moves does not report the same again.
      editor.view
        ..getTargetAt(const Offset(100, 5))
        ..getTargetAt(const Offset(110, 5));
      expect(errors, hasLength(1));
      editor.changeTheme(.dark);
      expect(editor.view.render(), isFalse);
      expect(errors, hasLength(1));
      expect(editor.view.needsRender, isFalse);

      // After a change a question is enough.
      editor.setTheme(_BrokenTheme());
      editor.view.render();
      editor.changeTheme(.dark);
      editor.view.getTargetAt(const Offset(100, 5));
      expect(editor.view.needsRender, isFalse);
    });

    group('shows the other parts', () {
      final errors = <Object>[];
      late _FragileTheme theme;
      setUp(() {
        final previous = errorHandler.unexpectedErrorHandler;
        errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
        addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
        errors.clear();
        create(
          List.filled(100, 'abc').join('\n'),
          // The ruler asks the theme too.
          options: EditorOptions(roundedSelection: true, overviewRulerLanes: 0),
        );
        editor.setTheme(theme = _FragileTheme());
        editor.viewModel.setSelections('test', const [Selection(1, 1, 3, 1)]);
      });

      /// The colors in the shadow at the top and in the selection.
      Future<(Color, Color)> look() async {
        final picture = await editor.draw();
        return (picture.colorAt(5, 0), picture.colorAt(contentLeft() + 5, 20));
      }

      test('when one cannot be prepared', () async {
        final (noShadow, selection) = await look();
        theme.hasType = false;
        editor.layout.setScrollPosition(.immediate, scrollTop: 1);
        expect(editor.view.render(), isFalse);
        expect(errors, hasLength(1));
        expect(editor.view.needsRender, isTrue);
        // A question about what is in view does not try it again.
        editor.view.getTargetAt(const Offset(100, 5));
        expect(errors, hasLength(1));
        final (shadow, nothing) = await look();
        expect(shadow, isNot(noShadow));
        expect(nothing, isNot(selection));
        // Tried again with each picture that something else asks for.
        expect(errors, hasLength(2));

        theme.hasType = true;
        expect(await look(), (shadow, selection));
        expect(errors, hasLength(2));
        expect(editor.view.needsRender, isFalse);
      });

      test('when one cannot be prepared, although nothing else moves', () {
        editor.view.render();
        var paints = 0;
        editor.view.backgroundLayer.addListener(() => paints++);
        theme.hasType = false;
        editor.viewModel.setSelections('test', const [Selection(1, 1, 3, 2)]);
        editor.view.render();
        expect(errors, hasLength(1));
        // What it had before is not to be seen.
        expect(paints, 1);
      });

      test('when the cursors cannot be prepared', () async {
        editor.configuration.updateOptions(
          EditorOptions(cursorBlinking: .solid),
        );
        editor.viewModel.hasFocus = true;
        // At the start of the third line
        Future<Color> cursor() async =>
            (await editor.draw()).colorAt(contentLeft(), 60);
        final before = await cursor();
        theme.hasCursor = false;
        editor.layout.setScrollPosition(.immediate, scrollTop: 1);
        expect(await cursor(), isNot(before));
        expect(errors, hasLength(1));
        final (shadow, selection) = await look();
        theme.hasCursor = true;
        errors.clear();
        expect(await cursor(), before);
        expect(await look(), (shadow, selection));
        expect(errors, isEmpty);
      });

      test('when one cannot be painted', () async {
        final (noShadow, selection) = await look();
        theme.hasShadow = false;
        editor.layout.setScrollPosition(.immediate, scrollTop: 1);
        expect(await look(), (noShadow, selection));
        expect(errors, hasLength(1));
        theme
          ..hasShadow = true
          ..hasSelection = false;
        final (shadow, nothing) = await look();
        expect(shadow, isNot(noShadow));
        expect(nothing, isNot(selection));
        expect(errors, hasLength(2));
      });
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

    test('says where the pointer is that of text', () {
      PointerPlace at(num left, double top) =>
          editor.view.getPointerPlaceAt(Offset(left.toDouble(), top));

      create('one\ntwo');
      final EditorLayoutInfo(:decorationsLeft, :lineNumbersLeft) =
          editor.view.layoutInfo;
      final contentLeft = editor.view.layoutInfo.contentLeft;
      expect(at(contentLeft, 5), PointerPlace.onText);
      // Also where no line is
      expect(at(contentLeft, 100), PointerPlace.onText);
      expect(at(contentLeft - 1, 5), PointerPlace.besideText);
      expect(at(contentLeft - 1, 100), PointerPlace.elsewhere);
      // The numbers have the first pixel, as for a click.
      expect(at(decorationsLeft + 1, 5), PointerPlace.besideText);
      expect(at(decorationsLeft, 5), PointerPlace.elsewhere);
      expect(at(lineNumbersLeft, 5), PointerPlace.elsewhere);

      editor.dispose();
      create(
        'one\n' * 100,
        options: EditorOptions(
          scrollbar: const EditorScrollbarOptions(vertical: .visible),
        ),
      );
      expect(at(395, 5), PointerPlace.elsewhere);
      expect(at(395 - 50, 5), PointerPlace.onText);

      editor.dispose();
      editor = TestEditor('one', hasEditor: false);
      expect(at(200, 5), PointerPlace.elsewhere);
    });

    test('has the pointer of a click also where a minimap would be', () {
      editor = TestEditor(
        'one',
        options: EditorOptions(
          minimap: const EditorMinimapOptions(enabled: true, side: .left),
        ),
      );
      expect(editor.view.layoutInfo.glyphMarginLeft, greaterThan(10));
      const place = Offset(5, 5);
      expect(editor.view.getTargetAt(place), isA<EmptyTarget>());
      expect(editor.view.getPointerPlaceAt(place), PointerPlace.besideText);
    });

    group('knows what is at a place', () {
      /// At a place counted from the start of the text.
      MouseTarget targetAt(double left, double top) =>
          editor.view.getTargetAt(Offset(contentLeft() + left, top));

      Matcher isText(int line, int column) => isA<TextTarget>().having(
        (it) => it.position,
        'position',
        Position(line, column),
      );

      Matcher isEmptyAt(int line, int column, {bool isOutsideLines = false}) =>
          isA<EmptyTarget>()
              .having((it) => it.position, 'position', Position(line, column))
              .having((it) => it.isOutsideLines, 'outside', isOutsideLines);

      test('in the text, beside it and below it', () {
        create('abc\n\nx');
        expect(targetAt(13, 5), isText(1, 2));
        expect(targetAt(23, 5), isText(1, 3));
        expect(targetAt(100, 5), isEmptyAt(1, 4));
        expect(targetAt(5, 30), isEmptyAt(2, 1));
        expect(targetAt(5, 100), isEmptyAt(3, 2, isOutsideLines: true));
      });

      test('at once after a change', () {
        create('abc');
        editor.view.render();
        editor.model.applyEdits([
          const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\nyy'),
        ]);
        expect(targetAt(50, 30), isText(2, 5));
      });

      test('where the view has scrolled to', () {
        create(List.filled(100, 'x' * 100).join('\n'));
        editor.view.render();
        editor.layout.setScrollPosition(
          .immediate,
          scrollTop: 24 * 10 + 12,
          scrollLeft: 120,
        );
        expect(targetAt(1, 5), isText(11, 11));
        expect(targetAt(1, 13), isText(12, 11));
      });

      test('on the button behind a line that is too long', () {
        create('x' * 30, options: EditorOptions(stopRenderingLineAfter: 10));
        final target = targetAt(125, 5);
        expect(target, isText(1, 11));
        expect((target as TextTarget).range, const Range(1, 11, 1, 11));
      });

      test('in a line from right to left, which stands on the right', () {
        create(
          '\u05D0\u05D1\u05D2',
          // The text begins beside the ruler.
          options: EditorOptions(overviewRulerLanes: 0),
        );
        editor.model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 1),
            options: ModelDecorationOptions(
              description: 'test',
              textDirection: .rtl,
            ),
          ),
        ]);
        double leftOf(int column) =>
            editor.view.getOffsetForColumn(Position(1, column))!.toDouble();
        expect(leftOf(4), greaterThan(50));
        expect(leftOf(1), greaterThan(leftOf(4)));
        for (var column = 2; column <= 3; column++) {
          expect(targetAt(leftOf(column), 5), isText(1, column));
        }
        // At its left side it ends, and at the right side it begins.
        expect(targetAt(leftOf(4) - 5, 5), isEmptyAt(1, 4));
        expect(targetAt(leftOf(1) + 5, 5), isEmptyAt(1, 1));
      });

      test('on a cursor, if one is seen', () {
        /// Without the character that is there.
        Matcher isCursor(int line, int column) => allOf(
          isText(line, column),
          isA<TextTarget>().having((it) => it.range.isEmpty, 'isEmpty', isTrue),
        );
        create('abc\nxyz', options: EditorOptions(cursorStyle: .block));
        editor.viewModel.setSelections('test', const [Selection(1, 2, 1, 2)]);
        expect(targetAt(23, 5), isText(1, 3));
        expect(targetAt(23, 5), isNot(isCursor(1, 2)));

        // The whole of it, also where the place behind it is nearer.
        editor.viewModel.hasFocus = true;
        expect(targetAt(13, 5), isCursor(1, 2));
        expect(targetAt(23, 5), isCursor(1, 2));
        expect(targetAt(25, 5), isNot(isCursor(1, 2)));
        expect(targetAt(13, 30), isNot(isCursor(1, 2)));

        // At once after it has moved
        editor.viewModel.setSelections('test', const [Selection(2, 1, 2, 1)]);
        expect(targetAt(11, 30), isCursor(2, 1));

        editor.configuration.updateOptions(EditorOptions(cursorStyle: .line));
        expect(targetAt(1, 30), isCursor(2, 1));
        expect(targetAt(5, 30), isNot(isCursor(2, 1)));
        editor.viewModel.setSelections('test', const [Selection(2, 2, 2, 3)]);
        expect(targetAt(25, 30), isCursor(2, 3));
      });

      test('on a scrollbar and in the margin', () {
        create(
          List.filled(100, 'x').join('\n'),
          options: EditorOptions(
            scrollbar: const EditorScrollbarOptions(vertical: .visible),
          ),
        );
        final EditorEnvironment(:width) = editor.configuration.environment;
        expect(
          editor.view.getTargetAt(Offset(width - 3, 5)),
          isA<ScrollbarTarget>(),
        );
        expect(targetAt(-30, 30), isA<MarginTarget>());
      });

      test('without a frame or a new line for each move', () {
        create('abc\nxyz');
        editor.view.render();
        final text = editor.view.lines.getLineText(1);
        for (var x = 0.0; x < 390; x += 13) {
          editor.view.getTargetAt(Offset(x, x / 2));
        }
        expect(editor.isWaitingForFrame, isFalse);
        expect(editor.view.needsRender, isFalse);
        expect(editor.view.lines.getLineText(1), same(text));
      });
    });
  });
}
