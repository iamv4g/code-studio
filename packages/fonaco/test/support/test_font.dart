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
Future<void> loadTestFont([String family = kTestFontFamily]) async =>
    _load(family, ByteData.sublistView(await testFontFile.readAsBytes()));

/// As [loadTestFont], but [letter] is [width] thousandths of the size wide, where
/// all others are 600. With [isBold] or [isItalic] that is
/// only so in this style.
Future<void> loadTestFontWithWidth(
  String family, {
  required String letter,
  required int width,
  bool isBold = false,
  bool isItalic = false,
}) async {
  final bytes = await testFontFile.readAsBytes();
  final regular = ByteData.sublistView(Uint8List.fromList(bytes));
  final font = ByteData.sublistView(bytes);
  final tables = _tablesOf(font);
  final characters = tables[0x636D6170]!; // cmap
  final widths = tables[0x686D7478]!; // hmtx
  for (var i = 0; i < font.getUint16(characters + 2); i++) {
    final map = characters + font.getUint32(characters + 8 + 8 * i);
    if (font.getUint16(map) != 12) {
      continue;
    }
    for (var j = 0; j < font.getUint32(map + 12); j++) {
      final group = map + 16 + 12 * j;
      final first = font.getUint32(group);
      if (letter.runes.single case final rune
          when first <= rune && rune <= font.getUint32(group + 4)) {
        final glyph = font.getUint32(group + 8) + rune - first;
        font.setUint16(widths + 4 * glyph, width);
      }
    }
  }
  final hasStyle = isBold || isItalic;
  if (hasStyle) {
    final head = tables[0x68656164]!;
    final os2 = tables[0x4F532F32]!;
    font
      ..setUint16(head + 44, isBold ? 1 : 2)
      ..setUint16(os2 + 4, isBold ? 700 : 400)
      ..setUint16(os2 + 62, isBold ? 0x20 : 1);
  }
  await _load(family, font, hasStyle ? regular : null);
}

/// As [loadTestFont], but the font asks for [gap] thousandths of the size between two
/// lines.
Future<void> loadTestFontWithGap(String family, int gap) async {
  final font = ByteData.sublistView(await testFontFile.readAsBytes());
  final tables = _tablesOf(font);
  // Which of the two counts depends on the system.
  font
    ..setInt16(tables[0x68686561]! + 8, gap) // hhea
    ..setInt16(tables[0x4F532F32]! + 72, gap); // OS/2
  await _load(family, font);
}

/// Where each table of [font] begins, by its name.
Map<int, int> _tablesOf(ByteData font) => {
  for (var i = 12; i < 12 + 16 * font.getUint16(4); i += 16)
    font.getUint32(i): font.getUint32(i + 8),
};

Future<void> _load(String family, ByteData bytes, [ByteData? other]) {
  // A view hears from it when there are other fonts.
  TestWidgetsFlutterBinding.ensureInitialized();
  final loader = FontLoader(family)..addFont(Future.value(bytes));
  if (other != null) {
    loader.addFont(Future.value(other));
  }
  return loader.load();
}
