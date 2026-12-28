import 'dart:convert';
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/rendering.dart' show Matrix4;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/char_width_reader.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import 'zz_font.dart';

class _Tokens(final List<(int, int)> _t) implements IViewLineTokens {
  @override
  int get count => _t.length;
  @override
  int getEndOffset(int i) => _t[i].$1;
  @override
  String getClassName(int i) => 'mtk${_t[i].$2}';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _colors = [Color(0xFFD4D4D4), Color(0xFF569CD6), Color(0xFF6A9955), Color(0xFF1F1F1F)];
const _text = 'final value = compute(input[134], (it) => { it + 134 }); Tiếng Việt Ấ Ậ Ẵ';

void main() {
  setUpAll(() => loadFontFromList(base64Decode(kFont.replaceAll('\n', '')), fontFamily: 'Real Mono'));
  for (final ratio in [1.0, 1.25, 1.5, 2.0]) {
    for (final shift in [0.0, 0.3]) {
      testWidgets('ratio $ratio, a layer moved by $shift', (tester) async {
        await tester.runAsync(() async {
          Future<Uint8List> picture(bool on) async {
            GlyphAtlas.isEnabled = on;
            final fonts = FontMeasurements(readCharWidths);
            final font = fonts.readFontInfo(BareFontInfo.fromOptions(
              EditorOptions(fontFamily: 'Real Mono', fontSize: 14).validate(),
              pixelRatio: ratio,
            ));
            final setter = LineTypesetter(
              font: font,
              defaultStyle: PartStyle(color: _colors[0]),
              styleOf: (name) => PartStyle(color: _colors[int.parse(name.substring(3)) % 4]),
            );
            final line = setter.typeset(
              RenderLineInput(
                useMonospaceOptimizations: true, canUseHalfwidthRightwardsArrow: true,
                lineContent: _text, continuesWithWrappedLine: false, isBasicAscii: false,
                containsRtl: false, fauxIndentLength: 0,
                lineTokens: _Tokens([(5, 1), (14, 0), (30, 2), (_text.length, 0)]),
                lineDecorations: const [], tabSize: 4, startVisibleColumn: 0,
                spaceWidth: font.spaceWidth, middotWidth: font.middotWidth,
                wsmiddotWidth: font.wsmiddotWidth, stopRenderingLineAfter: -1,
                renderWhitespace: .none, renderControlCharacters: true, fontLigatures: false,
                selectionsOnLine: null, textDirection: null, verticalScrollbarSize: 14,
                useTwoCellFullwidthCharacters: false,
              ),
              hasOtherFonts: false,
            );
            if (on && ratio == 1 && shift == 0) {
              // ignore: avoid_print
              print('RESULT mono ${font.isMonospace} features ${font.fontFeatureSettings} spacing ${font.letterSpacing} atlas ${setter.atlas} measured ${line.measured} space ${font.spaceWidth} half ${font.typicalHalfwidthCharacterWidth}');
            }
            final recorder = PictureRecorder();
            final canvas = Canvas(recorder);
            final atlas = setter.atlas?..begin(canvas);
            line.paint(canvas, const Offset(3, 4), from: 0, to: 900, atlas: atlas);
            atlas?.flush(canvas);
            final scene = (SceneBuilder()
                  ..pushTransform(Matrix4.diagonal3Values(ratio, ratio, 1).storage)
                  ..pushOffset(shift, shift)
                  ..addPicture(.zero, recorder.endRecording()))
                .build();
            final image = await scene.toImage(900, 60);
            return (await image.toByteData())!.buffer.asUint8List();
          }

          final a = await picture(false), b = await picture(true);
          var n = 0, most = 0, lit = 0;
          for (var i = 0; i < a.length; i++) {
            final d = (a[i] - b[i]).abs();
            if (a[i] != 0) lit++;
            if (d != 0) n++;
            if (d > most) most = d;
          }
          // ignore: avoid_print
          print('RESULT ratio $ratio shift $shift: slots ${GlyphAtlas.last?.slotCount} lit $lit off $n most $most');
        });
      });
    }
  }
}
