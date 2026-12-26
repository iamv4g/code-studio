import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The family of the font of the tests.
const kTestFontFamily = 'JetBrains Mono';

/// Sizes with which the engine makes the characters of the font of the tests a
/// little wider and a little less wide than in the font, and their width in it.
///
/// On Linux it does that with whole sizes. Elsewhere it takes a size close to
/// one, which Linux would round. The engine takes a size that it has already seen
/// for one so close to it, so that no other test beside may use 15 or 25.
final kInexactSizes = [
  (size: 15.0001, width: 9),
  Platform.isLinux ? (size: 20.0, width: 12) : (size: 24.9999, width: 15),
];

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
