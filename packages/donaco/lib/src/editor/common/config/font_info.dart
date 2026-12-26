import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../base/common/platform.dart';
import 'editor_options.dart';
import 'editor_zoom.dart';

/// The smallest height of a line, before the zoom. A smaller number in the
/// settings is a multiple of the size of the font.
const kMinimumLineHeight = 8;

/// The names that [EditorOption.fontFamily] has without a setting, as in CSS.
String get defaultFontFamily => switch (operatingSystem) {
  .macintosh => "Menlo, Monaco, 'Courier New', monospace",
  .windows => "Consolas, 'Courier New', monospace",
  .linux => "'Droid Sans Mono', monospace",
};

/// The size that [EditorOption.fontSize] has without a setting.
double get defaultFontSize => operatingSystem == .macintosh ? 12 : 14;

/// The height of a line for a font of size 1, without a setting. Determined
/// from empirical observations.
double get _goldenLineHeightRatio => operatingSystem == .macintosh ? 1.5 : 1.35;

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
  /// The font of [options] on a screen where a logical pixel has [pixelRatio]
  /// pixels, larger or smaller by the [editorZoom] unless [ignoreEditorZoom].
  factory fromOptions(
    ValidatedEditorOptions options, {
    required double pixelRatio,
    bool ignoreEditorZoom = false,
  }) {
    final fontSize = options.get(.fontSize);
    final setLineHeight = options.get(.lineHeight);
    final lineHeight = switch (setLineHeight) {
      0 => _goldenLineHeightRatio * fontSize,
      // Values too small to be line heights in pixels are in ems.
      < kMinimumLineHeight => setLineHeight * fontSize,
      _ => setLineHeight,
    };
    final zoom = ignoreEditorZoom ? 1.0 : editorZoom.factor;
    var fontWeight = options.get(.fontWeight);
    var fontVariations = options.get(.fontVariations);
    if (fontVariations == EditorFontVariations.translate) {
      if (fontWeight == 'normal' || fontWeight == 'bold') {
        fontVariations = .off;
      } else {
        fontVariations = EditorFontVariations("'wght' $fontWeight");
        fontWeight = 'normal';
      }
    }
    return BareFontInfo(
      pixelRatio: pixelRatio,
      fontFamily: options.get(.fontFamily),
      fontWeight: fontWeight,
      fontSize: fontSize * zoom,
      fontFeatureSettings: options.get(.fontLigatures).settings,
      fontVariationSettings: fontVariations.settings,
      lineHeight: (math.max(kMinimumLineHeight, lineHeight.round()) * zoom)
          .truncate(),
      letterSpacing: options.get(.letterSpacing),
    );
  }

  /// The names of the fonts to look for, one after the other: those of
  /// [fontFamily], then the default.
  List<String> get fontFamilies =>
      {..._namesIn(fontFamily), ..._namesIn(defaultFontFamily)}.toList();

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

final _fontName = RegExp(r'''"([^"]*)"|'([^']*)'|([^,"']+)''');

/// The names in a list of CSS, without their quotes.
Iterable<String> _namesIn(String fontFamily) sync* {
  for (final match in _fontName.allMatches(fontFamily)) {
    final name = (match[1] ?? match[2] ?? match[3]!).trim();
    if (name.isNotEmpty) {
      yield name;
    }
  }
}

/// Goes up when [FontInfo.toJson] or what is measured changes.
const _kJsonVersion = 2;

/// A font with what the view measured of it.
///
/// Two are equal only if everything is, as upstream compares the option.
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
  /// [font] with these widths.
  new measured(
    BareFontInfo font, {
    required bool isMonospace,
    required double typicalHalfwidthCharacterWidth,
    required double typicalFullwidthCharacterWidth,
    required bool canUseHalfwidthRightwardsArrow,
    required double spaceWidth,
    required double middotWidth,
    required double wsmiddotWidth,
    required double maxDigitWidth,
    required bool isTrusted,
  }) : this(
         pixelRatio: font.pixelRatio,
         fontFamily: font.fontFamily,
         fontWeight: font.fontWeight,
         fontSize: font.fontSize,
         fontFeatureSettings: font.fontFeatureSettings,
         fontVariationSettings: font.fontVariationSettings,
         lineHeight: font.lineHeight,
         letterSpacing: font.letterSpacing,
         isMonospace: isMonospace,
         typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
         typicalFullwidthCharacterWidth: typicalFullwidthCharacterWidth,
         canUseHalfwidthRightwardsArrow: canUseHalfwidthRightwardsArrow,
         spaceWidth: spaceWidth,
         middotWidth: middotWidth,
         wsmiddotWidth: wsmiddotWidth,
         maxDigitWidth: maxDigitWidth,
         isTrusted: isTrusted,
       );

  /// This font for a short time, until it can be measured again. No character is
  /// narrower than [minimumWidth].
  FontInfo untrusted({double minimumWidth = 0}) {
    double atLeast(double width) => math.max(width, minimumWidth);
    return FontInfo.measured(
      this,
      isMonospace: isMonospace,
      typicalHalfwidthCharacterWidth: atLeast(typicalHalfwidthCharacterWidth),
      typicalFullwidthCharacterWidth: atLeast(typicalFullwidthCharacterWidth),
      canUseHalfwidthRightwardsArrow: canUseHalfwidthRightwardsArrow,
      spaceWidth: atLeast(spaceWidth),
      middotWidth: atLeast(middotWidth),
      wsmiddotWidth: atLeast(wsmiddotWidth),
      maxDigitWidth: atLeast(maxDigitWidth),
      isTrusted: false,
    );
  }

  /// Reads what [toJson] gave, or null if another version wrote it or something
  /// is missing. The font [isTrusted] no more, since another one may have been
  /// installed in the meantime.
  static FontInfo? fromJson(Map<String, Object?> json) => switch (json) {
    {
      'version': _kJsonVersion,
      'pixelRatio': final num pixelRatio,
      'fontFamily': final String fontFamily,
      'fontWeight': final String fontWeight,
      'fontSize': final num fontSize,
      'fontFeatureSettings': final String fontFeatureSettings,
      'fontVariationSettings': final String fontVariationSettings,
      'lineHeight': final int lineHeight,
      'letterSpacing': final num letterSpacing,
      'isMonospace': final bool isMonospace,
      'typicalHalfwidthCharacterWidth': final num halfwidth,
      'typicalFullwidthCharacterWidth': final num fullwidth,
      'canUseHalfwidthRightwardsArrow': final bool canUseHalfwidthArrow,
      'spaceWidth': final num spaceWidth,
      'middotWidth': final num middotWidth,
      'wsmiddotWidth': final num wsmiddotWidth,
      'maxDigitWidth': final num maxDigitWidth,
    } =>
      FontInfo(
        pixelRatio: pixelRatio.toDouble(),
        fontFamily: fontFamily,
        fontWeight: fontWeight,
        fontSize: fontSize.toDouble(),
        fontFeatureSettings: fontFeatureSettings,
        fontVariationSettings: fontVariationSettings,
        lineHeight: lineHeight,
        letterSpacing: letterSpacing.toDouble(),
        isMonospace: isMonospace,
        typicalHalfwidthCharacterWidth: halfwidth.toDouble(),
        typicalFullwidthCharacterWidth: fullwidth.toDouble(),
        canUseHalfwidthRightwardsArrow: canUseHalfwidthArrow,
        spaceWidth: spaceWidth.toDouble(),
        middotWidth: middotWidth.toDouble(),
        wsmiddotWidth: wsmiddotWidth.toDouble(),
        maxDigitWidth: maxDigitWidth.toDouble(),
        isTrusted: false,
      ),
    _ => null,
  };

  /// To be written into a file and read again by [fromJson].
  Map<String, Object> toJson() => {
    'version': _kJsonVersion,
    'pixelRatio': pixelRatio,
    'fontFamily': fontFamily,
    'fontWeight': fontWeight,
    'fontSize': fontSize,
    'fontFeatureSettings': fontFeatureSettings,
    'fontVariationSettings': fontVariationSettings,
    'lineHeight': lineHeight,
    'letterSpacing': letterSpacing,
    'isMonospace': isMonospace,
    'typicalHalfwidthCharacterWidth': typicalHalfwidthCharacterWidth,
    'typicalFullwidthCharacterWidth': typicalFullwidthCharacterWidth,
    'canUseHalfwidthRightwardsArrow': canUseHalfwidthRightwardsArrow,
    'spaceWidth': spaceWidth,
    'middotWidth': middotWidth,
    'wsmiddotWidth': wsmiddotWidth,
    'maxDigitWidth': maxDigitWidth,
  };

  /// The font without what was measured.
  BareFontInfo toBare() => BareFontInfo(
    pixelRatio: pixelRatio,
    fontFamily: fontFamily,
    fontWeight: fontWeight,
    fontSize: fontSize,
    fontFeatureSettings: fontFeatureSettings,
    fontVariationSettings: fontVariationSettings,
    lineHeight: lineHeight,
    letterSpacing: letterSpacing,
  );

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
