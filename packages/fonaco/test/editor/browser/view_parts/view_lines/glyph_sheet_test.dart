@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_sheet.dart';

import '../../../../support/test_font.dart';

const _kLook = (color: Color(0xFFFFFFFF), isBold: false, isItalic: false);
const _kBlue = (color: Color(0xFF3C8CDC), isBold: false, isItalic: false);
const _kRoom = (width: 20, height: 34, baseline: 24);
const _kLeft = 4;

Paragraph _layOut(String text, {Color? color, double size = 20}) =>
    (ParagraphBuilder(ParagraphStyle(fontFamily: kTestFontFamily))
          ..pushStyle(TextStyle(color: color, fontSize: size))
          ..addText(text))
        .build()
      ..layout(const ParagraphConstraints(width: double.infinity));

GlyphPrinter _printer({
  double ratio = 1,
  double size = 20,
  int left = _kLeft,
  Paragraph Function(String text, GlyphStyle style)? layout,
}) => GlyphPrinter(
  ratio: ratio,
  left: left,
  layout:
      layout ?? (text, style) => _layOut(text, color: style.color, size: size),
);

List<GlyphKey> _keysOf(String text, {int quarter = 0}) => [
  for (final charCode in text.codeUnits)
    (charCode: charCode, quarter: quarter, style: _kLook),
];

/// Draws one slot of [sheet] as it is, and returns how much of each pixel it covers.
Future<List<List<int>>> _slotOf(GlyphSheet sheet, int index) async {
  final (:width, :height, baseline: _) = sheet.room;
  final slot = GlyphPrinter.slotAt(index, sheet.room);
  final batch = sheet.batchOf(0);
  final to = batch.reserve();
  batch.rects.setAll(to, [slot.left, slot.top, slot.right, slot.bottom]);
  batch.transforms.setAll(to, [1, 0, 0, 0]);
  final recorder = PictureRecorder();
  expect(sheet.drawTo(Canvas(recorder), 0), isTrue);
  final data = await _pixelsOf(recorder.endRecording(), width, height);
  return [
    for (var y = 0; y < height; y++)
      [for (var x = 0; x < width; x++) data[(y * width + x) * 4 + 3]],
  ];
}

Future<Uint8List> _pixelsOf(Picture picture, int width, int height) async {
  final image = await picture.toImage(width, height);
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  setUpAll(loadTestFont);

  /// The images that nobody has let go of yet
  var openImages = 0;
  setUp(() {
    openImages = 0;
    Image.onCreate = (_) => openImages++;
    Image.onDispose = (_) => openImages--;
  });
  tearDown(() => Image.onCreate = Image.onDispose = null);

  void test(String name, Future<void> Function() body) =>
      testWidgets(name, (tester) => tester.runAsync(body));

  test('slots lie in rows of 16', () async {
    expect(GlyphPrinter.slotAt(0, _kRoom), const Rect.fromLTWH(0, 0, 20, 34));
    expect(
      GlyphPrinter.slotAt(15, _kRoom),
      const Rect.fromLTWH(300, 0, 20, 34),
    );
    expect(
      GlyphPrinter.slotAt(17, _kRoom),
      const Rect.fromLTWH(20, 34, 20, 34),
    );
    expect(GlyphPrinter.sizeOf(3, _kRoom), (width: 60, height: 34));
    expect(GlyphPrinter.sizeOf(16, _kRoom), (width: 320, height: 34));
    expect(GlyphPrinter.sizeOf(17, _kRoom), (width: 320, height: 68));
    expect(GlyphPrinter.byteCountOf((width: 320, height: 68)), 320 * 68 * 4);
  });

  test('knows where the pixels of each character are', () async {
    // The last ones are in the second row.
    final keys = _keysOf('Hg._|abcdefghijkAgy');
    final sheet = await _printer().draw(keys, _kRoom);
    expect(sheet.byteCount, 320 * 68 * 4);
    expect(sheet.uncertain, isEmpty);
    for (var i = 0; i < keys.length; i++) {
      final slot = await _slotOf(sheet, i);
      final columns = <int>[], rows = <int>[];
      for (final (y, row) in slot.indexed) {
        for (final (x, alpha) in row.indexed) {
          if (alpha != 0) {
            columns.add(x);
            rows.add(y);
          }
        }
      }
      expect(sheet.ink[i], (
        from: columns.reduce(math.min),
        to: columns.reduce(math.max) + 1,
        top: rows.reduce(math.min) - _kRoom.baseline,
        bottom: rows.reduce(math.max) + 1 - _kRoom.baseline,
      ), reason: String.fromCharCode(keys[i].charCode));
    }
    // An H stands on the baseline.
    expect(sheet.ink[0]!.bottom, 0);
    expect(sheet.lastPaint, 0);
    sheet.dispose();
    final empty = await _printer().draw(_keysOf(' '), _kRoom);
    expect(empty.ink, [(from: 20, to: 0, top: 34 - 24, bottom: -24)]);
    empty.dispose();
    expect(openImages, 0);
  });

  test('looks as the paragraph at its quarter of a pixel', () async {
    for (final ratio in [1.0, 1.25, 2.0]) {
      final room = (
        width: (20 * ratio).ceil(),
        height: (34 * ratio).ceil(),
        baseline: (24 * ratio).ceil(),
      );
      for (var quarter = 0; quarter < 4; quarter++) {
        final sheet = await _printer(ratio: ratio)
            .draw(_keysOf('ag', quarter: quarter), room);
        for (final (i, text) in ['a', 'g'].indexed) {
          final paragraph = _layOut(text, color: _kLook.color);
          expect(sheet.baselines[i], paragraph.alphabeticBaseline);
          final recorder = PictureRecorder();
          Canvas(recorder)
            ..scale(ratio)
            ..drawParagraph(
              paragraph,
              Offset(
                (_kLeft + quarter / 4) / ratio,
                room.baseline / ratio -
                    paragraph.alphabeticBaseline.roundToDouble(),
              ),
            );
          paragraph.dispose();
          final expected = await _pixelsOf(
            recorder.endRecording(),
            room.width,
            room.height,
          );
          final slot = await _slotOf(sheet, i);
          for (final (y, row) in slot.indexed) {
            for (final (x, alpha) in row.indexed) {
              expect(alpha, expected[(y * room.width + x) * 4 + 3]);
            }
          }
        }
        sheet.dispose();
      }
    }
    expect(openImages, 0);
  });

  test('says which characters have too little room', () async {
    final keys = _keysOf('gHg');
    Future<List<bool>> fits(SlotRoom room, {int left = _kLeft}) async {
      final sheet = await _printer(left: left).draw(keys, room);
      final result = [for (final ink in sheet.ink) ink != null];
      // A piece of a neighbor would say so for the wrong one.
      sheet.dispose();
      return result;
    }

    final sheet = await _printer().draw(keys, _kRoom);
    final [g!, h!, _] = sheet.ink;
    sheet.dispose();
    expect(await fits(_kRoom), [true, true, true]);
    // A row and a column of pixels have to stay free on each side.
    final low = _kRoom.baseline + g.bottom;
    SlotRoom high(int height) => (width: 20, height: height, baseline: 24);
    expect(await fits(high(low + 1)), [true, true, true]);
    expect(await fits(high(low)), [false, true, false]);
    SlotRoom from(int baseline) => (width: 20, height: 34, baseline: baseline);
    expect(await fits(from(1 - h.top)), [true, true, true]);
    expect(await fits(from(-h.top)), [true, false, true]);
    SlotRoom wide(int width) => (width: width, height: 34, baseline: 24);
    final right = math.max(g.to, h.to), left = math.min(g.from, h.from);
    expect(await fits(wide(right + 1)), [true, true, true]);
    expect(await fits(wide(right)), [g.to < right, h.to < right, g.to < right]);
    expect(await fits(_kRoom, left: _kLeft - left + 1), [true, true, true]);
    expect(await fits(_kRoom, left: _kLeft - left), [
      g.from > left,
      h.from > left,
      g.from > left,
    ]);
    expect(openImages, 0);
  });

  test('finds letters of two glyphs among others', () async {
    // The font draws the dot of the last but one by itself, and it stands half a pixel
    // beside the letter.
    final keys = _keysOf('aé\u01CDbcdefghijklmnopq\u022Eé');
    final sheet = await _printer(size: 14).draw(keys, _kRoom);
    expect(sheet.uncertain, {19});
    sheet.dispose();
    expect(openImages, 0);
  });

  test('takes what nobody sees as the same at all places', () async {
    for (final (color, isSame) in const [
      (Color(0xFDFFFFFF), true),
      (Color(0xFCFFFFFF), false),
    ]) {
      // A block in place of the letter has pixels that are covered by all of it.
      var isSheet = true;
      final printer = _printer(
        size: 10,
        layout: (_, style) {
          final result = _layOut(
            '\u2588',
            color: isSheet ? style.color : color,
            size: 10,
          );
          isSheet = false;
          return result;
        },
      );
      final sheet = await printer.draw(_keysOf('é'), _kRoom);
      expect(sheet.uncertain, isSame ? isEmpty : {0});
      sheet.dispose();
    }
    expect(openImages, 0);
  });

  test('draws all that was added, and nothing that was cleared', () async {
    final sheet = await _printer().draw(_keysOf('HgH'), _kRoom);
    void add(int index) {
      final batch = sheet.batchOf(0);
      final to = batch.reserve();
      final slot = GlyphPrinter.slotAt(index, _kRoom);
      batch.rects.setAll(to, [slot.left, slot.top, slot.right, slot.bottom]);
      batch.transforms.setAll(to, [1, 0, slot.left, 0]);
    }

    Future<Uint8List> look() {
      final recorder = PictureRecorder();
      expect(sheet.drawTo(Canvas(recorder), 0), isTrue);
      return _pixelsOf(recorder.endRecording(), 60, 34);
    }

    [0, 1, 2].forEach(add);
    final all = await look();
    for (var i = 0; i < 3; i++) {
      expect([
        for (var y = 0; y < 34; y++)
          for (var x = 0; x < 20; x++) all[(y * 60 + i * 20 + x) * 4 + 3],
      ], (await _slotOf(sheet, i)).expand((it) => it));
    }
    add(0);
    sheet.clear();
    expect(sheet.drawTo(Canvas(PictureRecorder()), 0), isFalse);
    sheet.dispose();
    expect(openImages, 0);
  });

  test('is mixed between two pixels only if it is soft', () async {
    final sheet = await _printer().draw(_keysOf('H'), _kRoom);
    Future<Set<int>> alphas({bool? isSoft}) async {
      final batch = sheet.batchOf(0);
      final to = batch.reserve();
      batch.rects.setAll(to, [0, 0, 20, 34]);
      batch.transforms.setAll(to, [1, 0, 0.4, 0.4]);
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      isSoft == null
          ? sheet.drawTo(canvas, 0)
          : sheet.drawTo(canvas, 0, isSoft: isSoft);
      final data = await _pixelsOf(recorder.endRecording(), 22, 36);
      return {for (var i = 3; i < data.length; i += 4) data[i]};
    }

    final own = (await _slotOf(sheet, 0)).expand((it) => it).toSet();
    expect(await alphas(), own);
    expect(await alphas(isSoft: false), own);
    expect((await alphas(isSoft: true)).difference(own), isNotEmpty);
    sheet.dispose();
  });

  test('draws only what was added, each time once', () async {
    final sheet = await _printer().draw(_keysOf('H'), _kRoom);
    final canvas = Canvas(PictureRecorder());
    expect(sheet.drawTo(canvas, 0), isFalse);
    expect(sheet.passCount, 0);
    sheet.batchOf(1).reserve();
    expect(sheet.passCount, 2);
    expect(sheet.drawTo(canvas, 0), isFalse);
    expect(sheet.drawTo(canvas, 1), isTrue);
    expect(sheet.drawTo(canvas, 1), isFalse);
    expect(sheet.drawTo(canvas, 2), isFalse);
    final next = await _printer().draw(_keysOf('H'), _kRoom);
    expect(next.order, greaterThan(sheet.order));
    sheet.dispose();
    next.dispose();
  });

  test('a batch grows and keeps what is in it', () async {
    final batch = GlyphBatch();
    for (var i = 0; i < 200; i++) {
      final to = batch.reserve();
      expect((to, batch.count), (4 * i, i + 1));
      batch.rects[to + 3] = i.toDouble();
      batch.transforms[to + 3] = -i.toDouble();
    }
    for (var i = 0; i < 200; i++) {
      expect(batch.rects[4 * i + 3], i);
      expect(batch.transforms[4 * i + 3], -i);
    }
  });

  group('is not trusted', () {
    Future<int?> check(
      String text,
      Paragraph Function(String text, GlyphStyle style, int count) layout, {
      int quarter = 0,
    }) async {
      var count = 0;
      final printer = _printer(
        layout: (text, style) => layout(text, style, count++),
      );
      final sheet = await printer.draw(_keysOf(text, quarter: quarter), _kRoom);
      count = 0;
      final result = await printer.check(sheet);
      sheet.dispose();
      expect(openImages, 0);
      return result;
    }

    Paragraph layOut(String text, GlyphStyle style, int _) =>
        _layOut(text, color: style.color);

    test('unless it looks the same', () async {
      for (var quarter = 0; quarter < 4; quarter++) {
        // Skia and Impeller put what is just between two pixels down.
        expect(await check('abcdefghijklmnop', layOut, quarter: quarter), 1);
      }
    });

    test('if there is nothing to see', () async {
      expect(await check(' ', layOut), isNull);
    });

    test('unless what is larger than a slot is different', () async {
      const room = (width: 20, height: 26, baseline: 20);
      final printer = _printer();
      final sheet = await printer.draw(_keysOf('a\u00C5b'), room);
      expect(sheet.ink.map((it) => it == null), [false, true, false]);
      expect(await printer.check(sheet), isNotNull);
      sheet.dispose();
    });

    test('if one character looks different anywhere', () async {
      // Four pictures of paragraphs of three characters are made, one after another:
      // the sheet, and one below, at and above the place between two pixels.
      for (final wrong in [0, 2, 6, 8]) {
        var isSheet = true;
        final printer = _printer(
          layout: (text, style) => _layOut(text, color: style.color),
        );
        final sheet = await printer.draw(_keysOf('abc'), _kRoom);
        isSheet = false;
        var count = 0;
        final other = _printer(
          layout: (text, style) => _layOut(
            text,
            color: !isSheet && count++ == wrong
                ? const Color(0xFFE0E0E0)
                : style.color,
          ),
        );
        expect(await other.check(sheet), isNull, reason: '$wrong');
        sheet.dispose();
      }
    });

    test('if the last of 16 is different', () async {
      final printer = _printer();
      final sheet = await printer.draw(_keysOf('abcdefghijklmnop'), _kRoom);
      expect(await printer.check(sheet), 1);
      final other = _printer(
        layout: (text, style) =>
            _layOut(text == 'p' ? 'q' : text, color: style.color),
      );
      expect(await other.check(sheet), isNull);
      sheet.dispose();
    });

    test('each letter stands beside the others', () async {
      // The last one is seen only on something dark, and no other one is behind it.
      Future<int?> check(GlyphPrinter printer) async {
        final sheet = await _printer().draw([
          for (var i = 0; i < 15; i++)
            (charCode: 0x2E, quarter: 0, style: _kBlue),
          (
            charCode: 0x22,
            quarter: 0,
            style: (
              color: const Color(0xFFFAFAFA),
              isBold: false,
              isItalic: false,
            ),
          ),
        ], _kRoom);
        final result = await printer.check(sheet);
        sheet.dispose();
        return result;
      }

      expect(await check(_printer()), 1);
      final other = _printer(
        layout: (text, style) =>
            _layOut(text == '"' ? "'" : text, color: style.color),
      );
      expect(await check(other), isNull);
    });

    test('if only something dark or something light shows it', () async {
      // The first of 16 are on something light, and the last on something dark.
      for (final (color, wrong) in const [
        (Color(0xFF1E1E1E), 'a'),
        (Color(0xFFFAFAFA), 'p'),
      ]) {
        final sheet = await _printer().draw([
          for (final charCode in 'abcdefghijklmnop'.codeUnits)
            (
              charCode: charCode,
              quarter: 0,
              style: charCode == wrong.codeUnitAt(0)
                  ? (color: color, isBold: false, isItalic: false)
                  : _kBlue,
            ),
        ], _kRoom);
        expect(await _printer().check(sheet), 1);
        final other = _printer(
          layout: (text, style) =>
              _layOut(text == wrong ? 'q' : text, color: style.color),
        );
        expect(await other.check(sheet), isNull, reason: wrong);
        sheet.dispose();
      }
    });

    test('if only its last row is different', () async {
      final printer = _printer(size: 10);
      final probe = await printer.draw(_keysOf('_'), _kRoom);
      final bottom = probe.ink.single!.bottom;
      probe.dispose();
      final room = (width: 20, height: 24 + bottom + 1, baseline: 24);
      final sheet = await printer.draw(_keysOf('a '), room);
      expect(await printer.check(sheet), 1);
      final other = _printer(
        layout: (text, style) =>
            _layOut(text == ' ' ? '_' : text, color: style.color, size: 10),
      );
      expect(await other.check(sheet), isNull);
      sheet.dispose();
    });

    test('if somebody can see the difference', () async {
      final printer = _printer(
        size: 10,
        layout: (text, style) => _layOut(text, color: style.color, size: 10),
      );
      final sheet = await printer.draw(_keysOf('\u2588'), _kRoom);
      for (final (color, isSame) in const [
        (Color(0xFFFDFDFD), true),
        (Color(0xFFFCFCFC), false),
      ]) {
        final other = _printer(
          layout: (text, _) => _layOut(text, color: color, size: 10),
        );
        expect(await other.check(sheet), isSame ? 1 : isNull);
      }
      sheet.dispose();
    });

    test('with usual characters of all looks', () async {
      final looks = <GlyphStyle>{};
      final printer = _printer(
        layout: (text, style) {
          looks.add(style);
          return _layOut(text, color: style.color);
        },
      );
      expect(await printer.checkIn(_kRoom), 1);
      expect(looks.map((it) => (it.isBold, it.isItalic, it.color!.a == 1)), [
        (false, false, true),
        (true, false, true),
        (false, true, true),
        (false, false, false),
      ]);
      expect(openImages, 0);
    });

    test('for what is between two pixels if only that is different', () async {
      final printer = _printer();
      final sheet = await printer.draw(_keysOf('abc'), _kRoom);
      var count = 0;
      final other = _printer(
        layout: (text, style) {
          final isBetween = count ~/ 3 == 1;
          count++;
          return _layOut(
            text,
            color: isBetween ? const Color(0xFFFF0000) : style.color,
          );
        },
      );
      expect(await other.check(sheet), 0);
      sheet.dispose();
      expect(openImages, 0);
    });
  });

  test('lets go of what it has when it fails', () async {
    // The characters are laid out once for the sheet and once for each other look
    // at those that are not ASCII.
    for (var failing = 0; failing < 3; failing++) {
      var count = 0;
      final printer = _printer(
        layout: (text, style) => count++ == failing
            ? throw Exception('no graphics')
            : _layOut(text, color: style.color),
      );
      await expectLater(printer.draw(_keysOf('é'), _kRoom), throwsException);
      expect(openImages, 0);
    }
  });
}
