import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';

import '../../../../support/atlas_pixels.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _size = Size(600, 400);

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
  width: _size.width,
  height: _size.height,
  pixelRatio: pixelRatio,
  options: EditorOptions(fontSize: fontSize, lineHeight: 0),
);

/// One frame of a window with nothing but the editor.
void _paint(TestEditor editor, {double pixelRatio = 1}) {
  editor.view.render();
  final recorder = PictureRecorder();
  GlyphAtlas.place = (offset: .zero, scale: pixelRatio);
  editor.view.textLayer.paint(Canvas(recorder), _size);
  GlyphAtlas.place = null;
  recorder.endRecording().dispose();
}

Future<void> _fill() async {
  for (final atlas in GlyphAtlas.all.toList()) {
    await atlas.fill();
  }
}

void main() {
  setUpAll(loadTestFont);
  final limit = GlyphAtlas.maxByteCount, delay = GlyphAtlas.fillDelay;
  setUp(() {
    GlyphAtlas.isEnabled = true;
    GlyphAtlas.fillDelay = .zero;
    GlyphAtlas.pieceCount = GlyphAtlas.paragraphCount = 0;
    GlyphAtlas.sheetsMade = 0;
  });
  tearDown(() {
    GlyphAtlas.isEnabled = false;
    GlyphAtlas.maxByteCount = limit;
    GlyphAtlas.fillDelay = delay;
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
    final made = GlyphAtlas.sheetsMade;
    GlyphAtlas.paragraphCount = 0;
    _paint(other);
    expect(GlyphAtlas.paragraphCount, 0);
    expect(GlyphAtlas.sheetsMade, made);
    one.dispose();
    expect(GlyphAtlas.all.single, atlas);
    expect(atlas.byteCount, isPositive);
    other.dispose();
    expect(atlas.byteCount, 0);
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
    GlyphAtlas.maxByteCount = 60 << 10;
    final it = await compareAtlasPixels(fontFamily: kTestFontFamily);
    expect(it.paragraphs, isPositive);
    expect(it.most, lessThanOrEqualTo(16));
    GlyphAtlas.isEnabled = true;
  });

  test('steps of the zoom make no images and leave none', () async {
    final editor = _editor();
    for (var i = 0; i < 3; i++) {
      _paint(editor);
      await _fill();
    }
    expect(GlyphAtlas.sheetsMade, isPositive);
    GlyphAtlas.sheetsMade = 0;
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
    expect(GlyphAtlas.sheetsMade, 0);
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
    await PaintingBinding.instance.handleSystemMessage({'type': 'fontsChange'});
    _paint(editor);
    expect(GlyphAtlas.all.single, isNot(before));
    expect(before.byteCount, 0);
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

    Future<(GlyphAtlas, bool)> draw(
      Paragraph Function(String character) layoutOf,
    ) async {
      final editor = _editor();
      final paragraph = layout('x');
      final atlas = GlyphAtlas.acquire(
        editor.editor.configuration.options.get(.fontInfo),
        cell: paragraph.maxIntrinsicWidth,
        ascent: paragraph.alphabeticBaseline,
        descent: paragraph.height - paragraph.alphabeticBaseline,
        reported: paragraph.alphabeticBaseline,
        layout: (text, _) => layoutOf(text),
      );
      editor.dispose();
      final glyphs = GridGlyphs([('abc', style)]);
      var isDrawn = false;
      for (var i = 0; i < 3; i++) {
        final canvas = Canvas(PictureRecorder());
        GlyphAtlas.place = (offset: .zero, scale: 1);
        isDrawn =
            atlas.begin(canvas) && atlas.add(glyphs, const Offset(3, 20.2));
        if (atlas.isTrusted != false) {
          atlas.end();
        }
        GlyphAtlas.place = null;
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
        // Those for the sheet are the first ones.
        (it) => layout(it, color: Color(count++ < 3 ? 0xFFFFFFFF : 0xFFFF0000)),
      );
      expect((isDrawn, atlas.isTrusted, atlas.byteCount), (false, false, 0));
      atlas.release();
    });

    test('asks again after an image failed', () async {
      var count = 0;
      final (atlas, isDrawn) = await draw(
        (it) => count++ == 0 ? throw Exception('no graphics') : layout(it),
      );
      expect((isDrawn, atlas.isTrusted), (true, true));
      atlas.release();
    });
  });
}
