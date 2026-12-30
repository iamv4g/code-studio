@TestOn('vm')
library;

import 'dart:ui' as ui;

import 'package:donaco/donaco.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view/placed_paint.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';

import '../../support/shown_editor.dart';
import '../../support/test_editor.dart';
import '../../support/test_font.dart';

const _kWindow = Size(1000, 440);

/// Where the editor lies in the window, with room at all its sides.
const _kPlace = Offset(300, 100);

const _kNoMinimap = EditorMinimapOptions(enabled: false);

/// The editors, by what leaves no room for the text in them.
final Map<String, (Size size, EditorOptions options)> _narrow = {
  'a wide margin': (
    const Size(400, 240),
    EditorOptions(lineNumbersMinChars: 40, minimap: _kNoMinimap),
  ),
  'a wide margin and a minimap': (
    const Size(400, 240),
    EditorOptions(
      lineNumbersMinChars: 32,
      minimap: const EditorMinimapOptions(enabled: true),
    ),
  ),
  'a wide margin and a minimap at the left': (
    const Size(400, 240),
    EditorOptions(
      lineNumbersMinChars: 40,
      minimap: const EditorMinimapOptions(enabled: true, side: .left),
    ),
  ),
  'a width of 10': (const Size(10, 240), EditorOptions(minimap: _kNoMinimap)),
  'a width of 0': (const Size(0, 240), EditorOptions(minimap: _kNoMinimap)),
};

/// Paints far beyond its size at each side.
class const _Flood() extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    const Rect.fromLTRB(-2000, -2000, 2000, 2000),
    Paint()..color = _kFlood,
  );

  @override
  bool shouldRepaint(_Flood oldDelegate) => false;
}

const _kFlood = Color(0xFFFF0000);

Widget _flood([Object? _, Object? _]) => const CustomPaint(painter: _Flood());

/// What the last frame has shown.
Future<TestPicture> _picture(WidgetTester tester) async {
  final image = tester.binding.renderViews.first.debugLayer!
      .buildScene(ui.SceneBuilder())
      .toImageSync(_kWindow.width.toInt(), _kWindow.height.toInt());
  final bytes = await tester.runAsync(image.toByteData);
  final result = TestPicture(image.width, image.height, bytes!);
  image.dispose();
  return result;
}

/// What is painted at each side of an editor of [size].
Map<String, Rect> _inkAround(TestPicture picture, Size size) {
  final Rect(:left, :top, :right, :bottom) = _kPlace & size;
  final Size(:width, :height) = _kWindow;
  return {
    for (final (side, area) in [
      ('left', Rect.fromLTRB(0, 0, left, height)),
      ('right', Rect.fromLTRB(right, 0, width, height)),
      ('above', Rect.fromLTRB(0, 0, width, top)),
      ('below', Rect.fromLTRB(0, bottom, width, height)),
    ])
      side: ?picture.inkIn(area)?.shift(-_kPlace),
  };
}

void main() {
  setUpAll(loadTestFont);
  setUp(() => GlyphAtlas.fillsAlone = false);
  tearDown(() {
    GlyphAtlas.fillsAlone = true;
    GlyphAtlas.isEnabled = true;
    PlacedLayer.isInFrame = false;
  });

  Future<void> setWindow(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _kWindow;
    addTearDown(tester.view.reset);
    await tester.binding.setSurfaceSize(_kWindow);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    PlacedLayer.isInFrame = true;
  }

  Future<void> repaint(WidgetTester tester) async {
    for (final it in tester.renderObjectList(find.byType(PlacedPaint))) {
      it.markNeedsPaint();
    }
    GlyphAtlas.pieceCount = GlyphAtlas.paragraphCount = 0;
    await tester.pump();
  }

  /// Shows an editor with room for its text until its letters come from the atlas, if
  /// [usesAtlas], and from paragraphs otherwise.
  Future<void> showWithRoom(
    WidgetTester tester,
    ShownEditor shown, {
    required bool usesAtlas,
  }) async {
    await setWindow(tester);
    GlyphAtlas.isEnabled = usesAtlas;
    await shown.show(at: _kPlace);
    for (var i = 0; i < 3; i++) {
      await repaint(tester);
      await tester.runAsync(() async {
        for (final atlas in GlyphAtlas.all.toList()) {
          await atlas.fill();
        }
      });
    }
    await repaint(tester);
    expect(GlyphAtlas.pieceCount, usesAtlas ? isPositive : 0);
  }

  Future<void> narrow(
    WidgetTester tester,
    ShownEditor shown,
    (Size, EditorOptions) to,
  ) async {
    final (size, options) = to;
    shown
      ..size = size
      ..editor.configuration.updateOptions(options);
    await shown.show(at: _kPlace);
    await tester.pump();
    expect(shown.editor.view.layoutInfo.contentWidth, isNegative);
  }

  for (final MapEntry(key: name, value: shape) in _narrow.entries) {
    for (final usesAtlas in const [true, false]) {
      final letters = usesAtlas ? 'the atlas' : 'paragraphs';
      testWidgets(
        'with $name nothing is painted beside the editor, with letters '
        'of $letters',
        (tester) async {
          final shown = ShownEditor(
            tester,
            options: EditorOptions(
              cursorStyle: .block,
              cursorBlinking: .solid,
              minimap: _kNoMinimap,
            ),
          );
          shown.editor.viewModel.setSelections('test', const [
            Selection(1, 1, 4, 30),
            Selection(5, 40, 5, 20),
          ]);
          await showWithRoom(tester, shown, usesAtlas: usesAtlas);
          final before = await _picture(tester);
          expect(_inkAround(before, shown.size), isEmpty);

          await narrow(tester, shown, shape);
          final beside = <String, Map<String, Rect>>{};
          for (final (left, top) in const [
            (0.0, 0.0),
            (300.0, 0.0),
            (90.0, 50.0),
          ]) {
            shown.scrollTo(left: left, top: top);
            await tester.pump();
            await repaint(tester);
            final ink = _inkAround(await _picture(tester), shape.$1);
            if (ink.isNotEmpty) {
              beside['scrolled by $left and $top'] = ink;
            }
          }
          expect(beside, isEmpty);

          // With room again all is as it was.
          shown
            ..size = const Size(400, 240)
            ..scrollTo(left: 0, top: 0)
            ..editor.configuration.updateOptions(
              EditorOptions(lineNumbersMinChars: 5, minimap: _kNoMinimap),
            );
          await shown.show(at: _kPlace);
          await tester.pumpAndSettle(const Duration(seconds: 1));
          await repaint(tester);
          expect(GlyphAtlas.pieceCount, usesAtlas ? isPositive : 0);
          expect((await _picture(tester)).isSameAs(before), isTrue);
        },
      );
    }

    testWidgets('with $name no widget is painted beside the editor', (
      tester,
    ) async {
      final beside = <String, Map<String, Rect>>{};
      for (final kind in ['zone', 'margin', 'glyph', 'content', 'overlay']) {
        final shown = ShownEditor(
          tester,
          options: EditorOptions(glyphMargin: true),
          zoneBuilder: kind == 'zone' ? _flood : null,
          zoneMarginBuilder: kind == 'margin' ? _flood : null,
          glyphMarginWidgetBuilder: kind == 'glyph' ? _flood : null,
          contentWidgetBuilder: kind == 'content' ? _flood : null,
          overlayWidgetBuilder: kind == 'overlay' ? _flood : null,
        );
        shown.editor.view.zones.changeZones(
          (change) => change.add(ViewZone(afterLineNumber: 1)),
        );
        shown
          ..addToMargin(GlyphMarginWidget(lineNumber: 1))
          ..add(
            ContentWidget(
              position: const ContentWidgetPosition(
                Position(1, 1),
                preference: .below,
              ),
            ),
          )
          ..addOverlay(OverlayWidget(place: const .at(top: 5, left: 5)));
        await setWindow(tester);
        await shown.show(at: _kPlace, key: UniqueKey());
        final before = await _picture(tester);
        expect(_inkAround(before, shown.size), isEmpty);
        final Offset(:dx, :dy) = _kPlace;
        expect(
          [
            for (final x in [5, 200])
              before.colorAt(dx.toInt() + x, dy.toInt() + 30),
          ],
          contains(_kFlood),
          reason: '$kind is shown while there is room',
        );
        await narrow(tester, shown, shape);
        final ink = _inkAround(await _picture(tester), shape.$1);
        if (ink.isNotEmpty) {
          beside[kind] = ink;
        }
        // Without room nothing is made for them.
        expect(
          tester.layers.whereType<ClipRectLayer>(),
          kind == 'zone' || kind == 'content' || shape.$1.isEmpty
              ? isEmpty
              : hasLength(1),
          reason: kind,
        );
      }
      expect(beside, isEmpty);
    });

    testWidgets('with $name a color that is seen through is not beside it', (
      tester,
    ) async {
      final shown = ShownEditor(tester);
      shown.editor.changeTheme(
        .dark,
        colors: {'editor.background': '#1e1e1e80'},
      );
      await setWindow(tester);
      await shown.show(at: _kPlace);
      await narrow(tester, shown, shape);
      expect(_inkAround(await _picture(tester), shape.$1), isEmpty);
    });
  }

  testWidgets('a screen reader finds no widget of the margin beside the '
      'editor', (tester) async {
    final semantics = tester.ensureSemantics();
    final shown = ShownEditor(
      tester,
      zoneMarginBuilder: (_, _) =>
          Semantics(label: 'beside a zone', child: const SizedBox.expand()),
    );
    shown.editor.view.zones.changeZones(
      (change) => change.add(ViewZone(afterLineNumber: 1)),
    );
    await setWindow(tester);
    await shown.show(at: _kPlace);
    await narrow(tester, shown, _narrow['a wide margin']!);
    final node = tester.getSemantics(find.bySemanticsLabel('beside a zone'));
    var place = node.rect;
    for (SemanticsNode? it = node; it != null; it = it.parent) {
      place = MatrixUtils.transformRect(it.transform ?? .identity(), place);
    }
    expect(place.left, _kPlace.dx);
    expect(place.right, _kPlace.dx + 400);
    semantics.dispose();
  });

  for (final usesAtlas in const [true, false]) {
    final letters = usesAtlas ? 'the atlas' : 'paragraphs';
    testWidgets('beside a minimap there is no text over the margin, with '
        'letters of $letters', (tester) async {
      final shown = ShownEditor(
        tester,
        options: EditorOptions(
          minimap: _kNoMinimap,
          overviewRulerLanes: 0,
          overviewRulerBorder: false,
          scrollbar: const EditorScrollbarOptions(
            vertical: .hidden,
            horizontal: .hidden,
          ),
        ),
      );
      shown.editor.viewModel.setSelections('test', const [
        Selection(1, 1, 4, 30),
      ]);
      await showWithRoom(tester, shown, usesAtlas: usesAtlas);
      final (size, options) = _narrow['a wide margin and a minimap']!;
      await narrow(tester, shown, (size, options));
      // The text of a wrong clip would be seen here, and in front of the margin.
      final EditorLayoutInfo(:contentLeft, :contentWidth) =
          shown.editor.view.layoutInfo;
      expect(contentLeft + contentWidth, lessThan(size.width));
      final pictures = <TestPicture>[];
      for (final left in const [0.0, 300.0]) {
        shown.scrollTo(left: left);
        await tester.pump();
        await repaint(tester);
        pictures.add(await _picture(tester));
      }
      expect(shown.layout.currentScrollLeft, 300);
      expect(pictures.first.isSameAs(pictures.last), isTrue);
    });
  }

  testWidgets('an editor without room for its parts paints nothing beside '
      'itself', (tester) async {
    await setWindow(tester);
    // No layout is narrower or less high than 5 pixels.
    const arrows = EditorScrollbarOptions(verticalHasArrows: true);
    const noArrows = EditorScrollbarOptions();
    final beside = <Object, Map<String, Rect>>{};
    for (final (size, scrollbar) in const [
      (Size(400, 0), noArrows),
      (Size(400, 0), arrows),
      (Size(400, 10), arrows),
      (Size(400, 3), noArrows),
      (Size(0, 240), noArrows),
      (Size(2, 3), noArrows),
    ]) {
      final shown = ShownEditor(
        tester,
        options: EditorOptions(
          glyphMargin: false,
          lineNumbers: .off,
          folding: false,
          lineDecorationsWidth: const .pixels(0),
          minimap: _kNoMinimap,
          scrollbar: scrollbar,
        ),
        overlayWidgetBuilder: _flood,
      )..size = size;
      shown.addOverlay(OverlayWidget(place: const .at(top: 0, left: 0)));
      await shown.show(at: _kPlace, key: UniqueKey());
      expect(shown.contentLeft, 0);
      final ink = _inkAround(await _picture(tester), size);
      if (ink.isNotEmpty) {
        beside[(size, scrollbar.verticalHasArrows)] = ink;
      }
    }
    expect(beside, isEmpty);
  });
}
