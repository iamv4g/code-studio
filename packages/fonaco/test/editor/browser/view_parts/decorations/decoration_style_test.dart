@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';

const _kRed = Color(0xFFFF0000);
const _kBlue = Color(0xFF0000FF);
const _kLine = DecorationLine(_kBlue);

void main() {
  test('DecorationIcon is equal to one with the same look', () {
    const star = IconData(0x2605);
    const icon = DecorationIcon(star, color: _kRed, size: 12);
    expect(const DecorationIcon(star, color: _kRed, size: 12), icon);
    for (final other in const [
      DecorationIcon(IconData(0x2606), color: _kRed, size: 12),
      DecorationIcon(star, color: _kBlue, size: 12),
      DecorationIcon(star, size: 12),
      DecorationIcon(star, color: _kRed),
    ]) {
      expect(other, isNot(icon));
    }
    // As large as the icons of VS Code, if nothing else is said.
    expect(const DecorationIcon(star).size, 16);
  });

  test('a look without the focus takes part in all of it', () {
    const red = DecorationStyle(background: _kRed);
    const both = DecorationStyle(
      background: _kRed,
      withoutFocus: DecorationStyle(background: _kBlue),
    );
    expect(both, isNot(red));
    expect(both.hashCode, isNot(red.hashCode));
    const line = DecorationStyle(left: _kLine);
    expect(red.merge(line).withoutFocus, isNull);
    // One that has none looks the same.
    expect(
      both.merge(line).withoutFocus,
      const DecorationStyle(background: _kBlue, left: _kLine),
    );
    expect(
      line.merge(both).withoutFocus,
      const DecorationStyle(background: _kBlue, left: _kLine),
    );
  });

  test('FoldingArrow is equal to one with the same look', () {
    const arrow = FoldingArrow(isCollapsed: true, color: _kRed);
    expect(const FoldingArrow(isCollapsed: true, color: _kRed), arrow);
    expect(const FoldingArrow(isCollapsed: false, color: _kRed), isNot(arrow));
    expect(const FoldingArrow(isCollapsed: true, color: _kBlue), isNot(arrow));
  });

  test('FoldingArrow is always seen if one of two looks says so', () {
    const always = DecorationStyle(showsArrowAlways: true);
    const plain = DecorationStyle();
    expect(plain.showsArrowAlways, false);
    expect(plain.merge(plain).showsArrowAlways, false);
    expect(plain.merge(always).showsArrowAlways, true);
    expect(always.merge(plain).showsArrowAlways, true);
  });

  test('FoldingArrow takes the mouse in ten sixteenths of its size', () {
    // A sign of 28 pixels, 2 to the right of the middle
    expect(FoldingArrow.extentIn(26, fontSize: 20), (6.25, 23.75));
    expect(FoldingArrow.extentIn(41.5, fontSize: 20), (14, 31.5));
    // Nothing nearer to the numbers of the lines than 6 pixels
    expect(FoldingArrow.extentIn(16, fontSize: 20), (6, 19.5));
  });

  test('FoldingArrow has the lines of Codicon', () async {
    for (final (isCollapsed, points, between) in const [
      (
        false,
        [Offset(23.6, 29.8), Offset(42, 47.8), Offset(60.4, 29.8)],
        Offset(42, 30),
      ),
      (
        true,
        [Offset(35.6, 21.6), Offset(53.6, 40), Offset(35.6, 58.4)],
        Offset(36, 40),
      ),
    ]) {
      final recorder = PictureRecorder();
      // Four times as large as the sixteen parts in which its lines are given
      FoldingArrow(isCollapsed: isCollapsed).paint(
        Canvas(recorder),
        const Rect.fromLTWH(0, 0, 80, 80),
        fontSize: 64 / 1.4,
        color: _kRed,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(80, 80);
      final bytes = (await image.toByteData())!;
      picture.dispose();
      image.dispose();
      int alphaAt(int x, int y) => bytes.getUint8((y * 80 + x) * 4 + 3);
      Rect? painted;
      for (var y = 0; y < 80; y++) {
        for (var x = 0; x < 80; x++) {
          if (alphaAt(x, y) < 128) continue;
          final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
          painted = painted?.expandToInclude(pixel) ?? pixel;
        }
      }
      final lines = Rect.fromPoints(
        Offset(
          points.map((it) => it.dx).reduce(math.min),
          points.map((it) => it.dy).reduce(math.min),
        ),
        Offset(
          points.map((it) => it.dx).reduce(math.max),
          points.map((it) => it.dy).reduce(math.max),
        ),
      ).inflate(0.87 * 4 / 2);
      expect(painted!.left, closeTo(lines.left, 0.7));
      expect(painted.top, closeTo(lines.top, 0.7));
      expect(painted.right, closeTo(lines.right, 0.7));
      expect(painted.bottom, closeTo(lines.bottom, 0.7));
      for (final point in points) {
        expect(alphaAt(point.dx.floor(), point.dy.floor()), 255);
      }
      // It is open.
      expect(alphaAt(between.dx.floor(), between.dy.floor()), 0);
    }
  });

  /// What [style] paints on a box, as rows of letters: `r` and `b` for the
  /// colors, `?` for a mixed one. Box and size are in pixels of the screen.
  Future<List<String>> paint(
    DecorationStyle style, {
    Rect box = const Rect.fromLTWH(2, 2, 6, 5),
    Size size = const Size(10, 9),
    double pixelRatio = 1,
  }) async {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)
      ..clipRect(Offset.zero & size)
      ..scale(pixelRatio);
    style.paint(
      canvas,
      Rect.fromLTRB(
        box.left / pixelRatio,
        box.top / pixelRatio,
        box.right / pixelRatio,
        box.bottom / pixelRatio,
      ),
      pixelRatio: pixelRatio,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      size.width.toInt(),
      size.height.toInt(),
    );
    final bytes = (await image.toByteData())!;
    picture.dispose();
    image.dispose();
    return [
      for (var y = 0; y < size.height; y++)
        [
          for (var x = 0; x < size.width; x++)
            switch (bytes.getUint32((y * size.width.toInt() + x) * 4)) {
              0 => '.',
              0xFF0000FF => 'r',
              0x0000FFFF => 'b',
              _ => '?',
            },
        ].join(),
    ];
  }

  group('DecorationStyle', () {
    test('has a background', () async {
      expect(await paint(const DecorationStyle(background: _kRed)), [
        '..........',
        '..........',
        for (var i = 0; i < 5; i++) '..rrrrrr..',
        '..........',
        '..........',
      ]);
    });

    test('has lines inside of its box', () async {
      expect(
        await paint(const DecorationStyle.bordered(_kLine, background: _kRed)),
        [
          '..........',
          '..........',
          '..bbbbbb..',
          for (var i = 0; i < 3; i++) '..brrrrb..',
          '..bbbbbb..',
          '..........',
          '..........',
        ],
      );
    });

    test('has lines outside of its box', () async {
      expect(
        await paint(
          const DecorationStyle.bordered(
            _kLine,
            background: _kRed,
            hasLinesOutside: true,
          ),
        ),
        // It begins at the same place, as in CSS.
        [
          '..........',
          '..........',
          '..bbbbbbbb',
          for (var i = 0; i < 5; i++) '..brrrrrrb',
          '..bbbbbbbb',
        ],
      );
    });

    test('has a line around it', () async {
      expect(
        await paint(const DecorationStyle(background: _kRed, outline: _kLine)),
        [
          '..........',
          '.bbbbbbbb.',
          for (var i = 0; i < 5; i++) '.brrrrrrb.',
          '.bbbbbbbb.',
          '..........',
        ],
      );
    });

    test('has the lines at the left and right in front', () async {
      const red = DecorationLine(_kRed);
      expect(
        (await paint(
          const DecorationStyle(
            left: _kLine,
            top: _kLine,
            right: _kLine,
            bottom: red,
          ),
        )).sublist(2, 7),
        ['..bbbbbb..', for (var i = 0; i < 3; i++) '..b....b..', '..brrrrb..'],
      );
    });

    test('has lines of its own at each side', () async {
      expect(
        await paint(
          const DecorationStyle(
            left: DecorationLine(_kRed, width: 2),
            top: DecorationLine(_kBlue),
            right: DecorationLine(_kRed),
            bottom: DecorationLine(_kBlue, width: 2),
          ),
        ),
        [
          '..........',
          '..........',
          '..rrbbbr..',
          '..rr...r..',
          '..rr...r..',
          '..rrbbbr..',
          '..rrbbbr..',
          '..........',
          '..........',
        ],
      );
    });

    // As in Chrome
    for (final (width, expected) in const [
      (1, 'b'),
      (2, 'bb'),
      (3, 'b.b'),
      (4, 'b..b'),
      (5, 'bb.bb'),
      (6, 'bb..bb'),
      (7, 'bb...bb'),
      (8, 'bbb..bbb'),
      (10, 'bbb....bbb'),
      (11, 'bbbb...bbbb'),
    ]) {
      test('has a double line of $width', () async {
        final line = DecorationLine(
          _kBlue,
          width: width.toDouble(),
          style: .doubled,
        );
        final size = Size(1, width + 1);
        Future<String> column(DecorationStyle style) async => (await paint(
          style,
          box: Rect.fromLTWH(0, 0, 1, size.height),
          size: size,
        )).join();
        expect(await column(DecorationStyle(top: line)), '$expected.');
        expect(await column(DecorationStyle(bottom: line)), '.$expected');
        Future<String> row(DecorationStyle style) async => (await paint(
          style,
          box: Rect.fromLTWH(0, 0, size.height, 1),
          size: size.flipped,
        )).single;
        expect(await row(DecorationStyle(left: line)), '$expected.');
        expect(await row(DecorationStyle(right: line)), '.$expected');
      });
    }

    test('has one frame in another with double lines', () async {
      const line = DecorationLine(_kBlue, width: 3, style: .doubled);
      const box = Rect.fromLTWH(0, 0, 10, 9);
      expect(await paint(const DecorationStyle.bordered(line), box: box), [
        'bbbbbbbbbb',
        'b........b',
        'b.bbbbbb.b',
        for (var i = 0; i < 3; i++) 'b.b....b.b',
        'b.bbbbbb.b',
        'b........b',
        'bbbbbbbbbb',
      ]);
      expect(
        await paint(
          const DecorationStyle(left: line, bottom: line),
          box: box,
        ),
        [
          for (var i = 0; i < 6; i++) 'b.b.......',
          'b.bbbbbbbb',
          'b.........',
          'bbbbbbbbbb',
        ],
      );
      // Beside a line that is not double it goes to the edge.
      for (final (width, style) in const [
        (3.0, DecorationLineStyle.solid),
        (2.0, DecorationLineStyle.doubled),
        (3.0, DecorationLineStyle.dotted),
      ]) {
        final rows = await paint(
          DecorationStyle(
            left: DecorationLine(_kBlue, width: width, style: style),
            top: line,
          ),
          box: box,
        );
        expect(rows[0], 'b' * 10);
        expect(rows[1], ('b' * width.toInt()).padRight(10, '.'));
        expect(rows[2], 'b' * 10);
      }
      // Also where that one has a gap
      final rows = await paint(
        const DecorationStyle(
          left: DecorationLine(_kBlue, width: 3, style: .dotted),
          top: DecorationLine(_kBlue, width: 6, style: .doubled),
        ),
        box: const Rect.fromLTWH(0, 0, 10, 15),
        size: const Size(10, 7),
      );
      expect(rows, [
        ...['bbbbbbbbbb', 'bbbbbbbbbb', 'bbb.......', '..........'],
        ...['bbbbbbbbbb', 'bbbbbbbbbb', 'bbb.......'],
      ]);
    });

    // As in Chrome, which has dashes also between two pixels, with soft edges
    for (final (style, width, expected) in const [
      // As long as wide, with as long gaps. What is left over is at the ends.
      (DecorationLineStyle.dotted, 1.0, 'b'),
      (DecorationLineStyle.dotted, 1.0, 'bb'),
      (DecorationLineStyle.dotted, 1.0, 'b.b'),
      (DecorationLineStyle.dotted, 1.0, 'bb.b'),
      (DecorationLineStyle.dotted, 1.0, 'b.b.b'),
      (DecorationLineStyle.dotted, 1.0, 'bb.b.b'),
      (DecorationLineStyle.dotted, 1.0, 'b.b.b.b'),
      (DecorationLineStyle.dotted, 1.0, 'bb.b.b.b'),
      (DecorationLineStyle.dotted, 2.0, 'bb'),
      (DecorationLineStyle.dotted, 2.0, 'bbbb'),
      (DecorationLineStyle.dotted, 2.0, 'bb.bb'),
      (DecorationLineStyle.dotted, 2.0, 'bb..bb'),
      (DecorationLineStyle.dotted, 2.0, 'bb...bb'),
      (DecorationLineStyle.dotted, 2.0, 'bb.bb.bb'),
      (DecorationLineStyle.dotted, 2.0, 'bb.bb..bb'),
      (DecorationLineStyle.dotted, 2.0, 'bb..bb..bb'),
      (DecorationLineStyle.dotted, 2.0, 'bb...bb..bb'),
      (DecorationLineStyle.dotted, 2.0, 'bb.bb..bb.bb'),
      (DecorationLineStyle.dotted, 2.0, 'bb.bb..bb..bb'),
      (DecorationLineStyle.dotted, 2.0, 'bb..bb..bb..bb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbbbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbbbbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb..bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb...bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb....bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb.....bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbbb....bbbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb..bbb..bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb..bbb...bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb...bbb...bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb....bbb...bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb....bbb....bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbbb...bbb....bbbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb..bbb...bbb..bbb'),
      (DecorationLineStyle.dotted, 3.0, 'bbb..bbb...bbb...bbb'),
      // Three times as long as wide
      (DecorationLineStyle.dashed, 1.0, 'bbb..bbb..bbb'),
      (DecorationLineStyle.dashed, 1.0, 'bbb..bbb...bbb..bbb'),
      (DecorationLineStyle.dashed, 1.0, 'bbb...bbb..bbb...bbb'),
      (DecorationLineStyle.dashed, 1.0, 'bbb...bbb'),
      // As many too few as too many: the larger number
      (DecorationLineStyle.dashed, 1.0, 'bbb.bbb.bbb.bbb'),
      (DecorationLineStyle.dashed, 2.0, 'bbbbbb.bbbbbb.bbbbbb'),
      // Chrome has three with gaps of half a pixel.
      (DecorationLineStyle.dashed, 1.0, 'bbb....bbb'),
      (DecorationLineStyle.dashed, 3.0, 'bbbbbb.......bbbbbb'),
      // From three pixels on twice as long
      (DecorationLineStyle.dashed, 3.0, 'bbbbbb...bbbbbb...bbbbbb'),
      (DecorationLineStyle.dashed, 4.0, 'bbbbbbbb....bbbbbbbb'),
      // Two that are shorter
      (DecorationLineStyle.dashed, 1.0, 'bbb.bbb'),
      (DecorationLineStyle.dashed, 2.0, 'bbbbb...bbbbb'),
      (DecorationLineStyle.dashed, 3.0, 'bbbbb...bbbbb'),
      // No room for a gap
      (DecorationLineStyle.dashed, 2.0, 'bbbbbbbbbbbb'),
      (DecorationLineStyle.dashed, 4.0, 'bbbbbbbbbbbbbbbb'),
    ]) {
      final length = expected.length.toDouble();
      test('is ${style.name} with $width on $length', () async {
        final side = DecorationLine(_kBlue, width: width, style: style);
        expect(
          (await paint(
            DecorationStyle(top: side),
            box: Rect.fromLTWH(0, 0, length, 30),
            size: Size(length, 1),
          )).single,
          expected,
        );
        expect(
          (await paint(
            DecorationStyle(left: side),
            box: Rect.fromLTWH(0, 0, 30, length),
            size: Size(1, length),
          )).join(),
          expected,
        );
      });
    }

    test('has round dots when they are large', () async {
      const line = DecorationLine(_kBlue, width: 4, style: .dotted);
      expect(
        await paint(
          const DecorationStyle(top: line),
          box: const Rect.fromLTWH(0, 0, 20, 8),
          size: const Size(20, 5),
        ),
        [
          '????....????....????',
          '?bb?....?bb?....?bb?',
          '?bb?....?bb?....?bb?',
          '????....????....????',
          '....................',
        ],
      );
      Future<String> middleOf(int length) async => (await paint(
        const DecorationStyle(top: line),
        box: Rect.fromLTWH(0, 0, length.toDouble(), 8),
        size: Size(length.toDouble(), 5),
      ))[1];
      expect(await middleOf(6), '?bb?..');
      expect(await middleOf(9), '?bb?.?bb?');
      expect(await middleOf(16), '?bb?..?bb?..?bb?');
    });

    test('goes on in the same way where it is not seen', () async {
      // The edge of a round shape may differ by a trace.
      List<String> shapesOf(List<String> rows) => [
        for (final row in rows) row.replaceAll('?', 'b'),
      ];
      const length = 105;
      for (final (style, isAcross) in const [
        (DecorationStyle(top: DecorationLine(_kBlue, style: .dotted)), true),
        (DecorationStyle(left: DecorationLine(_kBlue, style: .dotted)), false),
        (
          DecorationStyle(
            top: DecorationLine(_kBlue, width: 2, style: .dashed),
          ),
          true,
        ),
        (
          DecorationStyle(
            right: DecorationLine(_kBlue, width: 2, style: .dashed),
          ),
          false,
        ),
        (
          DecorationStyle(
            top: DecorationLine(_kBlue, width: 5, style: .dotted),
          ),
          true,
        ),
        (DecorationStyle(wave: _kBlue), true),
      ]) {
        Size sizeOf(int length) =>
            isAcross ? Size(length.toDouble(), 5) : Size(5, length.toDouble());
        // With room before and behind
        final all = shapesOf(
          await paint(
            style,
            box: Offset(isAcross ? 20 : 0, isAcross ? 0 : 20) & sizeOf(length),
            size: sizeOf(length + 40),
          ),
        );
        for (var i = 0; i < length + 30; i++) {
          final offset = 20.0 - i;
          expect(
            shapesOf(
              await paint(
                style,
                box:
                    Offset(isAcross ? offset : 0, isAcross ? 0 : offset) &
                    sizeOf(length),
                size: sizeOf(10),
              ),
            ),
            isAcross
                ? [for (final row in all) row.substring(i, i + 10)]
                : all.sublist(i, i + 10),
            reason: '$i',
          );
        }
      }
    });

    for (final pixelRatio in const [1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]) {
      test('has sharp lines at $pixelRatio pixels', () async {
        final width = pixelRatio.floor();
        final line = 'b' * width;
        const box = Rect.fromLTWH(3, 3, 21, 9);
        const size = Size(27, 15);
        Future<List<String>> at(DecorationStyle style) =>
            paint(style, box: box, size: size, pixelRatio: pixelRatio);
        final empty = '.' * 27;
        final full = '...${'b' * 21}...';
        final free = '.' * (21 - 2 * width);
        expect(await at(const DecorationStyle.bordered(_kLine)), [
          for (var i = 0; i < 3; i++) empty,
          for (var i = 0; i < width; i++) full,
          for (var i = 0; i < 9 - 2 * width; i++) '...$line$free$line...',
          for (var i = 0; i < width; i++) full,
          for (var i = 0; i < 3; i++) empty,
        ]);
        final margin = '.' * (3 - width);
        expect(await at(const DecorationStyle(outline: _kLine)), [
          for (var i = 0; i < 3 - width; i++) empty,
          for (var i = 0; i < width; i++)
            '$margin${'b' * (21 + 2 * width)}$margin',
          for (var i = 0; i < 9; i++) '$margin$line${'.' * 21}$line$margin',
          for (var i = 0; i < width; i++)
            '$margin${'b' * (21 + 2 * width)}$margin',
          for (var i = 0; i < 3 - width; i++) empty,
        ]);
        for (final style in DecorationLineStyle.values) {
          final rows = await at(
            DecorationStyle.bordered(
              DecorationLine(_kBlue, style: style),
              background: _kRed,
            ),
          );
          expect(rows.join(), isNot(contains('?')), reason: style.name);
        }
        expect(
          const DecorationStyle.bordered(_kLine)
              .widthOn(0, pixelRatio: pixelRatio),
          2 * width / pixelRatio,
        );
      });
    }

    test('has no line without a width', () async {
      const none = DecorationLine(_kBlue, width: 0);
      final rows = await paint(
        const DecorationStyle.bordered(none, background: _kRed),
      );
      expect(rows.join(), isNot(contains('b')));
      expect(rows[2], '..rrrrrr..');
      expect(const DecorationStyle.bordered(none).widthOn(0, pixelRatio: 1), 0);
      const dotted = DecorationLine(_kBlue, width: 0, style: .dotted);
      expect(
        await paint(const DecorationStyle.bordered(dotted, background: _kRed)),
        rows,
      );
    });

    test('paints a corner once', () async {
      const half = Color(0x800000FF);
      for (final style in DecorationLineStyle.values) {
        final recorder = PictureRecorder();
        DecorationStyle.bordered(DecorationLine(half, width: 3, style: style))
            .paint(
              Canvas(recorder),
              const Rect.fromLTWH(0, 0, 21, 15),
              pixelRatio: 1,
            );
        final image = await recorder.endRecording().toImage(21, 15);
        final bytes = (await image.toByteData())!;
        expect({
          for (var i = 0; i < 21 * 15; i++) bytes.getUint32(i * 4),
        }, hasLength(2));
      }
    });

    test('has its background below the lines', () async {
      const half = DecorationLine(Color(0x800000FF));
      final rows = await paint(
        const DecorationStyle(background: _kRed, bottom: half),
      );
      expect(rows.sublist(5), [
        '..rrrrrr..',
        '..??????..',
        '..........',
        '..........',
      ]);
      // Half of a color on itself
      expect(
        (await paint(
          const DecorationStyle(background: _kBlue, bottom: half),
        ))[6],
        '..bbbbbb..',
      );
    });

    test('paints only what is seen of a long line', () {
      for (final style in const [
        DecorationStyle(top: DecorationLine(_kBlue, style: .dotted)),
        DecorationStyle(top: DecorationLine(_kBlue, width: 4, style: .dotted)),
        DecorationStyle(bottom: DecorationLine(_kBlue, style: .dashed)),
        DecorationStyle(wave: _kBlue),
      ]) {
        int piecesAt(double left, double width) {
          final canvas = _CountingCanvas(const Rect.fromLTWH(0, 0, 60, 3));
          style.paint(canvas, Rect.fromLTWH(left, 0, width, 3), pixelRatio: 1);
          return canvas.pieces;
        }

        final whole = piecesAt(0, 60);
        expect(whole, greaterThan(5));
        for (final left in const [0.0, -30000.0, -59941.0]) {
          expect(piecesAt(left, 60001), closeTo(whole, 3), reason: '$left');
        }
        // Nothing of it is in view.
        expect(piecesAt(60, 60001), 0);
      }
    });

    test('has a wavy line at the bottom', () async {
      final rows = await paint(
        const DecorationStyle(wave: _kBlue),
        box: const Rect.fromLTWH(0, 0, 14, 6),
        size: const Size(16, 7),
      );
      expect(rows.take(3), everyElement('.' * 16));
      expect(rows.last, '.' * 16);
      for (final row in rows.sublist(3, 6)) {
        expect(row, isNot('.' * 16));
        // It repeats, and ends with the box.
        expect(row.substring(6, 12), row.substring(0, 6));
        expect(row.substring(12, 14), row.substring(0, 2));
        expect(row.substring(14), '..');
      }
    });

    test('has a wavy line without holes', () async {
      // Ten pixels of the screen for each one, where two of its shapes overlap
      final rows = await paint(
        const DecorationStyle(wave: _kBlue),
        box: const Rect.fromLTWH(0, 0, 120, 30),
        size: const Size(120, 30),
        pixelRatio: 10,
      );
      // The same six pixels again and again, in tenths of one. The edges come from
      // the points of the shapes.
      for (final (row, edges) in const [
        (2, [(38, 57)]),
        (10, [(0, 4), (30, 45), (50, 60)]),
        (25, [(5, 30)]),
        (29, [(9, 26)]),
      ]) {
        final shapes = rows[row].replaceAll('?', 'b');
        expect(shapes.substring(60), shapes.substring(0, 60));
        final found = [
          for (final it in RegExp('b+').allMatches(shapes.substring(0, 60)))
            (it.start, it.end),
        ];
        expect(found, hasLength(edges.length), reason: '$row: $found');
        for (final (i, (from, to)) in edges.indexed) {
          expect(found[i].$1, closeTo(from, 1), reason: '$row: $found');
          expect(found[i].$2, closeTo(to, 1), reason: '$row: $found');
        }
      }
    });

    test('has the wave and the dots inside of its lines', () async {
      for (final style in const [
        DecorationStyle(wave: _kRed),
        DecorationStyle(dots: _kRed),
      ]) {
        const box = Rect.fromLTWH(0, 0, 18, 7);
        final alone = await paint(style, box: box, size: const Size(18, 7));
        expect(
          await paint(
            style.merge(const DecorationStyle(left: _kLine, bottom: _kLine)),
            box: const Rect.fromLTWH(0, 0, 19, 8),
            size: const Size(19, 8),
          ),
          [for (final row in alone) 'b$row', 'b' * 19],
        );
      }
    });

    test('has the line around those that lie outside of its box', () async {
      expect(
        await paint(
          const DecorationStyle.bordered(
            _kLine,
            hasLinesOutside: true,
          ).merge(const DecorationStyle(outline: DecorationLine(_kRed))),
          box: const Rect.fromLTWH(1, 1, 4, 2),
          size: const Size(8, 6),
        ),
        [
          'rrrrrrrr',
          'rbbbbbbr',
          'rb....br',
          'rb....br',
          'rbbbbbbr',
          'rrrrrrrr',
        ],
      );
    });

    test('has a color over the wave and the dots, but not the lines', () async {
      for (final style in const [
        DecorationStyle(wave: _kBlue, cover: _kRed, bottom: _kLine),
        DecorationStyle(dots: _kBlue, cover: _kRed, bottom: _kLine),
      ]) {
        final rows = await paint(style);
        expect(rows.sublist(2, 7), [
          for (var i = 0; i < 4; i++) '..rrrrrr..',
          '..bbbbbb..',
        ]);
        // They are above the line.
        expect(
          (await paint(
            style.merge(const DecorationStyle(cover: Color(0x00000000))),
          )).sublist(2, 6).join(),
          matches(RegExp('[?b]')),
        );
      }
    });

    test('has no room for more than its lines', () async {
      const line = DecorationLine(_kBlue, width: 3);
      expect(
        (await paint(
          const DecorationStyle(
            left: line,
            top: line,
            right: line,
            bottom: line,
            cover: _kRed,
          ),
        )).join(),
        isNot(contains('r')),
      );
    });

    test('is never smaller than the lines inside of it', () async {
      const lines = DecorationStyle(
        background: _kRed,
        left: DecorationLine(_kBlue, width: 2),
        top: _kLine,
        right: _kLine,
        bottom: _kLine,
      );
      // Around nothing, too low and too narrow
      expect(await paint(lines, box: const Rect.fromLTWH(2, 2, 0, 0)), [
        '..........',
        '..........',
        for (var i = 0; i < 2; i++) '..bbb.....',
        for (var i = 0; i < 5; i++) '..........',
      ]);
      expect(await paint(lines, box: const Rect.fromLTWH(2, 2, 6, 1)), [
        '..........',
        '..........',
        for (var i = 0; i < 2; i++) '..bbbbbb..',
        for (var i = 0; i < 5; i++) '..........',
      ]);
      expect(await paint(lines, box: const Rect.fromLTWH(2, 2, 1, 5)), [
        '..........',
        '..........',
        for (var i = 0; i < 5; i++) '..bbb.....',
        '..........',
        '..........',
      ]);
    });

    test('has three dots at the bottom left', () async {
      final rows = await paint(
        const DecorationStyle(dots: _kBlue),
        box: const Rect.fromLTWH(1, 0, 20, 6),
        size: const Size(21, 6),
      );
      expect(rows.take(3), everyElement('.' * 21));
      expect(rows.last, '.' * 21);
      expect(rows[3], '.??..??..??..........');
      expect(rows[4], rows[3]);
    });

    test('knows its width', () {
      expect(const DecorationStyle().widthOn(0, pixelRatio: 1), 0);
      expect(const DecorationStyle().widthOn(5, pixelRatio: 1), 5);
      expect(const DecorationStyle(minWidth: 7).widthOn(5, pixelRatio: 1), 7);
      expect(const DecorationStyle(minWidth: 7).widthOn(9, pixelRatio: 1), 9);
      expect(const DecorationStyle(width: 2).widthOn(9, pixelRatio: 1), 2);
      // The lines keep their width.
      const wide = DecorationLine(_kBlue, width: 2);
      expect(const DecorationStyle.bordered(wide).widthOn(0, pixelRatio: 1), 4);
      expect(
        const DecorationStyle.bordered(
          wide,
          hasLinesOutside: true,
        ).widthOn(0, pixelRatio: 1),
        0,
      );
    });

    test('is as wide as the line at one side', () {
      const line = DecorationLine(_kBlue, width: 2);
      for (final style in const [
        DecorationStyle(left: line),
        DecorationStyle(right: line),
      ]) {
        expect(style.widthOn(0, pixelRatio: 1), 2);
      }
    });

    test('has lines inside if one of two wants that', () {
      const sides = [
        DecorationStyle(left: _kLine),
        DecorationStyle(top: _kLine),
        DecorationStyle(right: _kLine),
        DecorationStyle(bottom: _kLine),
      ];
      const outside = DecorationStyle.bordered(_kLine, hasLinesOutside: true);
      for (final side in sides) {
        expect(outside.merge(side).hasLinesOutside, isFalse);
        expect(side.merge(outside).hasLinesOutside, isFalse);
      }
    });

    test('adds one to another', () {
      const first = DecorationStyle(
        background: _kRed,
        left: _kLine,
        wave: _kRed,
        minWidth: 5,
      );
      const second = DecorationStyle(
        background: _kBlue,
        top: _kLine,
        right: _kLine,
        bottom: _kLine,
        hasLinesOutside: true,
        outline: _kLine,
        dots: _kRed,
        cover: _kBlue,
        minWidth: 3,
        width: 4,
      );
      const both = DecorationStyle(
        background: _kBlue,
        left: _kLine,
        top: _kLine,
        right: _kLine,
        bottom: _kLine,
        outline: _kLine,
        wave: _kRed,
        dots: _kRed,
        cover: _kBlue,
        minWidth: 5,
        width: 4,
      );
      expect(first.merge(second), both);
      expect(first.merge(second).hashCode, both.hashCode);
      expect(first.merge(const DecorationStyle()), first);
      expect(const DecorationStyle().merge(second), second);
      expect(first, isNot(second));
      // Only one of them has lines.
      const fill = DecorationStyle(background: _kRed);
      expect(fill.merge(second).hasLinesOutside, isTrue);
      expect(second.merge(fill).hasLinesOutside, isTrue);
      expect(second.merge(first).hasLinesOutside, isFalse);
      expect(second.merge(second).hasLinesOutside, isTrue);
    });

    test('is as wide as its range, with the lines outside of it', () {
      // The line at the left takes 2 pixels, the one at the right 1.
      DecorationStyle lines({required bool outside}) => DecorationStyle(
        left: const DecorationLine(_kBlue, width: 2),
        right: _kLine,
        hasLinesOutside: outside,
      );
      for (final (outside, range, width, fullWidth) in [
        (false, 10.0, 10.0, 10.0),
        (true, 10.0, 10.0, 13.0),
        // Lines inside do not get narrower.
        (false, 1.0, 3.0, 3.0),
        (true, 1.0, 1.0, 4.0),
      ]) {
        final style = lines(outside: outside);
        expect(style.widthOn(range, pixelRatio: 1), width);
        expect(style.fullWidthOn(range, pixelRatio: 1), fullWidth);
      }
      // One and a half pixels of the screen are one.
      expect(
        const DecorationStyle(
          left: DecorationLine(_kBlue, width: 0.75),
          hasLinesOutside: true,
        ).fullWidthOn(10, pixelRatio: 2),
        10.5,
      );
    });
  });
}

/// A canvas that only counts the pieces of the shapes on it.
class _CountingCanvas(final Rect _clip) implements Canvas {
  int pieces = 0;

  @override
  Rect getLocalClipBounds() => _clip;

  @override
  void drawPath(Path path, Paint paint) =>
      pieces += path.computeMetrics().length;

  @override
  void noSuchMethod(Invocation invocation) {}
}
