import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The family of the font of the tests.
const kTestFontFamily = 'JetBrains Mono';

final testFontFile = File('test/fonts/JetBrainsMono-Regular.ttf');

/// Makes the font known to the engine, by default as [kTestFontFamily]. Call it
/// in `setUpAll`.
///
/// Without it a test draws with a font whose characters are all squares.
Future<void> loadTestFont([String family = kTestFontFamily]) async {
  // A view hears from it when there are other fonts.
  TestWidgetsFlutterBinding.ensureInitialized();
  final bytes = await testFontFile.readAsBytes();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}
