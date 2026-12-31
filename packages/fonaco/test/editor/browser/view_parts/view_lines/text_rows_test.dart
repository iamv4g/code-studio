@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter/rendering.dart' show Matrix4;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/painted_baseline.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/text_canvas.dart';

/// How many pixels of the screen below the place where a line begins the pinned
/// Chrome puts the characters of VS Code, in the font of the tests. Read from its
/// pictures of 30 lines, on macOS. It rounds the place itself, a half down.
final _kFromVsCode = <double, Map<(int size, int lineHeight), int>>{
  // What a browser at 90% says. A line of 20 points has a little less than 18 pixels.
  0.8999999761581421: {
    (12, 15): 10,
    (12, 16): 11,
    (12, 20): 13,
    (14, 18): 12,
    (14, 19): 13,
  },
  // With 15 the font reaches exactly 4.5 pixels down.
  1: {
    (12, 16): 12,
    (13, 18): 13,
    (14, 19): 14,
    (14, 21): 15,
    (15, 23): 16,
    (17, 26): 19,
  },
  1.25: {
    (12, 16): 15,
    (13, 18): 17,
    (14, 19): 18,
    (14, 21): 19,
    (17, 26): 24,
    (20, 27): 25,
  },
  1.5: {(12, 16): 18, (13, 18): 20, (14, 19): 21, (14, 21): 23, (17, 26): 28},
  1.75: {(12, 16): 21, (13, 18): 23, (14, 19): 25, (14, 21): 27, (17, 26): 33},
  2: {(12, 16): 24, (13, 18): 27, (14, 19): 29, (14, 21): 31, (17, 26): 38},
};

/// With a little more, as a line in the middle of a pixel can be computed as one just
/// above it.
const _kHalf = 0.5 + 1 / 256;

const _kSize = Size(200, 400);
const _kLineCount = 40;

void main() {
  setUpAll(loadTestFont);
  setUp(() => GlyphAtlas.fillsAlone = false);
  tearDown(() {
    GlyphAtlas.isEnabled = GlyphAtlas.fillsAlone = true;
  });

  for (final MapEntry(key: ratio, value: cases) in _kFromVsCode.entries) {
    for (final MapEntry(key: (size, height), value: below) in cases.entries) {
      group('size $size in lines of $height, $ratio pixels a point,', () {
        late TestEditor editor;

        void create(String text, {bool wraps = false}) {
          editor = TestEditor(
            text,
            width: _kSize.width,
            height: _kSize.height,
            pixelRatio: ratio,
            options: EditorOptions(
              fontSize: size.toDouble(),
              lineHeight: height.toDouble(),
              lineNumbers: .custom((_) => 'H'),
              cursorStyle: .block,
              renderWhitespace: .all,
              experimentalWhitespaceRendering: .font,
              wordWrap: wraps ? .on : .off,
              wordWrapIndicator: true,
            ),
          );
          addTearDown(editor.dispose);
          editor.viewModel.hasFocus = true;
          editor.view.render();
        }

        void scrollTo(double top) {
          editor.viewModel.viewLayout.setScrollPosition(
            .immediate,
            scrollTop: top,
          );
          editor.view.render();
        }

        /// The rows below the characters of all lines whose lower end is in view.
        List<int> rowsAt(int scrollTop) => [
          for (var i = 0; i < _kLineCount; i++)
            if ((i + 1) * height - scrollTop <= _kSize.height)
              if (((i * height - scrollTop) * ratio + below + _kHalf).floor()
                  case final row when row > 0)
                row,
        ];

        /// The rows below what [isInk] tells from the rest.
        List<int> rowsOf(TestPicture picture, bool Function(Color) isInk) {
          final result = <int>[];
          var was = false;
          for (var y = 0; y < picture.height; y++) {
            var isNow = false;
            for (var x = 0; x < picture.width && !isNow; x++) {
              isNow = isInk(picture.colorAt(x, y));
            }
            if (was && !isNow) result.add(y);
            was = isNow;
          }
          return result;
        }

        final h = List.filled(_kLineCount, 'H').join('\n');

        // With 9 the place of each second line can be between two pixels, also
        // above the editor.
        for (final scrollTop in [0, 1, 3, 9]) {
          test('from $scrollTop on', () async {
            create(h);
            scrollTo(scrollTop.toDouble());
            final expected = rowsAt(scrollTop);

            Future<List<int>> text({required bool hasPlace}) async {
              final recorder = PictureRecorder();
              editor.view.textLayer.paintPlaced(
                Canvas(recorder),
                _kSize,
                TextPicture(
                  place: hasPlace ? (offset: .zero, scale: ratio) : null,
                ),
              );
              final picture = recorder.endRecording();
              final scene =
                  (SceneBuilder()
                        ..pushTransform(
                          (Matrix4.identity()
                                ..scaleByDouble(ratio, ratio, 1, 1))
                              .storage,
                        )
                        ..addPicture(.zero, picture))
                      .build();
              final outer = PictureRecorder();
              final image = await scene.toImage(
                (_kSize.width * ratio).ceil(),
                (_kSize.height * ratio).ceil(),
              );
              Canvas(outer).drawImage(image, .zero, Paint());
              final result = await TestPicture.of(outer, _kSize * ratio);
              image.dispose();
              scene.dispose();
              picture.dispose();
              return rowsOf(result, (it) => it.a > 0.4);
            }

            expect(
              (await text(hasPlace: false)).take(expected.length),
              expected,
              reason: 'paragraphs',
            );
            GlyphAtlas.fillDelay = .zero;
            await text(hasPlace: true);
            await text(hasPlace: true);
            for (final atlas in GlyphAtlas.all.toList()) {
              await atlas.fill();
            }
            GlyphAtlas.pieceCount = 0;
            expect(
              (await text(hasPlace: true)).take(expected.length),
              expected,
              reason: 'the atlas',
            );
            expect(GlyphAtlas.pieceCount, greaterThan(10));

            expect(
              rowsOf(
                await editor.drawPart(editor.view.lineNumbers, scale: ratio),
                (it) => it.a > 0.25,
              ).take(expected.length),
              expected,
              reason: 'the numbers',
            );

            editor.editor.setSelections([
              for (var i = 1; i <= _kLineCount; i++) Selection(i, 1, i, 1),
            ]);
            editor.view.render();
            final cursors = await editor.drawLayer(
              editor.view.cursorLayer,
              scale: ratio,
            );
            expect(
              // Darker than the cursor, whose red is 0.68. The thin lines of the letter are
              // not black: up to 0.35 on macOS and up to 0.44 on Windows.
              rowsOf(
                cursors,
                (it) => it.a == 1 && it.r < 0.62,
              ).take(expected.length),
              expected,
              reason: 'the character in the cursor',
            );

            // Every other line has one, so that the edges of the boxes are seen.
            editor.editor.setSelections([
              for (var i = 1; i <= _kLineCount; i += 2) Selection(i, 1, i, 1),
            ]);
            editor.view.render();
            final boxes = await editor.drawLayer(
              editor.view.cursorLayer,
              scale: ratio,
            );
            bool isBox(int y) => y >= 0 && !boxes.isRowEmpty(y);
            final edges = [
              for (var y = 0; y < boxes.height; y++)
                if (isBox(y) != isBox(y - 1)) y,
            ];
            final expectedEdges = [
              for (var i = 0; i <= _kLineCount; i++)
                if (i * height <= _kSize.height - height)
                  math.max(
                    0,
                    ((i * height - scrollTop) * ratio + _kHalf).floor(),
                  ),
            ];
            expect(
              edges.take(expectedEdges.length),
              expectedEdges,
              reason: 'the boxes',
            );
          });

          test(
            'signs of white space and wrapped lines, from $scrollTop on',
            () {
              create(List.filled(_kLineCount, 'H H').join('\n'));
              scrollTo(scrollTop.toDouble());
              Set<int> rowsIn(void Function(Canvas canvas) paint) {
                final canvas = TextCanvas();
                paint(canvas);
                return {
                  for (final (paragraph, offset) in canvas.paragraphs)
                    ((offset.dy + paragraph.paintedBaseline) * ratio + 0.5)
                        .floor(),
                };
              }

              expect(
                rowsIn((it) => editor.view.whitespace.paint(it, _kSize)),
                containsAll(rowsAt(scrollTop)),
              );
              create('H' * 2000, wraps: true);
              scrollTo(scrollTop.toDouble());
              expect(
                rowsIn((it) => editor.view.wordWrapIndicator.paint(it, _kSize)),
                // The first line continues nothing.
                containsAll(rowsAt(scrollTop).skip(scrollTop < height ? 1 : 0)),
              );
            },
          );
        }
      });
    }
  }
}
