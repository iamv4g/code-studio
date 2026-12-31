@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_pairs.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_sheet.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/painted_baseline.dart';

import '../../../../support/atlas_pixels.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kSize = Size(600, 400);

/// Characters that the font draws as one glyph each
final _characters = [
  for (var i = 0x100; i < 0x1C0; i++) i,
  for (var i = 0x400; i < 0x460; i++) i,
];

/// A page, and then others with other characters.
final _text = [
  for (var i = 0; i < 2000; i++)
    'line $i ${String.fromCharCodes([for (var j = 0; j < 40; j++) _characters[(i * 7 + j) % _characters.length]])}',
].join('\n');

TestEditor _editor({double fontSize = 14, double pixelRatio = 1}) => TestEditor(
  _text,
  width: _kSize.width,
  height: _kSize.height,
  pixelRatio: pixelRatio,
  options: EditorOptions(fontSize: fontSize, lineHeight: 0),
);

/// One frame of a window with nothing but the editor.
void _paint(TestEditor editor, {double pixelRatio = 1}) {
  editor.view.render();
  _paintOnly(editor, pixelRatio: pixelRatio);
}

GlyphPairs _pairsOf(TestEditor editor) => .of(
  editor.editor.configuration.options.get(.fontInfo),
  isBold: false,
  isItalic: false,
  cell: 1,
  layout: (_, _) => throw UnimplementedError(),
);

void _paintOnly(TestEditor editor, {double pixelRatio = 1}) {
  final recorder = PictureRecorder();
  editor.view.textLayer.paintPlaced(
    Canvas(recorder),
    _kSize,
    TextPicture(place: (offset: .zero, scale: pixelRatio)),
  );
  recorder.endRecording().dispose();
}

Future<void> _fill() async {
  for (final atlas in GlyphAtlas.all.toList()) {
    await atlas.fill();
  }
}

void main() {
  // Before a test sets them
  final atFirst = (
    isEnabled: GlyphAtlas.isEnabled,
    fillsAlone: GlyphAtlas.fillsAlone,
    counts: (GlyphAtlas.pieceCount, GlyphAtlas.paragraphCount),
  );
  setUpAll(loadTestFont);

  test('it is used at first', () {
    expect(atFirst, (isEnabled: true, fillsAlone: true, counts: (0, 0)));
    final picture = TextPicture();
    expect(
      (picture.place, picture.draftPlace, picture.atlasScale),
      (null, null, null),
    );
    expect(
      (picture.isLikely, picture.isDraft, picture.hasAtlasLetters),
      (false, false, false),
    );
  });

  for (final ratio in [1.0, 1.25, 1.5, 1.75, 2.0, 3.0]) {
    for (final size in [9.0, 12.0, 13.0, 14.0, 17.0, 20.0]) {
      testWidgets('size $size with $ratio pixels for each point', (
        tester,
      ) async {
        await tester.runAsync(() async {
          for (final (scroll, place, isLight) in [
            (Offset.zero, Offset.zero, false),
            (const Offset(7, 5), Offset.zero, true),
            (const Offset(0, 3), const Offset(0.3, 0.7), false),
          ]) {
            final it = await compareAtlasPixels(
              fontFamily: kTestFontFamily,
              fontSize: size,
              ratio: ratio,
              scroll: scroll,
              place: place,
              isLight: isLight,
            );
            expect(it.isTrusted, isTrue);
            expect((it.pieces, it.paragraphs), (5, 0));
            // A pixel is rounded once more where two letters touch.
            expect(it.most, lessThanOrEqualTo(1), reason: '$place $it');
            expect(GlyphAtlas.all, isEmpty);
          }
        });
      });
    }
  }

  testWidgets('a letter of two glyphs stays a paragraph', (tester) async {
    await tester.runAsync(() async {
      for (final y in [0.0, 0.2, 0.4, 0.6, 0.8]) {
        final it = await compareAtlasPixels(
          fontFamily: kTestFontFamily,
          text: 'plain\n\u01CD \u022E\nplain',
          place: Offset(0, y),
        );
        expect((it.isTrusted, it.pieces, it.paragraphs), (true, 2, 1));
        expect(it.most, lessThanOrEqualTo(1), reason: '$y $it');
      }
    });
  });

  testWidgets('lines so low that their letters overlap', (tester) async {
    await tester.runAsync(() async {
      for (final height in [9.0, 12.0, 15.0]) {
        for (final ratio in [1.0, 1.25, 2.0]) {
          final it = await compareAtlasPixels(
            fontFamily: kTestFontFamily,
            lineHeight: height,
            ratio: ratio,
          );
          expect((it.isTrusted, it.pieces, it.paragraphs), (true, 5, 0));
          expect(it.most, lessThanOrEqualTo(1), reason: '$height $ratio $it');
        }
      }
    });
  });

  testWidgets('without a sheet all text comes from paragraphs', (tester) async {
    await tester.runAsync(() async {
      // Lost with the graphics device, or there never was one.
      for (final (lose, pieces) in [(true, 0), (false, 5)]) {
        final it = await compareAtlasPixels(
          fontFamily: kTestFontFamily,
          onFilled: (atlas) => lose ? atlas.dropAll() : null,
        );
        expect(it.lit, isPositive);
        expect((it.pieces, it.paragraphs), (pieces, 5 - pieces));
        expect(it.most, lessThanOrEqualTo(lose ? 0 : 1));
      }
    });
  });

  testWidgets(
    'two characters that change each other stay a paragraph',
    (tester) => tester.runAsync(() async {
      // The font lowers a backtick behind a capital letter and behind another one.
      for (final (text, isPlain) in [
        ('the `url` of a -> b != c', true),
        ('the `URL` of', false),
        ('``` dart', false),
      ]) {
        final it = await compareAtlasPixels(
          fontFamily: kTestFontFamily,
          text: text,
          runLength: 0,
        );
        expect(it.most, 0, reason: text);
        expect((it.pieces, it.paragraphs), isPlain ? (1, 0) : (0, 1));
      }
    }),
  );

  testWidgets(
    'settings of ligatures that turn something on have none',
    (tester) => tester.runAsync(() async {
      for (final settings in [
        '"liga" off, "calt" off, "calt" on',
        '"liga" off, "calt" off, "frac"',
      ]) {
        GlyphAtlas.pieceCount = GlyphAtlas.paragraphCount = 0;
        final it = await compareAtlasPixels(
          fontFamily: kTestFontFamily,
          ligatures: EditorFontLigatures(settings),
          text: 'a -> b != c === d 1/2',
          runLength: 0,
        );
        expect((it.most, it.isTrusted), (0, null), reason: settings);
      }
    }),
  );

  testWidgets(
    'a long text without a space stays a paragraph',
    (tester) => tester.runAsync(() async {
      // The engine puts its last letters several pixels beside their cells.
      for (final (text, column) in [
        ('абвгдежзик' * 1000, 9000),
        ('-' * 1200, 900),
      ]) {
        final it = await compareAtlasPixels(
          fontFamily: kTestFontFamily,
          fontSize: 12,
          text: text,
          runLength: 0,
          scroll: Offset((column * 7.2).floorToDouble(), 0),
        );
        expect(it.most, lessThanOrEqualTo(1));
      }
    }),
  );

  testWidgets(
    'a bold character is one of the same face in a bold font',
    (tester) => tester.runAsync(() async {
      // Each second character is bold.
      for (final (weight, isPlain) in [
        ('normal', true),
        ('bold', false),
        ('700', false),
      ]) {
        final it = await compareAtlasPixels(
          fontFamily: kTestFontFamily,
          fontWeight: weight,
          text: 'A`',
          runLength: 1,
        );
        expect(it.most, 0, reason: weight);
        expect((it.pieces, it.paragraphs), isPlain ? (1, 0) : (0, 1));
      }
    }),
  );

  testWidgets(
    'letters that say nothing about the engine come first',
    (tester) => tester.runAsync(() async {
      final it = await compareAtlasPixels(
        fontFamily: kTestFontFamily,
        text: 'abcdefghijklmnopqrst\nseen',
        runLength: 20,
        colors: const [Color(0x00000000), Color(0xFFFFFFFF)],
      );
      expect((it.isTrusted, it.pieces, it.paragraphs), (true, 2, 0));
      expect(it.most, lessThanOrEqualTo(1));
    }),
  );

  group('over many pictures', () {
    final limit = GlyphAtlas.maxByteCount, delay = GlyphAtlas.fillDelay;
    final keepTime = GlyphAtlas.keepTime;
    setUp(() {
      GlyphAtlas.keepTime = .zero;
      GlyphAtlas.fillDelay = .zero;
      GlyphAtlas.pieceCount = GlyphAtlas.paragraphCount = 0;
      GlyphSheet.count = 0;
    });
    tearDown(() {
      GlyphAtlas.maxByteCount = limit;
      GlyphAtlas.fillDelay = delay;
      GlyphAtlas.keepTime = keepTime;
      expect(GlyphAtlas.all, isEmpty, reason: 'all is released');
    });

    void test(String name, Future<void> Function() body) =>
        testWidgets(name, (tester) => tester.runAsync(body));

    test('two editors with one font share it until both are gone', () async {
      final one = _editor(), other = _editor();
      for (final it in [one, one, other]) {
        _paint(it);
      }
      await _fill();
      final atlas = GlyphAtlas.all.single;
      expect(atlas.slotCount, greaterThan(50));
      final made = GlyphSheet.count;
      GlyphAtlas.paragraphCount = 0;
      _paint(other);
      expect(GlyphAtlas.paragraphCount, 0);
      expect(GlyphSheet.count, made);
      one.dispose();
      expect(GlyphAtlas.all.single, atlas);
      expect(atlas.byteCount, isPositive);
      other.dispose();
      expect(atlas.byteCount, 0);
    });

    testWidgets('two editors in one frame both get what they need', (
      tester,
    ) async {
      final editors = [
        TestEditor('abc', pixelRatio: 1),
        TestEditor('xyz 123', pixelRatio: 1),
      ];
      // Both are painted in each frame, and the second one is not all there is.
      Future<void> frame() async {
        SchedulerBinding.instance.scheduleFrameCallback(
          (_) => editors.forEach(_paint),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }

      GlyphAtlas.fillsAlone = false;
      addTearDown(() => GlyphAtlas.fillsAlone = true);
      await frame();
      await frame();
      await tester.runAsync(_fill);
      GlyphAtlas.pieceCount = GlyphAtlas.paragraphCount = 0;
      await frame();
      expect((GlyphAtlas.pieceCount, GlyphAtlas.paragraphCount), (2, 0));
      for (final it in editors) {
        it.dispose();
      }
    });

    test('comes back after all images were lost', () async {
      final editor = _editor();
      for (var i = 0; i < 3; i++) {
        _paint(editor);
        await _fill();
      }
      final atlas = GlyphAtlas.all.single..dropAll();
      expect(atlas.byteCount, 0);
      GlyphAtlas.pieceCount = GlyphAtlas.paragraphCount = 0;
      _paint(editor);
      expect(GlyphAtlas.pieceCount, 0);
      expect(GlyphAtlas.paragraphCount, isPositive);
      await _fill();
      GlyphAtlas.paragraphCount = 0;
      _paint(editor);
      expect(GlyphAtlas.pieceCount, isPositive);
      expect(GlyphAtlas.paragraphCount, 0);
      editor.dispose();
    });

    test('a picture after another does not go above the limit', () async {
      GlyphAtlas.maxByteCount = 2500 << 10;
      final editor = _editor();
      _paint(editor);
      var most = 0;
      for (var page = 0; page < 30; page++) {
        editor.viewModel.viewLayout.setScrollPosition(
          .immediate,
          scrollTop: page * 380,
        );
        _paint(editor);
        _paint(editor);
        await _fill();
        final it = GlyphAtlas.all.single;
        most = it.byteCount > most ? it.byteCount : most;
      }
      expect(most, inInclusiveRange(1500 << 10, GlyphAtlas.maxByteCount));
      // What is needed now is there although much was dropped.
      GlyphAtlas.pieceCount = GlyphAtlas.paragraphCount = 0;
      _paint(editor);
      expect(GlyphAtlas.pieceCount, greaterThan(GlyphAtlas.paragraphCount));
      editor.dispose();
    });

    test('looks as before with less room than one picture needs', () async {
      GlyphAtlas.maxByteCount = 200 << 10;
      final it = await compareAtlasPixels(
        fontFamily: kTestFontFamily,
        // The first line needs little and the others much.
        text: 'aaaa bbbb\n$_text',
        runLength: 4,
      );
      expect(it.pieces, isPositive);
      expect(it.paragraphs, isPositive);
      expect(it.most, lessThanOrEqualTo(1));
    });

    test(
      'a page that needs too much does not make images again and again',
      () async {
        GlyphAtlas.keepTime = const Duration(minutes: 1);
        GlyphAtlas.maxByteCount = 300 << 10;
        final editor = _editor();
        _paint(editor);
        GlyphSheet.count = 0;
        for (var i = 0; i < 40; i++) {
          editor.viewModel.viewLayout.setScrollPosition(
            .immediate,
            scrollTop: i * 60,
          );
          _paint(editor);
          await _fill();
        }
        expect(GlyphSheet.count, inInclusiveRange(1, 12));
        // Later they make room for what is needed then.
        GlyphAtlas.keepTime = .zero;
        GlyphSheet.count = 0;
        _paint(editor);
        _paint(editor);
        await _fill();
        expect(GlyphSheet.count, isPositive);
        editor.dispose();
      },
    );

    test('large letters come in smaller images', () async {
      for (final size in [64.0, 100.0]) {
        final editor = _editor(fontSize: size, pixelRatio: 2);
        for (var i = 0; i < 8; i++) {
          _paint(editor, pixelRatio: 2);
          await _fill();
        }
        expect(
          GlyphAtlas.all.single.byteCount,
          inInclusiveRange(1, GlyphAtlas.maxByteCount),
        );
        editor.dispose();
      }
    });

    test('small images become one without what they do not need', () async {
      final editor = TestEditor('', pixelRatio: 1);
      _paint(editor);
      for (var i = 0; i < 30; i++) {
        // Each brings one letter, and an accent that needs more room.
        editor.model.setValue(String.fromCharCodes([0x61 + i % 26, 0x7C]));
        _paint(editor);
        await _fill();
      }
      final atlas = GlyphAtlas.all.single;
      expect(atlas.byteCounts.length, lessThan(12));
      expect(atlas.slotCount, lessThanOrEqualTo(27 * 4));
      editor.dispose();
    });

    test('stays below each limit while small images are joined', () async {
      final random = math.Random(1);
      for (var limit = 100 << 10; limit < 800 << 10; limit += 50 << 10) {
        GlyphAtlas.maxByteCount = limit;
        final editor = TestEditor('', pixelRatio: 1);
        _paint(editor);
        for (var i = 0; i < 60; i++) {
          // Mostly one new letter, and now and then many
          editor.model.setValue(
            String.fromCharCodes([
              for (var n = i % 7 == 6 ? 40 : 1; n > 0; n--)
                0xC0 + random.nextInt(0x180),
            ]),
          );
          _paint(editor);
          await _fill();
          final atlas = GlyphAtlas.all.single;
          expect(atlas.isTrusted, isNot(isFalse));
          expect(atlas.byteCount, lessThanOrEqualTo(limit));
        }
        editor.dispose();
      }
    });

    test('keeps no editor that is closed', () async {
      TestEditor? first = _editor();
      _paint(first);
      _paint(first);
      final second = _editor();
      _paint(second);
      await _fill();
      final model = WeakReference<Object>(first.model);
      first.dispose();
      first = null;
      final other = <List<int>>[];
      for (var i = 0; i < 500 && model.target != null; i++) {
        other.add(.filled(200000, i));
        if (other.length > 60) {
          other.clear();
        }
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(model.target, isNull);
      expect(GlyphAtlas.all.single.byteCount, isPositive);
      second.dispose();
    });

    test('has none for an editor that is closed', () async {
      final editor = _editor();
      _paint(editor);
      expect(GlyphAtlas.all, hasLength(1));
      editor.dispose();
      expect(GlyphAtlas.all, isEmpty);
      _paintOnly(editor);
      expect(GlyphAtlas.all, isEmpty);
    });

    test('steps of the zoom make no images and leave none', () async {
      final editor = _editor();
      for (var i = 0; i < 3; i++) {
        _paint(editor);
        await _fill();
      }
      expect(GlyphSheet.count, isPositive);
      GlyphSheet.count = 0;
      GlyphAtlas.fillDelay = delay;
      for (var size = 15.0; size < 40; size++) {
        editor.editor.updateOptions(EditorOptions(fontSize: size));
        // Also when something is typed at a step.
        _paint(editor);
        _paint(editor);
        // It would begin by itself.
        await Future<void>.delayed(const Duration(milliseconds: 5));
        expect(GlyphAtlas.all.single.byteCount, 0);
      }
      expect(GlyphSheet.count, 0);
      editor.dispose();
    });

    test('themes one after another stay below the limit', () async {
      GlyphAtlas.maxByteCount = 1 << 20;
      final editor = _editor();
      for (var i = 0; i < 40; i++) {
        final color = (0x101010 + i * 0x050301).toRadixString(16);
        editor.changeTheme(.dark, colors: {'editor.foreground': '#$color'});
        _paint(editor);
        _paint(editor);
        await _fill();
        expect(
          GlyphAtlas.all.single.byteCount,
          inInclusiveRange(1, GlyphAtlas.maxByteCount),
        );
      }
      editor.dispose();
    });

    test('begins anew when the fonts are others', () async {
      final editor = _editor();
      _paint(editor);
      _paint(editor);
      await _fill();
      final before = GlyphAtlas.all.single;
      final pairs = _pairsOf(editor);
      expect(_pairsOf(editor), same(pairs));
      await PaintingBinding.instance.handleSystemMessage({
        'type': 'fontsChange',
      });
      _paint(editor);
      expect(GlyphAtlas.all.single, isNot(before));
      expect(before.byteCount, 0);
      expect(_pairsOf(editor), isNot(same(pairs)));
      editor.dispose();
    });

    group('without an editor', () {
      const style = (color: Color(0xFFFFFFFF), isBold: false, isItalic: false);
      Paragraph layout(String text, {Color color = const Color(0xFFFFFFFF)}) =>
          (ParagraphBuilder(ParagraphStyle(fontFamily: kTestFontFamily))
                ..pushStyle(TextStyle(color: color, fontSize: 14))
                ..addText(text))
              .build()
            ..layout(const ParagraphConstraints(width: double.infinity));

      GlyphAtlas acquire(
        Paragraph Function(String character) layoutOf, {
        Paragraph Function(String character)? cellOf,
        EditorOptions? options,
        void Function(String text, GlyphStyle style)? onLayout,
      }) {
        final editor = TestEditor('', pixelRatio: 1, options: options);
        final paragraph = (cellOf ?? layout)('x');
        final atlas = GlyphAtlas.acquire(
          editor.editor.configuration.options.get(.fontInfo),
          cell: paragraph.maxIntrinsicWidth,
          ascent: paragraph.alphabeticBaseline,
          descent: paragraph.height - paragraph.alphabeticBaseline,
          layout: (text, style) {
            onLayout?.call(text, style);
            return layoutOf(text);
          },
        );
        editor.dispose();
        paragraph.dispose();
        return atlas;
      }

      Future<(GlyphAtlas, bool)> draw(
        Paragraph Function(String character) layoutOf,
      ) async {
        final atlas = acquire(layoutOf);
        final glyphs = GridGlyphs([('abc', style)]);
        var isDrawn = false;
        for (var i = 0; i < 3; i++) {
          final canvas = Canvas(PictureRecorder());
          final picture = TextPicture(place: (offset: .zero, scale: 1));
          isDrawn =
              atlas.begin(canvas, picture) &&
              atlas.add(glyphs, const Offset(3, 20.2));
          if (atlas.isTrusted != false) {
            atlas.end();
          }
          await atlas.fill();
        }
        return (atlas, isDrawn);
      }

      test('draws what looks as the engine draws it', () async {
        final (atlas, isDrawn) = await draw(layout);
        expect((isDrawn, atlas.isTrusted), (true, true));
        atlas.release();
      });

      test('is left alone if the engine draws in another way', () async {
        var count = 0;
        final (atlas, isDrawn) = await draw(
          // The first letters alone are those for the image that is looked at.
          (it) => layout(
            it,
            color: Color(
              it.length > 1 || count++ < 16 ? 0xFFFFFFFF : 0xFFFF0000,
            ),
          ),
        );
        expect((isDrawn, atlas.isTrusted, atlas.byteCount), (false, false, 0));
        atlas.release();
      });

      test('a fault is told once and ends it', () async {
        final errors = <FlutterErrorDetails>[];
        final before = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = before);
        final (atlas, isDrawn) = await draw(
          (it) => it.length == 1 ? throw StateError('a fault') : layout(it),
        );
        FlutterError.onError = before;
        expect((isDrawn, atlas.isTrusted, atlas.byteCount), (false, false, 0));
        expect(errors.single.exception, isStateError);
        atlas.release();
      });

      test('forgets a picture that an error has ended', () async {
        final (atlas, isDrawn) = await draw(layout);
        expect(isDrawn, isTrue);
        Future<List<int>> pictureOf(String text, double y) async {
          final recorder = PictureRecorder();
          final picture = TextPicture(place: (offset: .zero, scale: 1));
          expect(atlas.begin(Canvas(recorder), picture), isTrue);
          expect(atlas.add(GridGlyphs([(text, style)]), Offset(3, y)), isTrue);
          atlas.end();
          final image = await recorder.endRecording().toImage(60, 60);
          final data = await image.toByteData();
          image.dispose();
          return data!.buffer.asUint8List();
        }

        final expected = await pictureOf('a', 50);
        atlas.begin(
          Canvas(PictureRecorder()),
          TextPicture(place: (offset: .zero, scale: 1)),
        );
        atlas.add(GridGlyphs([('bc', style)]), const Offset(3, 20));
        expect(await pictureOf('a', 50), expected);
        atlas.release();
      });

      /// Draws [runs] with [atlas], and what [paragraph] is in the same place.
      Future<(List<int>?, List<int>)> compare(
        GlyphAtlas atlas,
        List<(String, GlyphStyle)> runs,
        Paragraph paragraph,
      ) async {
        Future<List<int>> look(void Function(Canvas canvas) paint) async {
          final recorder = PictureRecorder();
          paint(Canvas(recorder));
          final picture = recorder.endRecording();
          final image = await picture.toImage(120, 60);
          final data = await image.toByteData();
          image.dispose();
          picture.dispose();
          return data!.buffer.asUint8List();
        }

        var isDrawn = false;
        final some = await look((canvas) {
          atlas.begin(canvas, TextPicture(place: (offset: .zero, scale: 1)));
          isDrawn = atlas.add(GridGlyphs(runs), const Offset(3, 30.4));
          atlas.end();
        });
        final others = await look(
          (canvas) => canvas.drawParagraph(
            paragraph,
            Offset(3, 30.4 - paragraph.paintedBaseline),
          ),
        );
        paragraph.dispose();
        return (isDrawn ? some : null, others);
      }

      test('how far up a font reaches does not move its letters', () async {
        // Letters of another font that does not reach up as far
        Paragraph layOut(String text) {
          final builder = ParagraphBuilder(
            ParagraphStyle(fontFamily: kTestFontFamily),
          );
          for (final it in text.split('')) {
            builder
              ..pushStyle(
                TextStyle(
                  color: const Color(0xFFFFFFFF),
                  fontSize: 14,
                  height: 'abc'.contains(it) ? 1.1 : null,
                ),
              )
              ..addText(it)
              ..pop();
          }
          return builder.build()
            ..layout(const ParagraphConstraints(width: double.infinity));
        }

        final (atlas, _) = await draw(layOut);
        for (final text in ['abc', 'ab c', 'abc\u00A0']) {
          for (var i = 0; i < 2; i++) {
            await compare(atlas, [(text, style)], layOut(text));
            await atlas.fill();
          }
          final (some, others) = await compare(atlas, [
            (text, style),
          ], layOut(text));
          expect(some, isNotNull, reason: text);
          expect(listEquals(some, others), isTrue, reason: text);
        }
        atlas.release();
      });

      test('pairs that are missing alone are asked for', () async {
        final (atlas, _) = await draw(layout);
        // At both columns, so that only what they do to each other is not known
        for (final text in ['é', ' a']) {
          for (var i = 0; i < 2; i++) {
            await compare(atlas, [(text, style)], layout(text));
            await atlas.fill();
          }
        }
        // Nothing but the picture itself asks for it.
        List<int>? some;
        var count = 0;
        while (some == null && count++ < 200) {
          final (it, others) = await compare(atlas, [
            ('éa', style),
          ], layout('éa'));
          some = it;
          if (it == null) {
            expect(count == 1 || GlyphAtlas.all.isNotEmpty, isTrue);
            await Future<void>.delayed(const Duration(milliseconds: 5));
          } else {
            expect(listEquals(it, others), isTrue);
          }
        }
        expect(some, isNotNull);
        expect(count, greaterThan(1));
        atlas.release();
      });

      test('leaves no image when it is released on the way', () async {
        GlyphAtlas.fillsAlone = false;
        addTearDown(() => GlyphAtlas.fillsAlone = true);
        var open = 0;
        Image.onCreate = (_) => open++;
        Image.onDispose = (_) => open--;
        addTearDown(() => Image.onCreate = Image.onDispose = null);
        // After each image: those of the pairs, of the check and of the letters
        var isDone = false;
        for (var parts = 0; !isDone; parts++) {
          GlyphPairs.forgetAll();
          final atlas = acquire(layout);
          for (var i = 0; i < 2; i++) {
            atlas.begin(
              Canvas(PictureRecorder()),
              TextPicture(place: (offset: .zero, scale: 1)),
            );
            atlas.add(GridGlyphs([('xyz', style)]), const Offset(3, 30.2));
            atlas.end();
          }
          var count = 0;
          Image.onCreate = (_) {
            open++;
            if (count++ == parts) {
              atlas.release();
            }
          };
          await atlas.fill();
          isDone = count <= parts;
          if (isDone) {
            atlas.release();
          }
          expect((open, atlas.byteCount), (0, 0), reason: '$parts');
        }
      });

      test('is a little soft only where its place is not certain', () async {
        final (atlas, _) = await draw(layout);

        /// The text, moved by [dx] after it was painted
        Future<List<int>> look(double dx, {required bool isLikely}) async {
          final recorder = PictureRecorder();
          atlas.begin(
            Canvas(recorder),
            TextPicture(place: (offset: .zero, scale: 1), isLikely: isLikely),
          );
          atlas.add(GridGlyphs([('abc', style)]), const Offset(3, 30.2));
          atlas.end();
          final picture = recorder.endRecording();
          final moved = PictureRecorder();
          Canvas(moved)
            ..translate(dx, 0)
            ..drawPicture(picture);
          final image = await moved.endRecording().toImage(60, 60);
          final data = await image.toByteData();
          image.dispose();
          picture.dispose();
          return data!.buffer.asUint8List();
        }

        expect(await look(0, isLikely: true), await look(0, isLikely: false));
        expect(
          listEquals(
            await look(0.5, isLikely: true),
            await look(0.5, isLikely: false),
          ),
          isFalse,
        );
        atlas.release();
      });

      group('one picture after another', () {
        setUp(() {
          GlyphAtlas.fillsAlone = false;
          GlyphPairs.forgetAll();
        });
        tearDown(() => GlyphAtlas.fillsAlone = true);

        TextPicture pictureAtRest() =>
            TextPicture(place: (offset: .zero, scale: 1));

        /// Whether all of [texts] come from [atlas] in one picture. What is missing
        /// is asked for.
        bool paint(
          GlyphAtlas atlas,
          Iterable<GridGlyphs> texts, {
          double x = 3,
          double y = 30.2,
          TextPicture? picture,
        }) {
          atlas.begin(Canvas(PictureRecorder()), picture ?? pictureAtRest());
          var result = true;
          for (final it in texts) {
            result = atlas.add(it, Offset(x, y)) && result;
          }
          atlas.end();
          return result;
        }

        GridGlyphs plain(String text) => GridGlyphs([(text, style)]);

        /// Asks for [text] at the four places in a pixel, and gets it.
        Future<void> get(GlyphAtlas atlas, String text) async {
          atlas.begin(Canvas(PictureRecorder()), pictureAtRest());
          for (final x in const [3.0, 3.25, 3.5, 3.75]) {
            atlas.add(plain(text), Offset(x, 30.2));
          }
          atlas.end();
          await atlas.fill();
        }

        /// Expects that [glyphs] come from [atlas] and look as [paragraph].
        Future<void> expectSame(
          GlyphAtlas atlas,
          GridGlyphs glyphs,
          Paragraph paragraph, {
          Offset origin = const Offset(3, 30.2),
          Offset scroll = .zero,
        }) async {
          Future<List<int>> look(void Function(Canvas canvas) paint) async {
            final recorder = PictureRecorder();
            paint(Canvas(recorder)..translate(scroll.dx, scroll.dy));
            final image = await recorder.endRecording().toImage(120, 60);
            final data = await image.toByteData();
            image.dispose();
            return data!.buffer.asUint8List();
          }

          final some = await look((canvas) {
            atlas.begin(canvas, pictureAtRest());
            expect(atlas.add(glyphs, origin), isTrue);
            atlas.end();
          });
          final other = await look(
            (canvas) => canvas.drawParagraph(
              paragraph,
              origin.translate(0, -paragraph.paintedBaseline),
            ),
          );
          paragraph.dispose();
          expect(other, contains(isPositive));
          expect(listEquals(some, other), isTrue);
        }

        test('a letter comes at its four places, and no other', () async {
          final atlas = acquire(layout);
          expect(paint(atlas, [plain('a')], x: 3.25), isFalse);
          await atlas.fill();
          expect(atlas.slotCount, 4);
          final glyphs = plain('a');
          // Also just where the next place begins
          for (final x in const [3.0, 3.25, 3.5, 3.75, 9.5, 3.125, 3.875]) {
            await expectSame(
              atlas,
              glyphs,
              layout('a'),
              origin: Offset(x, 30.2),
            );
          }
          expect(paint(atlas, [plain('b')]), isFalse);
          atlas.release();
        });

        test('a canvas that is moved', () async {
          final atlas = acquire(layout);
          for (var i = 0; i < 2; i++) {
            for (final x in const [3.0, 3.5]) {
              paint(atlas, [plain('abc')], x: x);
              await atlas.fill();
            }
          }
          for (final scroll in const [
            Offset(2.5, 0),
            Offset(0, 3.4),
            // Down with its line, and up without it
            Offset(0, 3.54),
            Offset(-1, -7.4),
          ]) {
            await expectSame(
              atlas,
              plain('abc'),
              layout('abc'),
              scroll: scroll,
            );
          }
          atlas.release();
        });

        test('a letter that is higher than its font', () async {
          Paragraph layOut(String text) {
            final size = switch (text) {
              'l' => 24.0,
              'L' => 60.0,
              _ => 14.0,
            };
            return (ParagraphBuilder(
                    ParagraphStyle(fontFamily: kTestFontFamily),
                  )
                  ..pushStyle(
                    TextStyle(color: const Color(0xFFFFFFFF), fontSize: size),
                  )
                  ..addText(text))
                .build()
              ..layout(const ParagraphConstraints(width: double.infinity));
          }

          final atlas = acquire(layOut);
          await get(atlas, 'l');
          await expectSame(atlas, plain('l'), layOut('l'));
          final picture = pictureAtRest();
          expect(paint(atlas, [plain('L')], picture: picture), isFalse);
          expect(picture.atlasScale, 1, reason: 'it could come');
          await atlas.fill();
          final again = pictureAtRest();
          expect(paint(atlas, [plain('L')], picture: again), isFalse);
          expect(again.atlasScale, isNull, reason: 'it never comes');
          final made = GlyphSheet.count;
          await atlas.fill();
          expect(GlyphSheet.count, made);
          atlas.release();
        });

        test('begins only where its letters fit', () {
          final atlas = acquire(layout);
          for (final (place, isRight) in <(PixelPlace?, bool)>[
            (null, false),
            ((offset: .zero, scale: 2), false),
            ((offset: .zero, scale: 1), true),
          ]) {
            expect(
              atlas.begin(Canvas(PictureRecorder()), TextPicture(place: place)),
              isRight,
            );
          }
          atlas.release();
          return Future.value();
        });

        test('a line between two pixels', () async {
          final atlas = acquire(layout);
          const between = 20.5;
          atlas.begin(Canvas(PictureRecorder()), pictureAtRest());
          expect(atlas.settle(between), between, reason: 'nobody knows yet');
          atlas.end();
          await get(atlas, 'a');
          for (final (y, isThere) in [
            (between, false),
            (between - 0.0005, false),
            (between + 0.0005, false),
            (between - 0.01, true),
            (between + 0.01, true),
          ]) {
            final picture = pictureAtRest();
            expect(paint(atlas, [plain('a')], y: y, picture: picture), isThere);
            expect(picture.hasAtlasLetters, isThere);
          }
          // Down as in the engine, or to the side where it is.
          for (final (off, side) in [(0.0, 1), (0.0005, 1), (-0.0005, -1)]) {
            final y = between + off;
            expect(
              atlas.settle(y) - y,
              moreOrLessEquals(side / 64),
              reason: '$off',
            );
          }
          atlas.release();
        });

        test('spaces need no letter', () async {
          final atlas = acquire(layout);
          paint(atlas, [plain('  ')]);
          await atlas.fill();
          expect(paint(atlas, [plain('  ')]), isTrue);
          expect(atlas.slotCount, 0);
          atlas.release();
        });

        test('the first picture asks for nothing', () async {
          GlyphAtlas.fillsAlone = true;
          final atlas = acquire(layout);
          Future<void> wait() =>
              Future<void>.delayed(const Duration(milliseconds: 30));
          for (var i = 0; i < 3; i++) {
            paint(atlas, const []);
          }
          await wait();
          expect(atlas.isTrusted, isNull, reason: 'there was no text');
          atlas.release();

          final other = acquire(layout);
          paint(other, [plain('a')]);
          await wait();
          expect(other.isTrusted, isNull);
          paint(other, [plain('a')]);
          for (var i = 0; i < 200 && other.slotCount == 0; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
          expect(other.slotCount, 4);
          other.release();
        });

        testWidgets('only what the last frame needed', (tester) async {
          final atlas = acquire(layout);
          for (final texts in [
            ['a'],
            ['b', 'c'],
          ]) {
            // As two editors in one frame
            SchedulerBinding.instance.scheduleFrameCallback((_) {
              for (final it in texts) {
                paint(atlas, [plain(it)]);
              }
            });
            await tester.pump(const Duration(milliseconds: 16));
          }
          await tester.runAsync(atlas.fill);
          expect(atlas.slotCount, 8);
          atlas.release();
        });

        test('what was not needed for the longest time goes', () async {
          final atlas = acquire(layout);
          await get(atlas, 'a');
          final size = atlas.byteCount;
          GlyphAtlas.maxByteCount = 4 * size;
          for (final it in ['b', 'c', 'd']) {
            await get(atlas, it);
          }
          expect(atlas.byteCounts, [size, size, size, size]);
          expect(paint(atlas, [plain('a')]), isTrue);
          await get(atlas, 'e');
          expect(atlas.byteCounts, [size, size, size, size]);
          expect(
            [
              for (final it in 'abcde'.split('')) paint(atlas, [plain(it)]),
            ],
            [true, false, true, true, true],
          );
          atlas.release();
        });

        test('what was needed a moment ago stays', () async {
          final atlas = acquire(layout);
          await get(atlas, 'a');
          GlyphAtlas.maxByteCount = 4 * atlas.byteCount;
          for (final it in ['b', 'c', 'd']) {
            await get(atlas, it);
          }
          GlyphAtlas.keepTime = const Duration(seconds: 2);
          await Future<void>.delayed(const Duration(milliseconds: 1100));
          final four = [for (final it in 'abcd'.split('')) plain(it)];
          expect(paint(atlas, four), isTrue);
          await get(atlas, 'e');
          expect(paint(atlas, four), isTrue);
          expect(paint(atlas, [plain('e')]), isFalse);
          atlas.release();
        });

        test('an image has a quarter of the room or one letter', () async {
          for (final (limit, images) in [
            (0.5, <int>[]),
            (2.0, [1, 1]),
            (4.0, [1, 1, 1, 1]),
            (8.0, [2, 2]),
          ]) {
            GlyphAtlas.maxByteCount = 4 << 20;
            final atlas = acquire(layout);
            await get(atlas, 'a');
            final slot = atlas.byteCount ~/ 4;
            atlas.dropAll();
            GlyphAtlas.maxByteCount = (limit * slot).toInt();
            await get(atlas, 'a');
            expect(atlas.byteCounts, [for (final it in images) it * slot]);
            atlas.release();
          }
        });

        test('six small images and a new one become one', () async {
          final atlas = acquire(layout);
          await get(atlas, 'é');
          final counts = <int>[];
          for (final it in 'abcdefg'.split('')) {
            await get(atlas, it);
            counts.add(atlas.byteCounts.length);
          }
          // That of the letter with a mark has another height.
          expect(counts, [2, 3, 4, 5, 6, 7, 2]);
          expect(atlas.slotCount, 8 * 4);
          for (final it in 'éabcdefg'.split('')) {
            await expectSame(atlas, plain(it), layout(it));
          }
          atlas.release();
        });

        test('they become none that is too large', () async {
          final atlas = acquire(layout);
          await get(atlas, 'a');
          final size = atlas.byteCount;
          GlyphAtlas.maxByteCount = 16 * size;
          for (final it in 'bcdefg'.split('')) {
            await get(atlas, it);
          }
          expect(atlas.byteCounts, [size, size, size, 4 * size]);
          atlas.release();
        });

        test('each face has its own pairs', () async {
          for (final weight in ['normal', 'bold', '700']) {
            for (final isBold in [false, true]) {
              for (final isItalic in [false, true]) {
                GlyphPairs.forgetAll();
                final faces = <(bool, bool)>{};
                final atlas = acquire(
                  layout,
                  options: EditorOptions(fontWeight: weight),
                  onLayout: (text, style) {
                    if (text.length > 1) {
                      faces.add((style.isBold, style.isItalic));
                    }
                  },
                );
                paint(atlas, [
                  GridGlyphs([
                    ('ab', (color: null, isBold: isBold, isItalic: isItalic)),
                  ]),
                ]);
                await atlas.fill();
                expect(faces, {(isBold && weight == 'normal', isItalic)});
                atlas.release();
              }
            }
          }
        });

        test('a text goes from one font to another', () async {
          Paragraph Function(String) sized(double Function(String) sizeOf) =>
              (text) =>
                  (ParagraphBuilder(ParagraphStyle(fontFamily: kTestFontFamily))
                        ..pushStyle(
                          TextStyle(
                            color: const Color(0xFFFFFFFF),
                            fontSize: sizeOf(text),
                          ),
                        )
                        ..addText(text))
                      .build()
                    ..layout(
                      const ParagraphConstraints(width: double.infinity),
                    );
          final other = sized((_) => 13);
          final atlases = [
            // Two letters beside each other look different from alone.
            acquire(
              sized((text) => text.length > 1 ? 15 : 14),
              options: EditorOptions(fontSize: 15),
            ),
            acquire(layout, options: EditorOptions(fontSize: 14)),
            acquire(other, cellOf: other, options: EditorOptions(fontSize: 13)),
          ];
          final glyphs = plain('ab');
          for (final it in atlases) {
            for (var i = 0; i < 2; i++) {
              paint(it, [plain('ab')]);
              await it.fill();
            }
            // One font has the same ones in all sizes.
            GlyphPairs.forgetAll();
          }
          expect(paint(atlases[0], [glyphs]), isFalse);
          await expectSame(atlases[1], glyphs, layout('ab'));
          await expectSame(atlases[2], glyphs, other('ab'));
          for (final it in atlases) {
            it.release();
          }
        });

        test('the first character behind the usual ones', () async {
          final atlas = acquire(layout);
          await get(atlas, '\u0080');
          await get(atlas, '\u007F');
          paint(atlas, [plain('\u007F'), plain('\u0080')]);
          expect(atlas.isTrusted, isTrue);
          atlas.release();
        });

        test('a text that is too long for its small errors', () async {
          final atlas = acquire(layout);
          for (final (length, isThere) in [
            (GlyphAtlas.maxLength, true),
            (GlyphAtlas.maxLength + 1, false),
          ]) {
            final glyphs = plain('a' * length);
            for (var i = 0; i < 2; i++) {
              paint(atlas, [glyphs]);
              await atlas.fill();
            }
            final picture = pictureAtRest();
            expect(paint(atlas, [glyphs], picture: picture), isThere);
            expect(picture.atlasScale, isThere ? 1 : isNull);
          }
          atlas.release();
        });
      });

      test('asks again after an image failed', () async {
        var count = 0;
        final (atlas, isDrawn) = await draw(
          (it) => it.length == 1 && count++ == 0
              ? throw Exception('no graphics')
              : layout(it),
        );
        expect((isDrawn, atlas.isTrusted), (true, true));
        atlas.release();
      });
    });
  });
}
