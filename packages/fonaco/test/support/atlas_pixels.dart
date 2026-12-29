import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter/rendering.dart' show Matrix4;
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import 'test_editor.dart';

/// What of the text of an editor looks different when it comes from a [GlyphAtlas].
typedef AtlasPixels = ({
  /// Of the atlas: how many parts of lines came from it, and how many did not
  int pieces,
  int paragraphs,
  bool? isTrusted,

  /// Of the picture: how many bytes are not 0, how many are different, and by how much
  /// at the most
  int lit,
  int count,
  int most,
});

const kAtlasText = '''
final value = compute(input[134], (it) => { it + 134 }); // comment
Tiếng Việt: Ấ Ậ Ẵ Ề Ộ Ữ đường dẫn của tệp không hợp lệ
plain text beside fi fl ffi WWW MMM @@@ {{}} [[]] //// \\\\ |||
the quick brown fox JUMPS over the LAZY dog 0123456789
e\u0301 and a\u0302\u0301 beside others; 中文字符 and שלום
\ttab\tand a bit more != === => <= ~^''';

const _colors = [
  Color(0xFF569CD6),
  Color(0xFFCE9178),
  Color(0xFF6A9955),
  Color(0xFFFFFFFF),
  Color(0xFF000000),
  Color(0x80DCDCAA),
];

/// Draws the text of an editor as a window does, each time with and without the atlas.
/// The text has runs of all colors, bold and italic ones too, and no two that lie
/// beside each other look the same.
Future<AtlasPixels> compareAtlasPixels({
  required String fontFamily,
  double fontSize = 14,

  /// 0 for that of the font
  double lineHeight = 0,
  String text = kAtlasText,
  double ratio = 1,
  Offset scroll = .zero,

  /// Where the picture lies, in pixels of the screen
  Offset place = .zero,
  bool isLight = false,
}) async {
  const width = 640.0, height = 200.0;
  Future<Uint8List> picture({required bool isEnabled}) async {
    GlyphAtlas.isEnabled = isEnabled;
    final editor = TestEditor(
      text,
      pixelRatio: ratio,
      width: width,
      height: height,
      type: isLight ? .light : .dark,
      options: EditorOptions(
        fontFamily: fontFamily,
        fontSize: fontSize,
        lineHeight: lineHeight,
        lineNumbers: .off,
      ),
      styleOfDecoration: (name) => switch (name.split('-')) {
        ['look', final n] => PartStyle(
          color: _colors[int.parse(n) % _colors.length],
          isBold: int.parse(n) % 4 == 1,
          isItalic: int.parse(n) % 5 == 2,
        ),
        _ => null,
      },
    );
    var n = 0;
    editor.model.deltaDecorations(const [], [
      for (final (i, line) in text.split('\n').indexed)
        for (var column = 1; column <= line.length; column += 3 + n % 5)
          ModelDeltaDecoration(
            range: Range(i + 1, column, i + 1, column + 3 + n % 5),
            options: ModelDecorationOptions(
              description: 'look',
              inlineClassName: 'look-${n++}',
            ),
          ),
    ]);
    editor.view.render();
    editor.viewModel.viewLayout.setScrollPosition(
      .immediate,
      scrollLeft: scroll.dx,
      scrollTop: scroll.dy,
    );
    editor.view.render();
    Future<Uint8List> paint() async {
      final recorder = PictureRecorder();
      GlyphAtlas.place = isEnabled ? (offset: place, scale: ratio) : null;
      try {
        editor.view.textLayer.paint(
          Canvas(recorder),
          const Size(width, height),
        );
      } finally {
        GlyphAtlas.place = null;
      }
      final picture = recorder.endRecording();
      final scene =
          (SceneBuilder()
                ..pushTransform(
                  (Matrix4.translationValues(
                    place.dx,
                    place.dy,
                    0,
                  )..scaleByDouble(ratio, ratio, 1, 1)).storage,
                )
                ..addPicture(.zero, picture))
              .build();
      final image = await scene.toImage(
        (width * ratio).ceil(),
        (height * ratio).ceil(),
      );
      final data = await image.toByteData();
      scene.dispose();
      picture.dispose();
      image.dispose();
      return data!.buffer.asUint8List();
    }

    var result = await paint();
    if (isEnabled) {
      final atlas = GlyphAtlas.all.firstOrNull;
      if (atlas == null) {
        // Such as a font that is wider in bold.
        editor.dispose();
        return result;
      }
      // The first picture asks for nothing.
      await paint();
      await atlas.fill();
      trusted = atlas.isTrusted;
      GlyphAtlas.pieceCount = GlyphAtlas.paragraphCount = 0;
      result = await paint();
    }
    editor.dispose();
    return result;
  }

  trusted = null;
  final delay = GlyphAtlas.fillDelay;
  GlyphAtlas.fillDelay = .zero;
  try {
    final before = await picture(isEnabled: false);
    final after = await picture(isEnabled: true);
    var count = 0, most = 0, lit = 0;
    for (var i = 0; i < before.length; i++) {
      final difference = (before[i] - after[i]).abs();
      if (before[i] != 0) lit++;
      if (difference != 0) count++;
      most = math.max(most, difference);
    }
    if (showsPlaces) {
      final row = 4 * (width * ratio).ceil();
      final found = <String>[];
      for (var i = 0; i < before.length; i += 4) {
        if ([0, 1, 2, 3].any((c) => (before[i + c] - after[i + c]).abs() > 2)) {
          found.add(
            '(${i % row ~/ 4 / ratio}, ${i ~/ row / ratio}) '
            '${before.sublist(i, i + 4)} ${after.sublist(i, i + 4)}',
          );
        }
      }
      // ignore: avoid_print
      print(found.take(40).join('\n'));
    }
    return (
      pieces: GlyphAtlas.pieceCount,
      paragraphs: GlyphAtlas.paragraphCount,
      isTrusted: trusted,
      lit: lit,
      count: count,
      most: most,
    );
  } finally {
    GlyphAtlas.fillDelay = delay;
    GlyphAtlas.isEnabled = false;
  }
}

bool? trusted;
bool showsPlaces = false;
