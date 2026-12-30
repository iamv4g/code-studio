import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'support/atlas_pixels.dart';

/// Compares text from the glyph atlas with text from paragraphs in an
/// application, with the engine that a user has. `flutter test` has another one.
///
/// `app_pixels.py` makes the application. It writes a line for each case: the
/// font, the pixels for each point, the size, whether it is light, how many
/// pieces of lines came from the atlas and how many did not, whether the atlas
/// trusts the engine, how many bytes are not 0, how many are different, and by
/// how much at the most. A case is right with at most 1, and it says something
/// only if pieces came from the atlas.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  await WidgetsBinding.instance.endOfFrame;
  // ignore: avoid_print
  void say(String text) => print('ATLAS $text');
  try {
    await (FontLoader(
      'JetBrains Mono',
    )..addFont(rootBundle.load('fonts/test.ttf'))).load();
    // A browser gets the fonts of other scripts when it needs them, and the
    // lines wait for a render after each. So all are asked for before.
    final sinceNews = Stopwatch()..start();
    PaintingBinding.instance.systemFonts.addListener(sinceNews.reset);
    await compareAtlasPixels(fontFamily: 'sans-serif')
        .then((_) {}, onError: (_) {});
    while (sinceNews.elapsedMilliseconds < 2000) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    for (final font in [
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
    ]) {
      for (final ratio in [1.0, 1.25, 1.5, 2.0]) {
        for (final size in [9.0, 13.0, 14.0, 20.0]) {
          for (final (scroll, place, isLight) in [
            (Offset.zero, Offset.zero, false),
            (const Offset(7, 5), const Offset(0.3, 0.7), true),
          ]) {
            final it = await compareAtlasPixels(
              fontFamily: font,
              fontSize: size,
              ratio: ratio,
              scroll: scroll,
              place: place,
              isLight: isLight,
            );
            say(
              '$font|$ratio|$size|$isLight|${it.pieces}|${it.paragraphs}|'
              '${it.isTrusted}|${it.lit}|${it.count}|${it.most}',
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
