// Upstream: src/vs/editor/test/browser/config/testConfiguration.ts
import 'package:donaco/src/editor/browser/config/editor_configuration.dart';
import 'package:donaco/src/editor/browser/config/font_measurements.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';

import '../../common/test_font_info.dart';

/// The options of an editor of 100 by 100 pixels in a font whose characters
/// are 10 pixels wide.
class TestConfiguration._(
  super.options,
  final _TestFont _font, {
  required super.environment,
}) extends EditorConfiguration {
  this : super(fontMeasurements: _font) {
    registerDisposable(_font);
  }

  new(EditorOptions options, {double width = 100, double height = 100})
    : this._(
        options,
        _TestFont(),
        environment: EditorEnvironment(width: width, height: height),
      );

  set lineHeight(int value) => _font.lineHeight = value;
  set fontFamily(String value) => _font.fontFamily = value;
}

/// The same font for all settings.
class _TestFont() extends FontMeasurements {
  int _lineHeight = 19;
  String _fontFamily = 'mockFont';

  this : super((_, _) => const []);

  set lineHeight(int value) {
    _lineHeight = value;
    clearAllFontInfos();
  }

  set fontFamily(String value) {
    _fontFamily = value;
    clearAllFontInfos();
  }

  @override
  FontInfo readFontInfo(BareFontInfo font) =>
      createTestFontInfo(lineHeight: _lineHeight, fontFamily: _fontFamily);
}
