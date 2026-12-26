import 'dart:io';

import 'package:flutter/services.dart';

/// The family of the font of the tests.
const kTestFontFamily = 'JetBrains Mono';

final testFontFile = File('test/fonts/JetBrainsMono-Regular.ttf');

/// Makes [kTestFontFamily] known to the engine. Call it in `setUpAll`.
///
/// Without it a test draws with a font whose characters are all squares.
Future<void> loadTestFont() async {
  final bytes = await testFontFile.readAsBytes();
  final loader = FontLoader(kTestFontFamily)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}
