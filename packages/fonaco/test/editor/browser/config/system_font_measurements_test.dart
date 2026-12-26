@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/system_font_measurements.dart';

import '../../../support/test_font.dart';

void main() {
  testWidgets('measures again when a font has been loaded', (tester) async {
    final fonts = SystemFontMeasurements();
    final font = BareFontInfo.fromOptions(
      EditorOptions(fontFamily: 'Late', fontSize: 20).validate(),
      pixelRatio: 2,
    );
    double width() => fonts.readFontInfo(font).typicalHalfwidthCharacterWidth;
    var changes = 0;
    final listener = fonts.onDidChange.listen((_) => changes++);
    expect(width(), isNot(closeTo(12, 1e-3)));

    await tester.runAsync(() async {
      final bytes = await testFontFile.readAsBytes();
      final loader = FontLoader('Late')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    });
    await tester.pump();
    expect(changes, 1);
    expect(width(), closeTo(12, 1e-3));

    listener.dispose();
    fonts.dispose();
    await PaintingBinding.instance.handleSystemMessage({'type': 'fontsChange'});
    expect(changes, 1);
  });
}
