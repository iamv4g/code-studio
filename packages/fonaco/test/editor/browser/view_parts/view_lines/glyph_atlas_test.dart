import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show Matrix4;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';

import '../../../../support/test_editor.dart';
import '../../../../zz_font.dart';

const _text = '''
final value = compute(input[134], (it) => { it + 134 }); // comment
Tiếng Việt: Ấ Ậ Ẵ Ề Ộ Ữ đường dẫn của tệp không hợp lệ
e\u0301 and a\u0302\u0301 beside plain text; 中文字符 and שלום
\ttab\tand a bit more != === => <= ~^''';

void main() {
  setUpAll(() => (FontLoader('JetBrains Mono')..addFont(Future.value(ByteData.sublistView(base64Decode(kFont.replaceAll('\n', '')))))).load());
  tearDown(() => GlyphAtlas.isEnabled = false);

  for (final ratio in [1.0, 1.25, 1.5, 2.0]) {
    for (final scroll in [0.0, 7.0]) {
      testWidgets('the picture is the same at $ratio, moved by $scroll', (
        tester,
      ) async {
        await tester.runAsync(() async {
          Future<List<int>> picture({required bool isEnabled}) async {
            GlyphAtlas.isEnabled = isEnabled;
            final editor = TestEditor(_text, pixelRatio: ratio, width: 900);
            editor.viewModel.viewLayout.setScrollPosition(
              .immediate,
              scrollLeft: scroll,
            );
            editor.view.render();
            final recorder = PictureRecorder();
            final canvas = Canvas(recorder);
            editor.view.textLayer.paint(canvas, const Size(900, 240));
            final picture = recorder.endRecording();
            // The engine scales a picture as it does a window.
            final scene = (SceneBuilder()
                  ..pushTransform(Matrix4.diagonal3Values(ratio, ratio, 1).storage)
                  ..addPicture(.zero, picture))
                .build();
            final image = await scene.toImage((900 * ratio).round(), (240 * ratio).round());
            final data = (await image.toByteData())!;
            editor.dispose();
            return data.buffer.asUint8List();
          }

          final before = await picture(isEnabled: false);
          final after = await picture(isEnabled: true);
          expect(GlyphAtlas.last!.slotCount, greaterThan(50));
          var count = 0, most = 0, lit = 0;
          for (var i = 0; i < before.length; i++) {
            final difference = (before[i] - after[i]).abs();
            if (before[i] != 0) lit++;
            if (difference != 0) count++;
            if (difference > most) most = difference;
          }
          expect(lit, greaterThan(1000));
          expect((count, most), (0, 0), reason: 'of $lit');
        });
      });
    }
  }
}
