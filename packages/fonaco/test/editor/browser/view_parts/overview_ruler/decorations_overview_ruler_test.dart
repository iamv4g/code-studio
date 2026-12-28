@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/view/rendering_context.dart';
import 'package:fonaco/src/editor/browser/view_parts/overview_ruler/decorations_overview_ruler.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kColors = {
  'editorOverviewRuler.border': '#00000000',
  'editorCursor.foreground': '#ff00ff',
  'editorMultiCursor.primary.foreground': '#ffff00',
  'editorMultiCursor.secondary.foreground': '#00ffff',
};

const _kRed = '#ff0000';
const _kBlue = '#0000ff';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  var paints = 0;

  /// An editor of 400 by 240 pixels, whose ruler has 14 of them at the right side. Its
  /// 100 lines are 2400 pixels high, so that ten of them are one in the ruler.
  void create({
    EditorOptions? options,
    Map<String, String>? colors,
    int lines = 100,
  }) {
    final own = editor = TestEditor(
      List.filled(lines, 'text').join('\n'),
      options: EditorOptions(
        minimap: const EditorMinimapOptions(enabled: false),
        scrollBeyondLastLine: false,
      ).updatedWith(options ?? EditorOptions()),
    );
    addTearDown(own.dispose);
    own.changeTheme(.dark, colors: {..._kColors, ...?colors});
    own.view
      ..render()
      ..overviewRulerLayer.addListener(() => paints++);
    own.context.theme.value = own.theme;
    paints = 0;
  }

  /// Marks the lines from [from] to [to].
  List<String> mark(
    int from,
    int to, {
    String color = _kRed,
    OverviewRulerLane position = .full,
    List<String> instead = const [],
    int column = 1,
  }) => editor.model.deltaDecorations(instead, [
    ModelDeltaDecoration(
      range: Range(from, column, to, column),
      options: ModelDecorationOptions(
        description: 'test',
        overviewRuler: ModelDecorationOverviewRulerOptions(
          color: FixedDecorationColor(.fromHex(color)),
          position: position,
        ),
      ),
    ),
  ]);

  /// How often the marks were painted since the last time, with the next frame.
  int countPaints() {
    editor.view.render();
    final result = paints;
    paints = 0;
    return result;
  }

  Future<TestPicture> draw() {
    editor.view.render();
    return editor.drawLayer(editor.view.overviewRulerLayer, scale: 2);
  }

  /// The colors in the middle of the ruler, each with the pixels of the screen from
  /// which and to which it goes. One that shines through has less of each part.
  Future<List<String>> read({int x = 786}) async {
    final picture = await draw();
    final result = <String>[];
    for (var y = 0, start = 0; y < picture.height; y++) {
      final color = picture.colorAt(x, y);
      if (y + 1 == picture.height || picture.colorAt(x, y + 1) != color) {
        if (color.a > 0) {
          result.add(
            '${color.toARGB32().toRadixString(16).padLeft(8, '0')} $start-${y + 1}',
          );
        }
        start = y + 1;
      }
    }
    return result;
  }

  group('The ruler', () {
    test('has the marks of the decorations and of the cursor', () async {
      create();
      mark(41, 60);
      mark(100, 100, color: _kBlue);
      expect(await read(), [
        'b2b200b2 0-4',
        'ffff0000 192-288',
        'ff0000ff 468-480',
      ]);
      // Nothing else is painted, and the border belongs to nobody here.
      final picture = await draw();
      expect(picture.inkIn(_kAll), const Rect.fromLTRB(773, 0, 800, 480));
    });

    test('has a mark for each cursor', () async {
      create(options: EditorOptions(multiCursorModifier: .alt));
      editor.editor.setSelections(const [
        Selection(50, 1, 50, 1),
        Selection(1, 1, 21, 1),
      ]);
      expect(await read(), ['b200b2b2 94-98', 'b2b2b200 233-237']);
      editor.editor.updateOptions(
        EditorOptions(hideCursorInOverviewRuler: true),
      );
      expect(await read(), isEmpty);
    });

    test('has nothing without a lane', () async {
      create(options: EditorOptions(overviewRulerLanes: 0));
      mark(1, 100);
      expect((await draw()).inkIn(_kAll), isNull);
      editor.editor.updateOptions(EditorOptions(overviewRulerLanes: 1));
      expect(await read(), contains('ffff0000 4-480'));
      editor.editor.updateOptions(EditorOptions(overviewRulerLanes: 0));
      expect((await draw()).inkIn(_kAll), isNull);
      expect(editor.view.overviewRuler.marks, isEmpty);
    });

    test('belongs to the scrollbar for the mouse', () {
      // Nothing can be scrolled, so that there is no scrollbar.
      create(lines: 1);
      const inRuler = Offset(387, 100);
      const beside = Offset(385, 100);
      void check({required bool isThere}) {
        final view = editor.view;
        expect(view.scrollbar.contains(inRuler), isFalse);
        expect(view.getTargetAt(inRuler) is ScrollbarTarget, isThere);
        expect(
          view.getPointerPlaceAt(inRuler),
          isThere ? PointerPlace.elsewhere : PointerPlace.onText,
        );
        expect(view.getTargetAt(beside), isNot(isA<ScrollbarTarget>()));
        expect(view.getPointerPlaceAt(beside), PointerPlace.onText);
      }

      check(isThere: true);
      editor.editor.updateOptions(EditorOptions(overviewRulerLanes: 0));
      check(isThere: false);
    });

    test('has a border at the left side and at the top', () async {
      create(
        colors: {'editorOverviewRuler.border': '#00ff00'},
        options: EditorOptions(hideCursorInOverviewRuler: true),
      );
      var picture = await draw();
      final half = picture.colorAt(772, 100);
      expect(half.g, closeTo(half.a, 0.01));
      expect(half.a, closeTo(0.5, 0.01));
      for (final (x, y) in [(772, 0), (772, 479), (773, 0), (799, 0)]) {
        expect(picture.colorAt(x, y), half, reason: '$x, $y');
      }
      expect(picture.colorAt(773, 1).a, 0);
      editor.editor.updateOptions(EditorOptions(overviewRulerBorder: false));
      picture = await draw();
      expect(picture.inkIn(_kAll), isNull);
    });

    test('has a background of its own, or beside a minimap', () async {
      create(options: EditorOptions(hideCursorInOverviewRuler: true));
      expect(await read(), isEmpty);
      editor.changeTheme(
        .dark,
        colors: {..._kColors, 'editorOverviewRuler.background': '#123456'},
      );
      expect(await read(), ['ff123456 0-480']);
      editor.changeTheme(
        .dark,
        colors: {..._kColors, 'editor.background': '#654321'},
      );
      expect(await read(), isEmpty);
      for (final (side, expected) in const [
        (MinimapSide.right, ['ff654321 0-480']),
        (MinimapSide.left, <String>[]),
      ]) {
        editor.editor.updateOptions(
          EditorOptions(minimap: EditorMinimapOptions(side: side)),
        );
        expect(await read(), expected, reason: side.name);
      }
    });
  });

  group('The marks', () {
    test('are not painted again without another one', () {
      create();
      final ids = mark(41, 60);
      expect(countPaints(), 1);
      editor.layout.setScrollPosition(.immediate, scrollTop: 500);
      expect(countPaints(), 0);
      editor.view.cursors.isShown = true;
      editor.nextFrame(600);
      expect(countPaints(), 0);
      mark(41, 60, instead: ids);
      expect(countPaints(), 0);
      editor.editor.selection = const Selection(1, 1, 1, 3);
      expect(countPaints(), 0);
      editor.editor.type('a');
      expect(countPaints(), 0);
      editor.editor.position = const Position(30, 1);
      expect(countPaints(), 1);
    });

    test('are asked for only when they can have changed', () {
      create();
      final ruler = editor.view.overviewRuler;
      mark(41, 60);
      countPaints();
      const quiet = ViewDecorationsChangedEvent(
        affectsMinimap: true,
        affectsOverviewRuler: false,
        affectsGlyphMargin: true,
        affectsLineNumber: true,
      );
      for (final (event, expected) in [
        (quiet, false),
        (const ViewFocusChangedEvent(isFocused: true), false),
        (const ViewTokensColorsChangedEvent(), false),
        (const ViewLinesChangedEvent(fromLineNumber: 1, count: 1), false),
        (const ViewFlushedEvent(), true),
        (const ViewZonesChangedEvent(), true),
        (const ViewLineMappingChangedEvent(), true),
      ]) {
        ruler
          ..onDidRender()
          ..handleEvents([event]);
        expect(ruler.shouldRender, expected, reason: '$event');
      }
    });

    test('are asked for when a decoration or its line can be another one', () {
      create(lines: 200, options: EditorOptions(wordWrap: .on));
      final ruler = editor.view.overviewRuler;
      mark(41, 60);
      void insert(int lineNumber, String text) {
        final at = Range(lineNumber, 1, lineNumber, 1);
        editor.model.applyEdits([.new(range: at, text: text)]);
      }

      bool asks(void Function() change) {
        editor.view.render();
        final before = ruler.searchCount;
        change();
        editor.view.render();
        return ruler.searchCount != before;
      }

      expect(asks(() => insert(50, 'a')), isFalse, reason: 'a letter');
      expect(asks(() => insert(50, '\n')), isTrue, reason: 'a new line');
      expect(asks(() => mark(1, 1)), isTrue, reason: 'a decoration');
      // From now on the line is wrapped.
      expect(asks(() => insert(50, 'word ' * 100)), isTrue);
      expect(asks(() => insert(50, 'a')), isTrue, reason: 'in a wrapped line');
      expect(asks(() => insert(49, 'a')), isFalse, reason: 'beside it');
    });

    test('follow the lines', () async {
      create(options: EditorOptions(hideCursorInOverviewRuler: true));
      mark(51, 60);
      expect(await read(), ['ffff0000 240-288']);
      // As many lines come above as go below, so that the height stays.
      editor.model.applyEdits([
        .new(range: const Range(1, 1, 1, 1), text: '\n' * 10),
        const .new(range: Range(80, 1, 90, 1), text: null),
      ]);
      expect(await read(), ['ffff0000 288-336']);
      editor.model.applyEdits([
        .new(range: const Range(1, 1, 1, 1), text: '\n' * 100),
      ]);
      expect(await read(), ['ffff0000 384-408']);
    });
  });

  test('The marks follow lines that get another height', () async {
    // There is room for all lines, so that the text gets no higher.
    create(lines: 5, options: EditorOptions(hideCursorInOverviewRuler: true));
    mark(3, 3);
    final before = await read();
    editor.model.deltaDecorations(const [], [
      ModelDeltaDecoration(
        range: const Range(1, 1, 1, 1),
        options: ModelDecorationOptions(description: 'test', lineHeight: 3),
      ),
    ]);
    expect(await read(), isNot(before));
  });

  test('what is kept is what a new editor finds', () {
    final random = math.Random(9);
    for (var run = 0; run < 30; run++) {
      create(
        lines: 1 + random.nextInt(60),
        options: EditorOptions(wordWrap: random.nextBool() ? .on : .off),
      );
      final own = editor;
      var ids = <String>[];
      var heights = <String>[];
      ViewZone? zone;
      int line() => 1 + random.nextInt(own.model.lineCount);
      for (var step = 0; step < 15; step++) {
        switch (random.nextInt(11)) {
          case 0 || 1:
            final [from, to] = [line(), line()]..sort();
            ids = mark(
              from,
              to,
              color: random.nextBool() ? _kRed : _kBlue,
              position: const <OverviewRulerLane>[
                .left,
                .center,
                .right,
              ][random.nextInt(3)],
              instead: random.nextBool() ? ids : const [],
              column: 1 + random.nextInt(200),
            );
          case 2:
            final at = own.model.getPositionAt(
              random.nextInt(own.model.getValueLength()),
            );
            own.model.pushEditOperations(null, [
              .new(
                range: Range.fromPositions(at, at),
                text: 'x\n' * random.nextInt(6),
              ),
            ], (_) => null);
          case 3:
            final [from, to] = [line(), line()]..sort();
            own.model.pushEditOperations(null, [
              .new(range: Range(from, 1, to, 1), text: null),
            ], (_) => null);
          case 4:
            own.model.undo();
          case 5:
            own.editor.position = Position(line(), 1);
          case 6:
            own.editor.zones.changeZones((changes) {
              if (zone case final old?) {
                changes.remove(old);
                zone = null;
              } else {
                changes.add(
                  zone = ViewZone(
                    afterLineNumber: line(),
                    height: .pixels(20.0 + random.nextInt(300)),
                  ),
                );
              }
            });
          case 7:
            final [from, to] = [line(), line()]..sort();
            own.viewModel.setHiddenAreas([if (from > 1) Range(from, 1, to, 1)]);
          case 8:
            final at = Position(line(), 1);
            own.model.pushEditOperations(null, [
              .new(
                range: Range.fromPositions(at, at),
                text: 'word ' * random.nextInt(80),
              ),
            ], (_) => null);
          case 9:
            final at = line();
            heights = own.model.deltaDecorations(heights, [
              ModelDeltaDecoration(
                range: Range(at, 1, at, 1),
                options: ModelDecorationOptions(
                  description: 'test',
                  lineHeight: 1.0 + random.nextInt(3),
                ),
              ),
            ]);
          case _:
            own.editor.updateOptions(
              EditorOptions(overviewRulerLanes: 1 + random.nextInt(3)),
            );
        }
        own.view.render();
        final fresh = DecorationsOverviewRuler(own.context)
          ..prepareRender(
            RenderingContext(own.layout, own.viewport, own.view.lines),
          );
        expect(
          own.view.overviewRuler.marks,
          fresh.marks,
          reason: '$run, $step',
        );
        fresh.dispose();
      }
    }
  });
}

const _kAll = Rect.fromLTRB(0, 0, 800, 480);
