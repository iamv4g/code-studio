import 'package:meta/meta.dart';

/// The font that the settings ask for.
@immutable
class const BareFontInfo({
  required final double pixelRatio,
  required final String fontFamily,
  required final String fontWeight,
  required final double fontSize,
  required final String fontFeatureSettings,
  required final String fontVariationSettings,
  required final int lineHeight,
  required final double letterSpacing,
}) {
  @override
  bool operator ==(Object other) =>
      other is BareFontInfo &&
      // A font that was measured is another one.
      runtimeType == other.runtimeType &&
      pixelRatio == other.pixelRatio &&
      fontFamily == other.fontFamily &&
      fontWeight == other.fontWeight &&
      fontSize == other.fontSize &&
      fontFeatureSettings == other.fontFeatureSettings &&
      fontVariationSettings == other.fontVariationSettings &&
      lineHeight == other.lineHeight &&
      letterSpacing == other.letterSpacing;

  @override
  int get hashCode => Object.hash(
    pixelRatio,
    fontFamily,
    fontWeight,
    fontSize,
    fontFeatureSettings,
    fontVariationSettings,
    lineHeight,
    letterSpacing,
  );
}

/// A font with what the view measured of it.
///
/// Two are equal only if everything is, as upstream compares the option. Its
/// method `equals` leaves out some of it and comes with the measuring.
class const FontInfo({
  required super.pixelRatio,
  required super.fontFamily,
  required super.fontWeight,
  required super.fontSize,
  required super.fontFeatureSettings,
  required super.fontVariationSettings,
  required super.lineHeight,
  required super.letterSpacing,
  required final bool isMonospace,
  required final double typicalHalfwidthCharacterWidth,
  required final double typicalFullwidthCharacterWidth,
  required final bool canUseHalfwidthRightwardsArrow,
  required final double spaceWidth,
  required final double middotWidth,
  required final double wsmiddotWidth,
  required final double maxDigitWidth,
  required final bool isTrusted,
}) extends BareFontInfo {
  /// Before anything was measured.
  const new unknown()
    : this(
        pixelRatio: 0,
        fontFamily: '',
        fontWeight: '',
        fontSize: 0,
        fontFeatureSettings: '',
        fontVariationSettings: '',
        lineHeight: 0,
        letterSpacing: 0,
        isMonospace: false,
        typicalHalfwidthCharacterWidth: 0,
        typicalFullwidthCharacterWidth: 0,
        canUseHalfwidthRightwardsArrow: false,
        spaceWidth: 0,
        middotWidth: 0,
        wsmiddotWidth: 0,
        maxDigitWidth: 0,
        isTrusted: false,
      );

  @override
  bool operator ==(Object other) =>
      other is FontInfo &&
      super == other &&
      isMonospace == other.isMonospace &&
      typicalHalfwidthCharacterWidth == other.typicalHalfwidthCharacterWidth &&
      typicalFullwidthCharacterWidth == other.typicalFullwidthCharacterWidth &&
      canUseHalfwidthRightwardsArrow == other.canUseHalfwidthRightwardsArrow &&
      spaceWidth == other.spaceWidth &&
      middotWidth == other.middotWidth &&
      wsmiddotWidth == other.wsmiddotWidth &&
      maxDigitWidth == other.maxDigitWidth &&
      isTrusted == other.isTrusted;

  @override
  int get hashCode => Object.hash(
    super.hashCode,
    isMonospace,
    typicalHalfwidthCharacterWidth,
    typicalFullwidthCharacterWidth,
    canUseHalfwidthRightwardsArrow,
    spaceWidth,
    middotWidth,
    wsmiddotWidth,
    maxDigitWidth,
    isTrusted,
  );
}
