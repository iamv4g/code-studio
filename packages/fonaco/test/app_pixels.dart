import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'support/atlas_pixels.dart';
import 'zz_font.dart';

/// The comparison in an application, with the engine that a user has.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  await WidgetsBinding.instance.endOfFrame;
  // ignore: avoid_print
  void say(String text) => print('ATLAS $text');
  try {
    await (FontLoader('JetBrains Mono')..addFont(
          Future.value(
            ByteData.sublistView(base64Decode(kFont.replaceAll('\n', ''))),
          ),
        ))
        .load();
    // A browser gets the fonts of other scripts when it needs them, and the lines wait
    // for a render after each. So all of them are asked for before.
    final sinceNews = Stopwatch()..start();
    PaintingBinding.instance.systemFonts.addListener(sinceNews.reset);
    await compareAtlasPixels(fontFamily: 'sans-serif')
        .then((_) {}, onError: (_) {});
    while (sinceNews.elapsedMilliseconds < 2000) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final fonts = [
      'JetBrains Mono',
      if (!kIsWeb)
        ...switch (defaultTargetPlatform) {
          .macOS => [
            'Menlo',
            'Monaco',
            'Courier New',
            'Andale Mono',
            'PT Mono',
          ],
          .windows => [
            'Consolas',
            'Cascadia Mono',
            'Courier New',
            'Lucida Console',
          ],
          _ => ['DejaVu Sans Mono', 'Liberation Mono', 'Ubuntu Mono'],
        },
    ];
    for (final font in fonts) {
      for (final ratio in [1.0, 1.25, 1.5, 2.0]) {
        for (final size in [9.0, 13.0, 14.0, 20.0]) {
          for (final (scroll, place, isLight) in [
            (Offset.zero, Offset.zero, false),
            (const Offset(7, 5), const Offset(0.3, 0.7), true),
          ]) {
            final (
              :pieces,
              :paragraphs,
              :isTrusted,
              :lit,
              :count,
              :most,
            ) = await compareAtlasPixels(
              fontFamily: font,
              fontSize: size,
              ratio: ratio,
              scroll: scroll,
              place: place,
              isLight: isLight,
            );
            say(
              '$font|$ratio|$size|$isLight|$pieces|$paragraphs|$isTrusted|$lit|$count|$most',
            );
          }
        }
      }
    }
    say('END');
  } catch (error, stack) {
    say('ERROR $error $stack');
  }
}
