@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart' show EditorOptions, FontInfo;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_pairs.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_sheet.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kSize = 14.0;

const _kWhite = Color(0xFFFFFFFF);

Paragraph _layOut(
  String text, {
  double size = _kSize,
  String? family,
  Color? color = _kWhite,
}) =>
    (ParagraphBuilder(ParagraphStyle(fontFamily: family ?? kTestFontFamily))
          ..pushStyle(
            TextStyle(
              color: color,
              fontSize: size,
              fontFeatures: const [.disable('liga'), .disable('calt')],
            ),
          )
          ..addText(text))
        .build()
      ..layout(const ParagraphConstraints(width: double.infinity));

GlyphPairs _pairs(
  Paragraph Function(String text, GlyphStyle style) layout, {
  double cell = _kSize * 0.6,
}) => GlyphPairs(cell: cell, layout: layout, isBold: false, isItalic: false);

void main() {
  setUpAll(loadTestFont);

  var openImages = 0;
  setUp(() {
    openImages = 0;
    Image.onCreate = (_) => openImages++;
    Image.onDispose = (_) => openImages--;
  });
  tearDown(() => Image.onCreate = Image.onDispose = null);

  void test(String name, Future<void> Function() body) =>
      testWidgets(name, (tester) => tester.runAsync(body));

  bool? ask(GlyphPairs pairs, String text) =>
      pairs.areSame(text.codeUnitAt(0), text.codeUnitAt(1));

  /// Asks for each two characters of ASCII. Returns those that are different.
  Future<List<String>> askForAll(GlyphPairs pairs) async {
    final all = [
      for (var first = 0x20; first < 0x7F; first++)
        for (var second = 0x20; second < 0x7F; second++)
          String.fromCharCodes([first, second]),
    ];
    expect(all.map((it) => ask(pairs, it)), everyElement(isNull));
    expect(pairs.hasWanted, isTrue);
    await pairs.compare();
    expect(all.map((it) => ask(pairs, it)), everyElement(isNotNull));
    expect(pairs.hasWanted, isFalse);
    return [
      for (final it in all)
        if (ask(pairs, it) == false) it,
    ];
  }

  test('finds what the font draws in another way', () async {
    for (final size in [_kSize, 31.0, 8.0]) {
      final pairs = _pairs(
        (text, style) => _layOut(text, size: size, color: style.color),
        cell: size * 0.6,
      );
      final different = await askForAll(pairs);
      // The font lowers a backtick behind a capital letter and another backtick.
      expect(different, [
        for (var i = 0; i < 26; i++) '${String.fromCharCode(0x41 + i)}`',
        '``',
      ]);
      expect(pairs.hasWanted, isFalse);
      expect(openImages, 0);
    }
  });

  test('looks at others when they are needed', () async {
    final texts = <String>[];
    final pairs = _pairs((text, _) {
      texts.add(text);
      return _layOut(text);
    });
    // The last two are beside those of ASCII.
    const asked = ['éa', 'aé', 'ệt', '\u00A0a', 'жж', '\x7Fa', 'a\x7F'];
    expect(asked.map((it) => ask(pairs, it)), everyElement(isNull));
    await pairs.compare();
    expect(asked.map((it) => ask(pairs, it)), everyElement(isTrue));
    expect(texts, hasLength(3 * asked.length));
    expect(ask(pairs, 'éb'), isNull);
    await pairs.compare();
    expect(texts, hasLength(3 * asked.length + 3));
    expect(ask(pairs, 'éb'), isTrue);
    expect(ask(pairs, 'éa'), isTrue);
  });

  test('says which one of others is different', () async {
    final pairs = _pairs((text, _) => _layOut(text == 'éb' ? 'éc' : text));
    // More than one row of them, and more than are looked at together
    final others = [
      for (var i = 0x400; i < 0x450; i++)
        for (final it in ['a', 'b', 'c', 'd']) '${String.fromCharCode(i)}$it',
    ];
    for (final it in [...others, 'éa', 'éb', 'éc']) {
      ask(pairs, it);
    }
    await pairs.compare();
    expect([
      for (final it in others)
        if (ask(pairs, it) != true) it,
    ], isEmpty);
    expect(['éa', 'éb', 'éc'].map((it) => ask(pairs, it)), [true, false, true]);
    expect(openImages, 0);
  });

  test('finds one at each end of ASCII', () async {
    // A line for each pair, where some have an underscore in place of a letter.
    const changed = ['  ', ' ~', '~ ', '~~', 'M ', ' M'];
    final pairs = _pairs(
      (text, _) => _layOut(
        [
          for (final line in text.split('\n'))
            changed.contains(line) ? '_${line[1]}' : line,
        ].join('\n'),
      ),
    );
    final different = await askForAll(pairs);
    expect({
      for (final it in different)
        if (!it.endsWith('`')) it,
    }, changed.toSet());
    expect(openImages, 0);
  });

  test('takes what nobody sees as the same', () async {
    for (final (color, isSame) in const [
      (Color(0xFFFDFDFD), true),
      (Color(0xFFFCFCFC), false),
    ]) {
      final pairs = _pairs(
        (text, _) =>
            _layOut(text, color: text == '\u2588\u2588' ? color : _kWhite),
      );
      ask(pairs, '\u2588\u2588');
      await pairs.compare();
      expect(ask(pairs, '\u2588\u2588'), isSame);
    }
  });

  test('one that reaches far to the right is the last one', () async {
    // The last one stands alone in a second row.
    final pairs = _pairs((text, _) => _layOut(text == 'éb' ? 'é    b' : text));
    final others = [
      for (var i = 0x400; i < 0x420; i++) '${String.fromCharCode(i)}a',
    ];
    for (final it in [...others, 'éb']) {
      ask(pairs, it);
    }
    await pairs.compare();
    expect(others.map((it) => ask(pairs, it)), everyElement(isTrue));
    expect(ask(pairs, 'éb'), isFalse);
  });

  test('knows nothing without graphics', () async {
    // What is laid out as nothing gives an empty picture.
    for (final layout in [
      (String _, GlyphStyle _) => _layOut(''),
      (String _, GlyphStyle _) => throw Exception('no graphics'),
    ]) {
      for (final it in ['éa', 'é ', ' é', 'é\u00A0', '\u00A0é']) {
        final pairs = _pairs(layout);
        ask(pairs, it);
        await expectLater(pairs.compare(), throwsException);
        expect(ask(pairs, it), isNull);
        expect(pairs.hasWanted, isTrue);
      }
      final pairs = _pairs(layout);
      ask(pairs, 'ab');
      await expectLater(pairs.compare(), throwsException);
      expect(ask(pairs, 'ab'), isNull);
    }
    // Two spaces are nothing to see.
    final pairs = _pairs((text, _) => _layOut(text));
    for (final it in ['\u00A0 ', ' \u00A0', '\u00A0\u00A0']) {
      ask(pairs, it);
      await pairs.compare();
      expect(ask(pairs, it), isTrue);
    }
    expect(openImages, 0);
  });

  test('sizes of one font share it, and other faces do not', () async {
    FontInfo fontOf(double size) {
      final editor = TestEditor('', options: EditorOptions(fontSize: size));
      final font = editor.editor.configuration.options.get(.fontInfo);
      editor.dispose();
      return font;
    }

    GlyphPairs of(double size, {bool isBold = false, bool isItalic = false}) =>
        .of(
          fontOf(size),
          isBold: isBold,
          isItalic: isItalic,
          cell: size * 0.6,
          layout: (text, _) => _layOut(text),
        );
    final it = of(14);
    expect(of(20), same(it));
    expect({it, of(14, isBold: true), of(14, isItalic: true)}, hasLength(3));
    GlyphPairs.forgetAll();
    expect(of(14), isNot(same(it)));
    GlyphPairs.forgetAll();
  });
}
