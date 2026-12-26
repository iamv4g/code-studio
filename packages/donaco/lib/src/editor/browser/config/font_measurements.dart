import 'dart:math' as math;

import '../../../base/common/async.dart';
import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../../common/config/editor_options.dart';
import '../../common/config/font_info.dart';
import 'char_width_reader.dart';

/// How far a width may be from another one that counts as the same.
const _tolerance = 0.005;

/// Measures fonts, each once.
class FontMeasurements(final CharWidthReader _readCharWidths)
    extends Disposable {
  final Map<BareFontInfo, FontInfo> _cache = {};
  bool _hasRestored = false;
  bool _hasMeasured = false;

  late final Emitter<void> _onDidChange = registerDisposable(Emitter());

  /// Forgets the fonts that must be measured again.
  late final RunOnceScheduler _evictUntrustedReadings = registerDisposable(
    RunOnceScheduler(() {
      _cache.removeWhere((_, font) => !font.isTrusted);
      _onDidChange.fire(null);
    }, const Duration(seconds: 5)),
  );

  /// Fires when a font may have other widths than before.
  Event<void> get onDidChange => _onDidChange.event;

  /// Forgets all fonts, for example because one was installed.
  void clearAllFontInfos() {
    _cache.clear();
    _hasRestored = false;
    _hasMeasured = false;
    _evictUntrustedReadings.cancel();
    _onDidChange.fire(null);
  }

  /// The fonts that were measured, for [restoreFontInfos] at the next start. It
  /// is null if there are only restored ones, so that those that were saved stay
  /// as they are.
  List<FontInfo>? get measuredFontInfos => _hasRestored && !_hasMeasured
      ? null
      : [
          for (final font in _cache.values)
            if (font.isTrusted) font,
        ];

  /// Uses fonts that an earlier run measured, for a short time: they are measured
  /// again later, since another font may have been installed.
  void restoreFontInfos(List<FontInfo> fonts) {
    for (final font in fonts) {
      _cache[font.toBare()] = font;
      _hasRestored = true;
      _scheduleEviction();
    }
  }

  void _scheduleEviction() {
    if (!_evictUntrustedReadings.isScheduled) {
      _evictUntrustedReadings.schedule();
    }
  }

  FontInfo readFontInfo(BareFontInfo font) => _cache[font] ??= _read(font);

  FontInfo _read(BareFontInfo font) {
    _hasMeasured = true;
    final measured = _measure(font);
    if (measured.typicalHalfwidthCharacterWidth > 2 &&
        measured.typicalFullwidthCharacterWidth > 2 &&
        measured.spaceWidth > 2 &&
        measured.maxDigitWidth > 2) {
      return measured;
    }
    _scheduleEviction();
    return FontInfo.measured(
      font,
      isMonospace: measured.isMonospace,
      typicalHalfwidthCharacterWidth: math.max(
        measured.typicalHalfwidthCharacterWidth,
        5,
      ),
      typicalFullwidthCharacterWidth: math.max(
        measured.typicalFullwidthCharacterWidth,
        5,
      ),
      canUseHalfwidthRightwardsArrow: measured.canUseHalfwidthRightwardsArrow,
      spaceWidth: math.max(measured.spaceWidth, 5),
      middotWidth: math.max(measured.middotWidth, 5),
      wsmiddotWidth: math.max(measured.wsmiddotWidth, 5),
      maxDigitWidth: math.max(measured.maxDigitWidth, 5),
      isTrusted: false,
    );
  }

  FontInfo _measure(BareFontInfo font) {
    final digits = [
      for (final digit in ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'])
        CharWidthRequest(digit),
    ];
    const typicalHalfwidthCharacter = CharWidthRequest('n');
    const typicalFullwidthCharacter = CharWidthRequest('\uff4d');
    const space = CharWidthRequest(' ');
    const rightwardsArrow = CharWidthRequest('→');
    const halfwidthRightwardsArrow = CharWidthRequest('￫');
    const middot = CharWidthRequest('·');
    const wordSeparatorMiddleDot = CharWidthRequest('\u2e31');

    // In a monospace font these have the width of their characters.
    final monospace = [
      typicalHalfwidthCharacter,
      space,
      ...digits,
      rightwardsArrow,
      middot,
      for (final text in const ['|', '/', '-', '_', 'i', 'l', 'm', '%'])
        for (final type in CharWidthRequestType.values)
          CharWidthRequest(text, type),
      if (font.fontFeatureSettings != EditorFontLigatures.off.settings)
        for (final ligature in const ['fi', '<=', '=>', '==='])
          CharWidthRequest(ligature),
    ];
    final requests = [
      ...monospace,
      typicalFullwidthCharacter,
      halfwidthRightwardsArrow,
      wordSeparatorMiddleDot,
    ];
    final widths = Map.fromIterables(requests, _readCharWidths(font, requests));

    final width = widths[typicalHalfwidthCharacter]!;
    final arrowWidth = widths[halfwidthRightwardsArrow]!;
    final isMonospace = monospace.every(
      (request) =>
          (width * request.text.length - widths[request]!).abs() <= _tolerance,
    );
    return FontInfo.measured(
      font,
      isMonospace: isMonospace,
      typicalHalfwidthCharacterWidth: width,
      typicalFullwidthCharacterWidth: widths[typicalFullwidthCharacter]!,
      canUseHalfwidthRightwardsArrow:
          // using a halfwidth rightwards arrow would break monospace...
          (!isMonospace || (arrowWidth - width).abs() <= _tolerance) &&
          // using a halfwidth rightwards arrow would paint a larger arrow than
          // a regular rightwards arrow
          arrowWidth <= widths[rightwardsArrow]! + _tolerance,
      spaceWidth: widths[space]!,
      middotWidth: widths[middot]!,
      wsmiddotWidth: widths[wordSeparatorMiddleDot]!,
      maxDigitWidth: [for (final digit in digits) widths[digit]!]
          .reduce(math.max),
      isTrusted: true,
    );
  }
}
