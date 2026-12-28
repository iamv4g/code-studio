import 'package:donaco/src/editor/common/config/font_info.dart';

/// The font of upstream's `TestConfiguration`.
FontInfo createTestFontInfo({
  int lineHeight = 19,
  double typicalHalfwidthCharacterWidth = 10,
  double maxDigitWidth = 10,
  String fontFamily = 'mockFont',
}) => FontInfo(
  pixelRatio: 1,
  fontFamily: fontFamily,
  fontWeight: 'normal',
  fontSize: 14,
  fontFeatureSettings: '"liga" off, "calt" off',
  fontVariationSettings: 'normal',
  lineHeight: lineHeight,
  letterSpacing: 1.5,
  isMonospace: true,
  typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
  typicalFullwidthCharacterWidth: 20,
  canUseHalfwidthRightwardsArrow: true,
  spaceWidth: 10,
  middotWidth: 10,
  wsmiddotWidth: 10,
  maxDigitWidth: maxDigitWidth,
  isTrusted: true,
);
