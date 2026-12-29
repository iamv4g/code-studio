import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:donaco/donaco.dart' show EditorOptions;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view/placed_paint.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';

import '../../../support/shown_editor.dart';
import '../../../zz_font.dart';

const _text = '''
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

const _snapshot = 'a picture of the page';
const _tie = 'between two quarters of a pixel';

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
  _tie: (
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

/// In an application of its own the output goes into a file.
void _say(String text) {
  if (Platform.environment['OUT'] case final out?) {
    File(out).writeAsStringSync('$text\n', mode: .append, flush: true);
  } else {
    // ignore: avoid_print
    print(text);
  }
}

void main() {
  setUpAll(() async {
    final bytes = base64Decode(kFont.replaceAll('\n', ''));
    final loader = FontLoader('JetBrains Mono')
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  });
  tearDownAll(() => _say('END'));
  setUp(() => GlyphAtlas.fillsAlone = false);
  tearDown(() {
    GlyphAtlas.fillsAlone = true;
    GlyphAtlas.isEnabled = PlacedLayer.isInFrame = false;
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
    _snapshot: (it) => _moving((t, it) {
      final controller = SnapshotController(allowSnapshotting: t > 0);
      return SnapshotWidget(controller: controller, mode: .forced, child: it);
    }, RepaintBoundary(child: it)),
  };
  for (final MapEntry(:key, value: parent) in starts.entries) {
    testWidgets('$key begins with the letters of the atlas', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(600, 400);
      addTearDown(tester.view.reset);
      await tester.binding.setSurfaceSize(const Size(600, 400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      GlyphAtlas.draftTime = .zero;

      /// The pictures at rest and after the start, until nothing asks for one any more
      Future<List<Uint8List>> pictures({required bool isEnabled}) async {
        GlyphAtlas.isEnabled = isEnabled;
        _t.value = 0;
        final shown = ShownEditor(
          tester,
          text: _text,
          options: EditorOptions(fontSize: 14, lineHeight: 21),
        );
        final found = <Uint8List>[];
        Future<void> add() async {
          final view = tester.binding.renderViews.first;
          // The scene of the frame, without putting it together once more
          final image = view.debugLayer!
              .buildScene(ui.SceneBuilder())
              .toImageSync(600, 400);
          final data = await tester.runAsync(image.toByteData);
          found.add(data!.buffer.asUint8List());
          image.dispose();
        }

        PlacedLayer.isInFrame = false;
        await shown.show(key: UniqueKey(), page: parent);
        if (isEnabled) {
          for (var i = 0; i < 3; i++) {
            for (final it in tester.renderObjectList(
              find.byType(PlacedPaint),
            )) {
              it.markNeedsPaint();
            }
            await tester.pump();
            await tester.runAsync(() async {
              for (final atlas in GlyphAtlas.all.toList()) {
                await atlas.fill();
              }
            });
          }
          for (final it in tester.renderObjectList(find.byType(PlacedPaint))) {
            it.markNeedsPaint();
          }
          await tester.pump();
        }
        _t.value = 1;
        GlyphAtlas.pieceCount = PlacedLayer.count = 0;
        await tester.pump();
        final first = GlyphAtlas.pieceCount;
        var count = 0;
        while (tester.binding.hasScheduledFrame && count < 100) {
          await tester.pump();
          count++;
        }
        _say(
          'START $key ${isEnabled ? 'atlas' : 'today'}: $first pieces, $count more',
        );
        if (isEnabled) {
          if (key == _snapshot) {
            // It takes what is drawn already.
            expect(PlacedLayer.count, 0);
          } else {
            expect(first, greaterThan(0));
          }
          expect(count, key == _snapshot ? 0 : inInclusiveRange(2, 60));
          GlyphAtlas.pieceCount = 0;
        } else {
          expect((first, count), (0, 0));
        }
        await add();
        expect(GlyphAtlas.pieceCount, 0);
        await tester.pumpWidget(const SizedBox());
        return found;
      }

      final before = await pictures(isEnabled: false);
      final after = await pictures(isEnabled: true);
      var most = 0;
      for (final (i, value) in after.last.indexed) {
        most = math.max(most, (value - before.last[i]).abs());
      }
      expect(most, lessThanOrEqualTo(key == _snapshot ? 1 : 0));
    });
  }

  final only = Platform.environment['RATIO'];
  for (final ratio in [
    if (only != null) double.parse(only) else ...[1.0, 1.25, 1.5, 2.0],
  ]) {
    for (final MapEntry(:key, value: (usesAtlas, parent)) in _parents.entries) {
      testWidgets('$key at $ratio', (tester) async {
        tester.view.devicePixelRatio = ratio;
        tester.view.physicalSize = Size(600 * ratio, 400 * ratio);
        addTearDown(tester.view.reset);
        // In an application the page would be scaled into the window.
        await tester.binding.setSurfaceSize(const Size(600, 400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var uses = 0;
        Future<List<Uint8List>> pictures({required bool isEnabled}) async {
          GlyphAtlas.isEnabled = isEnabled;
          _t.value = 0;
          final shown = ShownEditor(
            tester,
            text: _text,
            options: EditorOptions(fontSize: 14, lineHeight: 21),
          );
          final found = <Uint8List>[];
          Future<void> add(ui.Image image) async {
            final data = await tester.runAsync(image.toByteData);
            found.add(data!.buffer.asUint8List());
            image.dispose();
          }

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
              // The first picture asks for nothing, and the second for its characters.
              Future<void> paint() async {
                for (final it in tester.renderObjectList(
                  find.byType(PlacedPaint),
                )) {
                  it.markNeedsPaint();
                }
                await tester.pump();
              }

              await paint();
              await tester.runAsync(() async {
                for (final atlas in GlyphAtlas.all.toList()) {
                  await atlas.fill();
                }
              });
              GlyphAtlas.pieceCount = 0;
              await paint();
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
        _say(
          'CASE $key at $ratio: ${[for (final (_, n, most) in list) '$n/$most'].join(' ')} uses $uses',
        );
        for (final (hasText, count, most) in list) {
          expect(hasText, isTrue);
          // Where two letters touch, a pixel is mixed in another order.
          expect(
            // A letter that is missing or a whole pixel beside its place gives more.
            key == _tie ? most <= 64 : count < 200 && most <= 16,
            isTrue,
            reason: '$list',
          );
        }
        expect(uses > 0, usesAtlas, reason: 'uses the atlas');
      });
    }
  }
}
