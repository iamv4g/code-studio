@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart'
    show Align, ColoredBox, Directionality, IconData, RepaintBoundary, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kRed = Color(0xFFFF0000);
const _kBlue = Color(0xFF0000FF);
const _kGreen = Color(0xFF00FF00);

/// It fills the box of its letter.
const _kBlock = IconData(0x2588, fontFamily: kTestFontFamily);
const _kColors = {'red': _kRed, 'blue': _kBlue, 'green': _kGreen};

/// Lines are 24 pixels high, and a lane is as wide.
void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  late Map<String, DecorationStyle> styles;

  /// How often the layer with the signs asked to be painted.
  var paints = 0;

  setUp(
    () => styles = {
      for (final MapEntry(:key, :value) in _kColors.entries)
        key: DecorationStyle(background: value),
      'wide': const DecorationStyle(background: _kRed, width: 50, minWidth: 40),
    },
  );

  void create(String text, {EditorOptions? options}) {
    final own = editor = TestEditor(
      text,
      pixelRatio: 1,
      options: options ?? EditorOptions(),
      boxStyleOfDecoration: (className) => styles[className],
    );
    addTearDown(own.dispose);
    editor.view.scrollLayer.addListener(() => paints++);
    editor.view.render();
    paints = 0;
  }

  ModelDeltaDecoration sign(
    int line,
    String className, {
    GlyphMarginLane lane = .center,
    int? last,
    int zIndex = 0,
  }) => ModelDeltaDecoration(
    range: Range(line, 1, last ?? line, 1),
    options: ModelDecorationOptions(
      description: 'test',
      glyphMarginClassName: className,
      glyphMargin: ModelDecorationGlyphMarginOptions(position: lane),
      zIndex: zIndex,
    ),
  );

  List<String> decorate(
    List<ModelDeltaDecoration> signs, {
    List<String> instead = const [],
  }) => editor.model.deltaDecorations(instead, signs);

  EditorLayoutInfo layoutInfo() =>
      editor.configuration.options.get(.layoutInfo);

  /// Makes [line] twice as high instead of the one before, of which no event tells.
  void makeHigh(int line) => editor.layout.changeLineHeights((accessor) {
    accessor.insertOrChangeCustomLineHeight(
      'high',
      startLineNumber: line,
      endLineNumber: line,
      lineHeight: 48,
    );
  });

  /// Renders a frame, and gives where each color is in the margin.
  Future<Map<Color, Rect>> draw() async {
    editor.view.render();
    final picture = await editor.drawLayer(editor.view.scrollLayer);
    final found = <Color, Rect>{};
    for (var y = 0; y < picture.height; y++) {
      for (var x = 0; x < picture.width; x++) {
        final color = picture.colorAt(x, y);
        if (color.a > 0) {
          final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
          found.update(
            color,
            (it) => it.expandToInclude(pixel),
            ifAbsent: () => pixel,
          );
        }
      }
    }
    return found;
  }

  test(
    'each sign is in its lane, and the text goes aside in the same frame',
    () async {
      create('a\nb\nc');
      final before = layoutInfo().contentLeft;
      final ids = decorate([
        sign(2, 'red', lane: .left),
        sign(2, 'green'),
        sign(2, 'blue', lane: .right),
        sign(3, 'red', lane: .right),
      ]);
      expect(await draw(), {
        _kRed: const Rect.fromLTRB(0, 24, 24, 72),
        _kGreen: const Rect.fromLTRB(24, 24, 48, 48),
        _kBlue: const Rect.fromLTRB(48, 24, 72, 48),
      });
      expect(layoutInfo().contentLeft, before + 48);

      decorate([], instead: ids);
      expect(await draw(), isEmpty);
      expect(layoutInfo().contentLeft, before);
    },
  );

  test('a sign is as wide as its lane, whatever its look says', () async {
    create('a');
    decorate([sign(1, 'wide')]);
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 0, 24, 24)});
  });

  test('it moves with an edit and with undo, in the same frame', () async {
    create('a\nb\nc');
    decorate([sign(2, 'red')]);
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 24, 24, 48)});
    editor.model
      ..pushStackElement()
      ..pushEditOperations([], [
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
      ], (_) => null);
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 48, 24, 72)});
    await editor.model.undo();
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 24, 24, 48)});
  });

  test('it scrolls with the text', () async {
    create(
      List.filled(100, 'a').join('\n'),
      options: EditorOptions(
        scrollbar: const EditorScrollbarOptions(useShadows: false),
      ),
    );
    decorate([sign(3, 'red')]);
    await draw();
    editor.layout.setScrollPosition(.immediate, scrollTop: 24);
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 24, 24, 48)});
    editor.layout.setScrollPosition(.immediate, scrollTop: 60);
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 0, 24, 12)});
    editor.layout.setScrollPosition(.immediate, scrollTop: 1000);
    expect(await draw(), isEmpty);
  });

  test('without the glyph margin nothing is seen', () async {
    create('a', options: EditorOptions(glyphMargin: false));
    decorate([sign(1, 'red')]);
    expect(await draw(), isEmpty);
    editor.configuration.updateOptions(EditorOptions(glyphMargin: true));
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 0, 24, 24)});
  });

  test('nothing is painted for a sign in a margin without one', () async {
    create('a\nb');
    // Other decorations and letters do not concern it.
    final ids = editor.model.deltaDecorations([], [
      ModelDeltaDecoration(
        range: const Range(1, 1, 1, 2),
        options: ModelDecorationOptions(description: 'test', className: 'red'),
      ),
    ]);
    await draw();
    editor.model.applyEdits([
      const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'b'),
    ]);
    await draw();
    editor.model.deltaDecorations(ids, []);
    await draw();
    expect(paints, 0);
    // The scrollbars are painted for the first one, which makes the text higher.
    makeHigh(1);
    await draw();
    paints = 0;
    makeHigh(2);
    editor.model.applyEdits([
      const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'b'),
    ]);
    await draw();
    expect(paints, 0);

    // Nor one that has no look
    final unknown = decorate([sign(1, 'unknown')]);
    await draw();
    expect(paints, 0);
    decorate([], instead: unknown);

    final signs = decorate([sign(1, 'red')]);
    await draw();
    expect(paints, 1);
    decorate([], instead: signs);
    await draw();
    expect(paints, 2);
    await draw();
    expect(paints, 2);
  });

  test('it is painted again only when it looks different', () async {
    create('a\nb');
    final ids = decorate([sign(1, 'red')]);
    await draw();
    expect(paints, 1);
    editor.model.applyEdits([
      const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'b'),
    ]);
    await draw();
    decorate([sign(1, 'unknown', zIndex: -1)]);
    await draw();
    editor.viewModel.hasFocus = !editor.viewModel.hasFocus;
    await draw();
    expect(paints, 1);

    decorate([sign(1, 'blue')], instead: ids);
    expect(await draw(), {_kBlue: const Rect.fromLTRB(0, 0, 24, 24)});
    expect(paints, 2);
  });

  test('it goes with its line when others become higher and lower', () async {
    create('a\nb\nc');
    ModelDeltaDecoration high(int line) => ModelDeltaDecoration(
      range: Range(line, 1, line, 1),
      options: ModelDecorationOptions(description: 'test', lineHeight: 2),
    );
    decorate([sign(2, 'red')]);
    final ids = editor.model.deltaDecorations([], [high(1)]);
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 48, 24, 72)});
    paints = 0;
    // The text is as high as before.
    editor.model.deltaDecorations(ids, [high(3)]);
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 24, 24, 48)});
    expect(paints, isPositive);
  });

  test('it goes with its line when no event tells of it', () async {
    create('a\nb\nc');
    decorate([sign(2, 'red')]);
    makeHigh(1);
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 48, 24, 72)});
    paints = 0;
    makeHigh(3);
    // The focus does not concern it, but the view looks where the lines are.
    editor.viewModel.hasFocus = !editor.viewModel.hasFocus;
    expect(await draw(), {_kRed: const Rect.fromLTRB(0, 24, 24, 48)});
    expect(paints, isPositive);
  });

  test('lines are wrapped beside the lanes in the same frame', () {
    create('a ' * 40, options: EditorOptions(wordWrap: .on));
    int render() {
      editor.view.render();
      expect(editor.view.needsRender, isFalse);
      final rows = editor.viewModel.lineCount;
      expect(editor.view.lines.getLineText(rows), isNotNull);
      expect(editor.view.lines.getLineText(rows + 1), isNull);
      return rows;
    }

    final before = render();
    final ids = decorate([
      sign(1, 'red', lane: .left),
      sign(1, 'red'),
      sign(1, 'red', lane: .right),
    ]);
    expect(render(), greaterThan(before));
    decorate([], instead: ids);
    expect(render(), before);
  });

  test('its icon gets the new font', () async {
    styles['red'] = const DecorationStyle(icon: DecorationIcon(_kBlock));
    create('a');
    decorate([sign(1, 'red')]);
    await draw();
    paints = 0;
    await PaintingBinding.instance.handleSystemMessage({'type': 'fontsChange'});
    editor.view.render();
    expect(paints, 1);
  });

  test('the lines around it take the mouse from what is beside the lane', () {
    const line = DecorationLine(_kRed, width: 2);
    styles['outside'] = const DecorationStyle(
      left: line,
      right: line,
      hasLinesOutside: true,
    );
    styles['inside'] = const DecorationStyle(left: line, right: line);
    create('a\nb\nc\nd', options: EditorOptions(lineNumbers: .off));
    decorate([
      sign(1, 'outside', lane: .left),
      sign(2, 'inside', lane: .left),
      sign(2, 'outside', lane: .right),
      sign(3, 'inside', lane: .left),
      sign(3, 'inside', lane: .right),
      ModelDeltaDecoration(
        range: const Range(1, 1, 4, 1),
        options: ModelDecorationOptions(
          description: 'test',
          linesDecorationsClassName: 'blue',
        ),
      ),
    ]);
    editor.view.render();
    final EditorLayoutInfo(:decorationsLeft, :contentLeft) = layoutInfo();

    /// The places beside the lanes that do not belong to the line decorations.
    List<int> taken(int lineNumber) => [
      for (var x = decorationsLeft; x < contentLeft; x++)
        if (editor.view.getTargetAt(Offset(x.toDouble(), lineNumber * 24 - 12))
            case final target
            when target is! MarginTarget || target.part != .lineDecorations)
          x - decorationsLeft,
    ];
    // The first pixel is still the lane, in each line.
    expect(
      [for (var i = 1; i <= 4; i++) taken(i)],
      [
        [0],
        [0, 1, 2, 3],
        [0],
        [0],
      ],
    );
  });

  test('the lines around a sign behind a widget do not take the mouse', () {
    const line = DecorationLine(_kRed, width: 2);
    styles['outside'] = const DecorationStyle(
      left: line,
      right: line,
      hasLinesOutside: true,
    );
    create('a', options: EditorOptions(lineNumbers: .off));
    decorate([
      sign(1, 'outside'),
      ModelDeltaDecoration(
        range: const Range(1, 1, 1, 1),
        options: ModelDecorationOptions(
          description: 'test',
          linesDecorationsClassName: 'blue',
        ),
      ),
    ]);
    bool isOnLineDecorations() {
      editor.view.render();
      final place = Offset(layoutInfo().decorationsLeft + 2, 12);
      return editor.view.getTargetAt(place) is MarginTarget;
    }

    expect(isOnLineDecorations(), isFalse);
    final widget = GlyphMarginWidget(lineNumber: 1);
    editor.editor.glyphMarginWidgets.add(widget);
    expect(isOnLineDecorations(), isTrue);
    editor.editor.glyphMarginWidgets.remove(widget);
    expect(isOnLineDecorations(), isFalse);
  });

  test('it does not reach over the text', () async {
    create('a', options: EditorOptions(lineNumbers: .off, folding: false));
    styles['red'] = const DecorationStyle(
      background: _kGreen,
      icon: DecorationIcon(_kBlock, color: _kRed, size: 200),
    );
    decorate([sign(1, 'red')]);
    editor.view.render();
    final picture = await editor.drawLayer(editor.view.scrollLayer);
    final EditorLayoutInfo(:contentLeft) = layoutInfo();
    expect(picture.colorAt(contentLeft - 1, 12).a, isPositive);
    expect(picture.colorAt(contentLeft, 12).a, 0);
  });

  testWidgets('it is above what a zone shows beside the numbers', (
    tester,
  ) async {
    create('a\nb\nc');
    // An icon that is higher than its line
    styles['red'] = const DecorationStyle(
      icon: DecorationIcon(_kBlock, color: _kRed, size: 60),
    );
    editor.view.zones.changeZones(
      (change) =>
          change.add(ViewZone(afterLineNumber: 1, height: const .lines(2))),
    );
    decorate([sign(2, 'red')]);
    final EditorEnvironment(:width, :height) = editor.configuration.environment;
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Align(
          alignment: .topLeft,
          child: RepaintBoundary(
            child: SizedBox(
              width: width,
              height: height,
              child: EditorViewport(
                view: editor.view,
                configuration: editor.configuration,
                zoneBuilder: (_, _) => const SizedBox(),
                zoneMarginBuilder: (_, _) => const ColoredBox(color: _kBlue),
              ),
            ),
          ),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final data = (await tester.runAsync(() async {
      final image = boundary.toImageSync();
      final data = await image.toByteData();
      image.dispose();
      return (data!, width.toInt());
    }))!;
    Color at(int x, int y) {
      final rgba = data.$1.getUint32((y * data.$2 + x) * 4);
      return Color(rgba >> 8 | (rgba & 0xFF) << 24);
    }

    // The zone is at 24 to 72, the sign in the line below it.
    expect(at(2, 30), _kBlue);
    expect(at(12, 70), _kRed);
    expect(at(12, 84), _kRed);
    await tester.pumpWidget(const SizedBox());
  });
}
