@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:donaco/donaco.dart' show EditorFontLigatures, EditorOptions;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/view/placed_paint.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';

import '../../../support/shown_editor.dart';
import '../../../support/test_font.dart';

const _kText = '''
final value = compute(input[134], (it) => { it + 134 }); // comment
Tiếng Việt: Ấ Ậ Ẵ Ề Ộ Ữ đường dẫn của tệp
plain text; 中文字符 beside it, and one more line
\ttab\tand a bit more != === => <= ~^''';

/// What the parents do at the step 0, and then at 1 and 2 without painting the editor.
final _t = ValueNotifier<double>(0);
final _controller = ScrollController();
final _boundary = GlobalKey();
final _link = LayerLink();

Widget _moving(Widget Function(double t, Widget child) build, Widget child) =>
    ValueListenableBuilder(
      valueListenable: _t,
      builder: (_, t, child) => build(t, child!),
      child: child,
    );

const _kSnapshot = 'a picture of the page';
const _kTie = 'between two quarters of a pixel';

final Map<String, (bool usesAtlas, Widget Function(Widget))> _parents = {
  'nothing': (true, (it) => it),
  'a fraction of a pixel': (
    true,
    (it) => Padding(padding: const .only(left: 3.3, top: 7.7), child: it),
  ),
  'a move without painting': (
    true,
    (it) => _moving(
      (t, it) =>
          Transform.translate(offset: Offset(t * 0.37, t * 5.21), child: it),
      RepaintBoundary(child: it),
    ),
  ),
  'a scale': (
    false,
    (it) => _moving(
      (t, it) => Transform.scale(scale: 1.1 + t / 10, child: it),
      RepaintBoundary(child: it),
    ),
  ),
  'a rotation': (
    false,
    (it) => _moving(
      (t, it) => Transform.rotate(angle: 0.1 + t * math.pi / 4, child: it),
      it,
    ),
  ),
  'a perspective': (
    false,
    (it) => Transform(
      transform: Matrix4.identity()
        ..setEntry(3, 2, 0.001)
        ..rotateX(0.2),
      child: it,
    ),
  ),
  'a mirror': (false, (it) => Transform.flip(flipX: true, child: it)),
  'a scroll view': (
    true,
    (it) => SizedBox(
      width: 500,
      height: 200,
      child: ListView(
        controller: _controller,
        children: [it, const SizedBox(height: 900)],
      ),
    ),
  ),
  'opacity': (
    false,
    (it) => _moving((t, it) => Opacity(opacity: 0.9 - t / 5, child: it), it),
  ),
  'full opacity': (true, (it) => Opacity(opacity: 1, child: it)),
  'a filter of colors': (
    false,
    (it) => ColorFiltered(
      colorFilter: const .mode(Color(0xFF00FF00), .modulate),
      child: it,
    ),
  ),
  'a filter with a matrix': (
    false,
    (it) => _moving(
      (t, it) => Transform.translate(
        offset: Offset(0.4 + t, 0),
        filterQuality: .low,
        child: it,
      ),
      it,
    ),
  ),
  'a snapshot': (
    false,
    (it) => SnapshotWidget(
      controller: SnapshotController(allowSnapshotting: true),
      mode: .forced,
      child: it,
    ),
  ),
  'a layer for the edges of a rectangle': (
    false,
    (it) => ClipRect(clipBehavior: .antiAliasWithSaveLayer, child: it),
  ),
  'a layer for round edges': (
    false,
    (it) => ClipRRect(
      borderRadius: .circular(9),
      clipBehavior: .antiAliasWithSaveLayer,
      child: it,
    ),
  ),
  'a layer for other edges': (
    false,
    (it) => ClipOval(clipBehavior: .antiAliasWithSaveLayer, child: it),
  ),
  'round corners': (
    true,
    (it) => ClipRRect(borderRadius: .circular(9), child: it),
  ),
  'a shader': (
    false,
    (it) => ShaderMask(
      shaderCallback: (box) =>
          const LinearGradient(colors: [Color(0xFFFF0000), Color(0xFF0000FF)])
              .createShader(box),
      child: it,
    ),
  ),
  'a follower': (
    true,
    (it) => _moving(
      (t, it) => Stack(
        children: [
          Positioned(
            left: 20.4 + t * 1.6,
            top: 11.1,
            child: CompositedTransformTarget(
              link: _link,
              child: const SizedBox(width: 10, height: 10),
            ),
          ),
          CompositedTransformFollower(link: _link, child: it),
        ],
      ),
      RepaintBoundary(child: it),
    ),
  ),
  // 20.3 * 1.25 is 25.375, exactly between two quarters of a pixel. To which side the
  // engine rounds depends on the last bit of its numbers, so a piece may lie a quarter
  // of a pixel beside where the engine puts it.
  _kTie: (
    true,
    (it) => _moving(
      (t, it) =>
          Transform.translate(offset: Offset(20.3 + t * 1.7, 0), child: it),
      RepaintBoundary(child: it),
    ),
  ),
  'a box that fits': (
    false,
    (it) => SizedBox(width: 333, height: 200, child: FittedBox(child: it)),
  ),
};

/// Paints the text once more, although nothing has changed.
Future<void> _repaint(WidgetTester tester) async {
  for (final it in tester.renderObjectList(find.byType(PlacedPaint))) {
    it.markNeedsPaint();
  }
  await tester.pump();
}

/// Shows the text until the atlas has all its letters.
Future<void> _fillAtlas(WidgetTester tester) async {
  // The first picture asks for nothing, and the second for its characters.
  await _repaint(tester);
  await tester.runAsync(() async {
    for (final atlas in GlyphAtlas.all.toList()) {
      await atlas.fill();
    }
  });
}

Future<Uint8List> _bytesOf(WidgetTester tester, ui.Image image) async {
  final data = await tester.runAsync(image.toByteData);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// What the last frame has shown, without putting it together once more.
Future<Uint8List> _pixelsOfFrame(WidgetTester tester, Size size) => _bytesOf(
  tester,
  tester.binding.renderViews.first.debugLayer!
      .buildScene(ui.SceneBuilder())
      .toImageSync(size.width.ceil(), size.height.ceil()),
);

int _mostBetween(Uint8List some, Uint8List other) {
  expect(some.length, other.length);
  var most = 0;
  for (var i = 0; i < some.length; i++) {
    most = math.max(most, (some[i] - other[i]).abs());
  }
  return most;
}

Future<void> _setWindow(WidgetTester tester, double ratio) async {
  tester.view.devicePixelRatio = ratio;
  tester.view.physicalSize = _kSize * ratio;
  addTearDown(tester.view.reset);
  // In an application the page would be scaled into the window.
  await tester.binding.setSurfaceSize(_kSize);
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

const _kSize = Size(600, 400);

void main() {
  // Before a test sets it
  final atFirst = (PlacedLayer.isInFrame, PlacedLayer.paintCount);
  setUpAll(loadTestFont);
  setUp(() => GlyphAtlas.fillsAlone = false);
  test('nothing is painted at first', () => expect(atFirst, (false, 0)));
  tearDown(() {
    GlyphAtlas.fillsAlone = true;
    GlyphAtlas.isEnabled = true;
    PlacedLayer.isInFrame = false;
    GlyphAtlas.draftTime = const Duration(milliseconds: 1);
  });

  final starts = <String, Widget Function(Widget)>{
    'a scale': (it) => _moving(
      (t, it) => Transform.scale(scale: 1 - t * 0.004, child: it),
      RepaintBoundary(child: it),
    ),
    'a fade': (it) => _moving(
      (t, it) => Opacity(opacity: 1 - t * 0.02, child: it),
      RepaintBoundary(child: it),
    ),
    'a turn': (it) => _moving(
      (t, it) => Transform.rotate(angle: t * 0.004, child: it),
      RepaintBoundary(child: it),
    ),
    // Its one picture is as exact as at rest.
    _kSnapshot: (it) => _moving((t, it) {
      final controller = SnapshotController(allowSnapshotting: t > 0);
      return SnapshotWidget(controller: controller, mode: .forced, child: it);
    }, RepaintBoundary(child: it)),
  };
  for (final MapEntry(:key, value: parent) in starts.entries) {
    testWidgets('$key begins with the letters of the atlas', (tester) async {
      await _setWindow(tester, 1);
      GlyphAtlas.draftTime = .zero;

      /// The picture after the start, when nothing asks for another one any more
      Future<Uint8List> picture({required bool isEnabled}) async {
        GlyphAtlas.isEnabled = isEnabled;
        _t.value = 0;
        final shown = ShownEditor(
          tester,
          text: _kText,
          options: EditorOptions(fontSize: 14, lineHeight: 21),
        );
        PlacedLayer.isInFrame = false;
        await shown.show(key: UniqueKey(), page: parent);
        for (var i = 0; i < 3 && isEnabled; i++) {
          await _fillAtlas(tester);
        }
        await _repaint(tester);
        _t.value = 1;
        GlyphAtlas.pieceCount = PlacedLayer.paintCount = 0;
        await tester.pump();
        final first = GlyphAtlas.pieceCount;
        var count = 0;
        while (tester.binding.hasScheduledFrame && count < 100) {
          await tester.pump();
          count++;
        }
        if (isEnabled) {
          if (key == _kSnapshot) {
            // It takes what is drawn already.
            expect(PlacedLayer.paintCount, 0);
          } else {
            expect(first, greaterThan(0));
          }
          expect(count, key == _kSnapshot ? 0 : inInclusiveRange(2, 60));
          GlyphAtlas.pieceCount = 0;
        } else {
          expect((first, count), (0, 0));
        }
        final result = await _pixelsOfFrame(tester, _kSize);
        expect(GlyphAtlas.pieceCount, 0);
        await tester.pumpWidget(const SizedBox());
        return result;
      }

      final before = await picture(isEnabled: false);
      final after = await picture(isEnabled: true);
      expect(
        _mostBetween(before, after),
        lessThanOrEqualTo(key == _kSnapshot ? 1 : 0),
      );
    });
  }

  // As when the window goes to another screen.
  /// An editor whose text comes from the atlas, in what [_t] moves.
  Future<ShownEditor> show(
    WidgetTester tester,
    Widget Function(double t, Widget child) build, {
    EditorOptions? options,
    String text = _kText,
  }) async {
    await _setWindow(tester, 1);
    _t.value = 0;
    final shown = ShownEditor(
      tester,
      text: text,
      options: options ?? EditorOptions(fontSize: 14, lineHeight: 21),
    );
    await shown.show(
      page: (it) => _moving(build, RepaintBoundary(key: _boundary, child: it)),
    );
    for (var i = 0; i < 3; i++) {
      await _fillAtlas(tester);
    }
    await _repaint(tester);
    PlacedLayer.paintCount = 0;
    GlyphAtlas.pieceCount = 0;
    return shown;
  }

  Widget move(double t, Widget it) =>
      Transform.translate(offset: Offset(t, 0), child: it);

  group('the place is', () {
    /// What a picture was told in [parent], on a window with two pixels for each point.
    Future<TextPicture> pictureIn(
      WidgetTester tester,
      Widget Function(Widget it) parent,
    ) async {
      await _setWindow(tester, 2);
      final pictures = <TextPicture>[];
      final layer = TextLayer((_, _, picture) {
        picture.hasAtlasLetters = true;
        pictures.add(picture);
      }, isPrepared: () => true);
      await tester.pumpWidget(
        Directionality(textDirection: .ltr, child: parent(PlacedPaint(layer))),
      );
      await tester.pumpWidget(const SizedBox());
      layer.dispose();
      return pictures.single;
    }

    for (final (name, parent, place)
        in <(String, Widget Function(Widget), PixelPlace?)>[
          ('the whole window', (it) => it, (offset: .zero, scale: 2)),
          (
            'a part of a pixel',
            (it) => Padding(
              padding: const .only(left: 3.125, top: 7.375),
              child: it,
            ),
            (offset: const Offset(0.25, 0.75), scale: 2),
          ),
          (
            'larger',
            (it) => Transform.scale(scale: 2, alignment: .topLeft, child: it),
            (offset: .zero, scale: 4),
          ),
          (
            'larger in one direction',
            (it) => Transform.scale(scaleX: 1, scaleY: 2, child: it),
            null,
          ),
          (
            'a mirror in both directions',
            (it) => Transform.flip(flipX: true, flipY: true, child: it),
            null,
          ),
          for (final i in const [1, 2, 3, 4, 6, 7, 8, 9, 11, 14])
            (
              'another transform, number $i',
              (it) => Transform(
                transform: Matrix4.identity()..storage[i] = 0.001,
                child: it,
              ),
              null,
            ),
        ]) {
      testWidgets(name, (tester) async {
        final picture = await pictureIn(tester, parent);
        expect(picture.place, place);
        expect(picture.isLikely, isFalse);
      });
    }

    testWidgets('only likely in a picture of a part', (tester) async {
      await _setWindow(tester, 2);
      final pictures = <TextPicture>[];
      final layer = TextLayer((_, _, picture) {
        picture.hasAtlasLetters = picture.place != null;
        picture.atlasScale = 2;
        pictures.add(picture);
      }, isPrepared: () => true);
      final controller = SnapshotController();
      Future<void> show(double left) => tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: SnapshotWidget(
            controller: controller,
            child: Padding(
              padding: .only(left: left),
              child: PlacedPaint(layer),
            ),
          ),
        ),
      );
      await show(1);
      controller.allowSnapshotting = true;
      await show(1.125);
      expect(pictures.map((it) => (it.place, it.isLikely)), [
        ((offset: Offset.zero, scale: 2.0), false),
        ((offset: const Offset(0.25, 0), scale: 2.0), true),
      ]);
      await tester.pumpWidget(const SizedBox());
      layer.dispose();
      controller.dispose();
    });
  });

  testWidgets('another text takes its place', (tester) async {
    final painted = <String>[];
    final [first, second] = [
      for (final name in ['first', 'second'])
        TextLayer((_, _, _) => painted.add(name), isPrepared: () => true),
    ];
    Future<void> show(TextLayer layer) => tester.pumpWidget(
      Directionality(textDirection: .ltr, child: PlacedPaint(layer)),
    );
    await show(first);
    await show(first);
    expect(painted, ['first']);
    await show(second);
    expect(painted, ['first', 'second']);
    first.needsPaint();
    await tester.pump();
    expect(painted, ['first', 'second']);
    second.needsPaint();
    await tester.pump();
    expect(painted, ['first', 'second', 'second']);
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    second.dispose();
  });

  testWidgets('a move by whole pixels paints nothing', (tester) async {
    await show(tester, move);
    for (final start in [0.0, 0.5, 20.3, 0.1]) {
      _t.value = start;
      await tester.pump();
      PlacedLayer.paintCount = 0;
      for (var i = 1; i <= 50; i++) {
        _t.value = start + i;
        await tester.pump();
      }
      expect(PlacedLayer.paintCount, 0, reason: '$start');
    }
    // Another part of a pixel does.
    _t.value = 0.6;
    await tester.pump();
    expect(PlacedLayer.paintCount, 1);
  });

  testWidgets('what cannot come from the atlas is painted once', (
    tester,
  ) async {
    for (final (text, ligatures) in [
      (_kText, EditorFontLigatures.on),
      ('中文字符', EditorFontLigatures.off),
      ('the `URL`', EditorFontLigatures.off),
      ('a\u0301', EditorFontLigatures.off),
    ]) {
      await show(
        tester,
        move,
        text: text,
        options: EditorOptions(
          fontSize: 14,
          lineHeight: 21,
          fontLigatures: ligatures,
        ),
      );
      for (var i = 1; i <= 20; i++) {
        _t.value = i * 0.37;
        await tester.pump();
      }
      expect(PlacedLayer.paintCount, 0, reason: text);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('steps of a scale paint once, and the end once', (tester) async {
    await show(tester, (t, it) => Transform.scale(scale: 1 + t, child: it));
    _t.value = 0.01;
    await tester.pump();
    while (tester.binding.hasScheduledFrame) {
      await tester.pump();
    }
    PlacedLayer.paintCount = 0;
    for (var i = 2; i <= 20; i++) {
      _t.value = i * 0.01;
      await tester.pump();
    }
    expect(PlacedLayer.paintCount, 0);
    GlyphAtlas.pieceCount = 0;
    _t.value = 0;
    await tester.pump();
    expect(PlacedLayer.paintCount, 1);
    expect(GlyphAtlas.pieceCount, isPositive);
  });

  testWidgets('a page in an editor that stays scaled has no soft letters', (
    tester,
  ) async {
    GlyphAtlas.draftTime = .zero;
    final shown = await show(
      tester,
      (t, it) => Transform.scale(scale: 1 + t, child: it),
      text: _kText * 60,
    );
    _t.value = 0.1;
    do {
      await tester.pump();
    } while (tester.binding.hasScheduledFrame);
    GlyphAtlas.pieceCount = 0;
    shown.scrollTo(top: 1000);
    await tester.pump();
    expect(GlyphAtlas.pieceCount, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a picture between two frames has the text of the last one', (
    tester,
  ) async {
    final text = [for (var i = 0; i < 100; i++) 'line $i of it'].join('\n');
    Uint8List? expected;
    for (final (name, change) in <(String, void Function(ShownEditor))>[
      // The first one, with which the others are compared
      ('nothing', (_) {}),
      ('a scroll', (it) => it.scrollTo(top: 10)),
      ('a text', (it) => it.editor.model.setValue('other')),
      (
        'a text that is laid out',
        (it) {
          it.editor.model.setValue('other');
          it.editor.view.render();
        },
      ),
      (
        'a font',
        (it) => it.editor.editor.updateOptions(EditorOptions(fontSize: 20)),
      ),
    ]) {
      final shown = await show(tester, move, text: text);
      Future<Uint8List> look() async {
        final boundary =
            _boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = boundary.toImageSync();
        final data = await tester.runAsync(image.toByteData);
        image.dispose();
        return data!.buffer.asUint8List();
      }

      // Not before the change: that alone could have made it a picture of paragraphs.
      change(shown);
      final after = await look();
      final before = expected ??= after;
      var most = 0;
      for (var i = 0; i < before.length; i++) {
        most = math.max(most, (before[i] - after[i]).abs());
      }
      expect(most, lessThanOrEqualTo(1), reason: name);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a picture between two frames has no soft letters', (
    tester,
  ) async {
    GlyphAtlas.draftTime = .zero;
    Future<Uint8List> look({required bool isEnabled}) async {
      GlyphAtlas.isEnabled = isEnabled;
      await show(tester, move);
      final boundary =
          _boundary.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final result = await _bytesOf(
        tester,
        boundary.toImageSync(pixelRatio: 1.7),
      );
      await tester.pumpWidget(const SizedBox());
      return result;
    }

    final before = await look(isEnabled: false);
    expect(_mostBetween(before, await look(isEnabled: true)), 0);
  });

  testWidgets('an error while painting leaves the rest of the window', (
    tester,
  ) async {
    var isPrepared = 0;
    final layer = TextLayer(
      (canvas, size, picture) => throw StateError('paint'),
      isPrepared: () => ++isPrepared > 0,
    );
    await tester.pumpWidget(
      Directionality(textDirection: .ltr, child: PlacedPaint(layer)),
    );
    expect(tester.takeException(), isStateError);
    expect(
      tester.binding.renderViews.first.debugLayer!.debugSubtreeNeedsAddToScene,
      isFalse,
    );
    await tester.pumpWidget(const SizedBox());
    layer.dispose();
  });

  testWidgets('the window gets another scale', (tester) async {
    const scales = [2.0, 1.0, 1.5, 1.25, 1.75, 2.0];
    Future<List<Uint8List>> pictures({required bool isEnabled}) async {
      GlyphAtlas.isEnabled = isEnabled;
      await _setWindow(tester, scales.first);
      final shown = ShownEditor(
        tester,
        text: _kText,
        options: EditorOptions(fontSize: 14, lineHeight: 21),
      );
      await shown.show(key: UniqueKey());
      final found = <Uint8List>[];
      for (final scale in scales) {
        await _setWindow(tester, scale);
        GlyphAtlas.pieceCount = 0;
        await tester.pump();
        // The letters of the other scale would be too large or too small.
        expect(GlyphAtlas.pieceCount, 0);
        found.add(await _pixelsOfFrame(tester, _kSize * scale));
        if (isEnabled) {
          expect(GlyphAtlas.all, hasLength(1), reason: 'the other one is gone');
          for (var i = 0; i < 3; i++) {
            await _fillAtlas(tester);
          }
        }
        GlyphAtlas.pieceCount = 0;
        await _repaint(tester);
        expect(GlyphAtlas.pieceCount, isEnabled ? isPositive : 0);
        found.add(await _pixelsOfFrame(tester, _kSize * scale));
      }
      await tester.pumpWidget(const SizedBox());
      return found;
    }

    final before = await pictures(isEnabled: false);
    final after = await pictures(isEnabled: true);
    for (final (i, picture) in before.indexed) {
      expect(
        _mostBetween(picture, after[i]),
        lessThanOrEqualTo(i.isEven ? 0 : 1),
        reason: 'scale ${scales[i ~/ 2]}',
      );
    }
  });

  for (final ratio in [1.0, 1.25, 1.5, 2.0]) {
    for (final MapEntry(:key, value: (usesAtlas, parent)) in _parents.entries) {
      testWidgets('$key at $ratio', (tester) async {
        await _setWindow(tester, ratio);

        var uses = 0;
        Future<List<Uint8List>> pictures({required bool isEnabled}) async {
          GlyphAtlas.isEnabled = isEnabled;
          _t.value = 0;
          final shown = ShownEditor(
            tester,
            text: _kText,
            options: EditorOptions(fontSize: 14, lineHeight: 21),
          );
          final found = <Uint8List>[];
          Future<void> add(ui.Image image) async =>
              found.add(await _bytesOf(tester, image));

          await shown.show(
            key: UniqueKey(),
            page: (it) => parent(RepaintBoundary(key: _boundary, child: it)),
          );
          for (var step = 0; step < 3; step++) {
            _t.value = step.toDouble();
            if (_controller.hasClients) _controller.jumpTo(step * 13.37);
            await tester.pump();
            await tester.pump();
            // As in a frame of the window
            final view = tester.binding.renderViews.first;
            ui.Scene build() {
              PlacedLayer.isInFrame = true;
              try {
                return view.debugLayer!.buildScene(ui.SceneBuilder());
              } finally {
                PlacedLayer.isInFrame = false;
              }
            }

            if (isEnabled) {
              await _fillAtlas(tester);
              GlyphAtlas.pieceCount = 0;
              await _repaint(tester);
            }
            final scene = build();
            uses += GlyphAtlas.pieceCount;
            await add(
              scene.toImageSync((600 * ratio).round(), (400 * ratio).round()),
            );
            scene.dispose();
            // A picture of a part with a scale of its own, between two frames
            if (key != 'a snapshot') {
              final boundary =
                  _boundary.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              await add(boundary.toImageSync(pixelRatio: 1.7));
            }
          }
          await tester.pumpWidget(const SizedBox());
          return found;
        }

        final before = await pictures(isEnabled: false);
        uses = 0;
        final after = await pictures(isEnabled: true);
        final list = [
          for (final (i, picture) in before.indexed)
            () {
              var count = 0, most = 0, lit = 0;
              for (var j = 0; j < picture.length; j++) {
                final difference = (picture[j] - after[i][j]).abs();
                if (picture[j] != 0) lit++;
                // On a background a pixel of the atlas is rounded once more.
                if (difference > 1) count++;
                if (difference > most) most = difference;
              }
              return (lit > 1000, count, most);
            }(),
        ];
        for (final (hasText, count, most) in list) {
          expect(hasText, isTrue);
          expect(
            // A letter that is missing or a whole pixel beside its place gives more.
            key == _kTie ? most <= 64 : count == 0,
            isTrue,
            reason: '$list',
          );
        }
        expect(uses > 0, usesAtlas, reason: 'uses the atlas');
      });
    }
  }
}
