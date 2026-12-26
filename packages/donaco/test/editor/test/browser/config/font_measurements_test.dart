// Upstream: src/vs/editor/test/browser/config/fontMeasurements.test.ts
import 'package:donaco/src/editor/browser/config/char_width_reader.dart';
import 'package:donaco/src/editor/browser/config/font_measurements.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/timers.dart';
import '../../../../base/test/common/utils.dart';

final _font = _fontWith();

BareFontInfo _fontWith({
  EditorFontLigatures ligatures = .off,
  double fontSize = 14,
}) => BareFontInfo(
  pixelRatio: 1,
  fontFamily: 'monospace',
  fontWeight: 'normal',
  fontSize: fontSize,
  fontFeatureSettings: ligatures.settings,
  fontVariationSettings: 'normal',
  lineHeight: 19,
  letterSpacing: 0,
);

/// A font of an earlier run.
final _restored = FontInfo.measured(
  _font,
  isMonospace: true,
  typicalHalfwidthCharacterWidth: 8,
  typicalFullwidthCharacterWidth: 14,
  canUseHalfwidthRightwardsArrow: true,
  spaceWidth: 8,
  middotWidth: 8,
  wsmiddotWidth: 14,
  maxDigitWidth: 8,
  isTrusted: false,
);

/// Characters of 8 pixels, but for those in [others]. The style is written
/// behind the text, as in `m bold`.
CharWidthReader _reader([
  Map<String, double> others = const {},
  void Function(String text)? onRead,
]) =>
    (font, requests) => [
      for (final CharWidthRequest(:text, :type) in requests)
        () {
          onRead?.call(text);
          final name = type == .regular ? text : '$text ${type.name}';
          return others[name] ?? (font.fontSize == 0 ? 0.0 : 8.0 * text.length);
        }(),
    ];

void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();

  void checkLigature(
    String probe,
    double widthDifference, {
    required bool isMonospace,
  }) {
    final measuredLigatures = <String>[];
    final fontMeasurements = store.add(
      FontMeasurements(
        _reader({probe: 8.0 * probe.length + widthDifference}, (text) {
          if (text.length > 1) {
            measuredLigatures.add(text);
          }
        }),
      ),
    );
    final fontInfo = fontMeasurements.readFontInfo(_fontWith(ligatures: .on));
    expect(fontInfo.isMonospace, isMonospace);
    expect(measuredLigatures, ['fi', '<=', '=>', '===']);
  }

  group('FontMeasurements', () {
    test('classifies width-preserving fi ligatures as monospace', () {
      checkLigature('fi', 0, isMonospace: true);
    });
    test(
      'classifies fi ligatures narrower just inside the tolerance as monospace',
      () {
        checkLigature('fi', -0.004, isMonospace: true);
      },
    );
    test(
      'classifies fi ligatures wider just inside the tolerance as monospace',
      () {
        checkLigature('fi', 0.004, isMonospace: true);
      },
    );
    test('classifies fi ligatures narrower just outside the tolerance as non-monospace', () {
      checkLigature('fi', -0.006, isMonospace: false);
    });
    test('classifies fi ligatures wider just outside the tolerance as non-monospace', () {
      checkLigature('fi', 0.006, isMonospace: false);
    });
    test('classifies width-preserving <= ligatures as monospace', () {
      checkLigature('<=', 0, isMonospace: true);
    });
    test(
      'classifies <= ligatures narrower just inside the tolerance as monospace',
      () {
        checkLigature('<=', -0.004, isMonospace: true);
      },
    );
    test(
      'classifies <= ligatures wider just inside the tolerance as monospace',
      () {
        checkLigature('<=', 0.004, isMonospace: true);
      },
    );
    test('classifies <= ligatures narrower just outside the tolerance as non-monospace', () {
      checkLigature('<=', -0.006, isMonospace: false);
    });
    test('classifies <= ligatures wider just outside the tolerance as non-monospace', () {
      checkLigature('<=', 0.006, isMonospace: false);
    });
    test('classifies width-preserving => ligatures as monospace', () {
      checkLigature('=>', 0, isMonospace: true);
    });
    test(
      'classifies => ligatures narrower just inside the tolerance as monospace',
      () {
        checkLigature('=>', -0.004, isMonospace: true);
      },
    );
    test(
      'classifies => ligatures wider just inside the tolerance as monospace',
      () {
        checkLigature('=>', 0.004, isMonospace: true);
      },
    );
    test('classifies => ligatures narrower just outside the tolerance as non-monospace', () {
      checkLigature('=>', -0.006, isMonospace: false);
    });
    test('classifies => ligatures wider just outside the tolerance as non-monospace', () {
      checkLigature('=>', 0.006, isMonospace: false);
    });
    test('classifies width-preserving === ligatures as monospace', () {
      checkLigature('===', 0, isMonospace: true);
    });
    test('classifies === ligatures narrower just inside the tolerance as monospace', () {
      checkLigature('===', -0.004, isMonospace: true);
    });
    test(
      'classifies === ligatures wider just inside the tolerance as monospace',
      () {
        checkLigature('===', 0.004, isMonospace: true);
      },
    );
    test('classifies === ligatures narrower just outside the tolerance as non-monospace', () {
      checkLigature('===', -0.006, isMonospace: false);
    });
    test('classifies === ligatures wider just outside the tolerance as non-monospace', () {
      checkLigature('===', 0.006, isMonospace: false);
    });

    test('preserves restored untrusted font information through eviction', () {
      withTime((elapse) {
        final fontMeasurements = store.add(FontMeasurements(_reader()));
        expect(fontMeasurements.measuredFontInfos, isEmpty);
        var changeCount = 0;
        store.add(fontMeasurements.onDidChange.listen((_) => changeCount++));

        fontMeasurements.restoreFontInfos([_restored]);
        expect(fontMeasurements.readFontInfo(_font).isTrusted, false);
        expect(fontMeasurements.measuredFontInfos, isNull);

        elapse(5000);

        expect(fontMeasurements.measuredFontInfos, isNull);
        expect(changeCount, 1);

        fontMeasurements.clearAllFontInfos();
        expect(fontMeasurements.measuredFontInfos, isEmpty);
      });
    });

    test('serializes empty current-session failed font measurements', () {
      final fontMeasurements = store.add(FontMeasurements(_reader()));
      final fontInfo = fontMeasurements.readFontInfo(_fontWith(fontSize: 0));
      expect(fontInfo.isTrusted, false);
      expect(fontMeasurements.measuredFontInfos, isEmpty);
    });
  });

  group('FontMeasurements, not in upstream:', () {
    FontInfo measure([
      Map<String, double> others = const {},
      EditorFontLigatures ligatures = .off,
    ]) {
      final fontMeasurements = FontMeasurements(_reader(others));
      try {
        return fontMeasurements.readFontInfo(_fontWith(ligatures: ligatures));
      } finally {
        fontMeasurements.dispose();
      }
    }

    test('gives each character its width', () {
      expect(
        measure({
          'n': 7,
          '\uff4d': 14,
          ' ': 6,
          '·': 5,
          '\u2e31': 4,
          '7': 9,
          '→': 11,
          '￫': 10,
        }),
        FontInfo.measured(
          _font,
          isMonospace: false,
          typicalHalfwidthCharacterWidth: 7,
          typicalFullwidthCharacterWidth: 14,
          canUseHalfwidthRightwardsArrow: true,
          spaceWidth: 6,
          middotWidth: 5,
          wsmiddotWidth: 4,
          maxDigitWidth: 9,
          isTrusted: true,
        ),
      );
    });

    test('takes a font for monospace if all its characters are as wide', () {
      expect(measure().isMonospace, true);
      expect(measure({'\uff4d': 16, '\u2e31': 5}).isMonospace, true);
      for (final text in [
        for (final text in ['|', '/', '-', '_', 'i', 'l', 'm', '%']) ...[
          text,
          '$text italic',
          '$text bold',
        ],
        for (var digit = 0; digit < 10; digit++) '$digit',
        'n',
        ' ',
        '→',
        '·',
      ]) {
        expect(measure({text: 8.006}).isMonospace, false, reason: text);
        expect(measure({text: 8.004}).isMonospace, true, reason: text);
      }
    });

    test('takes widths that differ by exactly the tolerance for the same', () {
      // Only beside a width of 0 is the difference exactly this number.
      final fontMeasurements = store.add(
        FontMeasurements(
          (_, requests) => [
            for (final request in requests) request.text == 'n' ? 0.005 : 0,
          ],
        ),
      );
      expect(fontMeasurements.readFontInfo(_font).isMonospace, true);
    });

    test('reads ligatures only of a font that has them', () {
      expect(measure({'fi': 9}).isMonospace, true);
      expect(measure({'fi': 9}, .on).isMonospace, false);
    });

    test('uses the halfwidth arrow if it is not larger than the other', () {
      expect(measure().canUseHalfwidthRightwardsArrow, true);
      expect(measure({'￫': 7}).canUseHalfwidthRightwardsArrow, false);
      expect(measure({'￫': 9}).canUseHalfwidthRightwardsArrow, false);
      // Not monospace
      const wide = {'→': 12.0};
      for (final (width, expected) in [
        (11.0, true),
        (12.0, true),
        (12.004, false),
      ]) {
        expect(
          measure({...wide, '￫': width}).canUseHalfwidthRightwardsArrow,
          expected,
        );
      }
    });

    test('gives characters without a width 5 pixels and tries again later', () {
      withTime((elapse) {
        final widths = <String, double>{};
        final fontMeasurements = store.add(FontMeasurements(_reader(widths)));
        var changes = 0;
        store.add(fontMeasurements.onDidChange.listen((_) => changes++));
        for (final text in ['n', '\uff4d', ' ']) {
          widths[text] = 2;
          final font = fontMeasurements.readFontInfo(_font);
          expect(font.isTrusted, false);
          expect(
            {
              'n': font.typicalHalfwidthCharacterWidth,
              '\uff4d': font.typicalFullwidthCharacterWidth,
              ' ': font.spaceWidth,
            },
            {'n': 8, '\uff4d': 8, ' ': 8, text: 5},
          );
          elapse(4999);
          expect(fontMeasurements.readFontInfo(_font), same(font));
          widths.remove(text);
          final before = changes;
          elapse(1);
          expect(changes, before + 1);
          expect(fontMeasurements.readFontInfo(_font).isTrusted, true);
          fontMeasurements.clearAllFontInfos();
        }
        for (var digit = 0; digit < 10; digit++) {
          widths['$digit'] = 2;
        }
        widths.addAll({'·': 1, '\u2e31': 1});
        final font = fontMeasurements.readFontInfo(_font);
        expect(font.isTrusted, false);
        expect([
          font.maxDigitWidth,
          font.middotWidth,
          font.wsmiddotWidth,
        ], everyElement(5));
      });
    });

    test('takes a font for so small if it is so three times', () {
      // Upstream measures both for ever.
      for (final (widths, space) in [
        ([1.5, 1.5, 1.5], 1.5),
        ([0.5, 0.5, 0.5], 0.5),
        ([1.5, 1.6, 1.6, 1.6], 1.6),
      ]) {
        withTime((elapse) {
          final others = <String, double>{};
          final fontMeasurements = store.add(FontMeasurements(_reader(others)));
          var changes = 0;
          store.add(fontMeasurements.onDidChange.listen((_) => changes++));
          late FontInfo font;
          for (final width in widths) {
            others[' '] = width;
            elapse(5000);
            font = fontMeasurements.readFontInfo(_font);
          }
          expect((font.spaceWidth, font.isTrusted), (space, true));
          final before = changes;
          elapse(60000);
          expect(changes, before);
          expect(fontMeasurements.readFontInfo(_font), same(font));

          // It is measured anew when a font was installed.
          fontMeasurements.clearAllFontInfos();
          expect(fontMeasurements.readFontInfo(_font).spaceWidth, 5);
        });
      }
    });

    test('goes on measuring a font without a width', () {
      withTime((elapse) {
        final others = <String, double>{' ': 0};
        final fontMeasurements = store.add(FontMeasurements(_reader(others)));
        for (var i = 0; i < 5; i++) {
          final font = fontMeasurements.readFontInfo(_font);
          expect((font.spaceWidth, font.isTrusted), (5, false));
          elapse(5000);
        }
        others[' '] = 8;
        final font = fontMeasurements.readFontInfo(_font);
        expect((font.spaceWidth, font.isTrusted), (8, true));
      });
    });

    test('waits five seconds before it takes a font for so small', () {
      withTime((elapse) {
        final others = <String, double>{' ': 1};
        final fontMeasurements = store.add(FontMeasurements(_reader(others)))
          ..restoreFontInfos([_restored]);
        elapse(4900);
        fontMeasurements.readFontInfo(_font);
        // Of the font that was restored.
        elapse(100);
        expect(fontMeasurements.readFontInfo(_font).isTrusted, false);
        others[' '] = 8;
        elapse(5000);
        expect(fontMeasurements.readFontInfo(_font).spaceWidth, 8);
      });
    });

    test('takes only readings one after the other for the truth', () {
      withTime((elapse) {
        final others = <String, double>{' ': 1};
        final fontMeasurements = store.add(FontMeasurements(_reader(others)))
          ..readFontInfo(_font);
        elapse(5000);
        expect(fontMeasurements.readFontInfo(_font).isTrusted, false);
        elapse(5000);
        others[' '] = 8;
        fontMeasurements
          ..readFontInfo(_font)
          ..restoreFontInfos([_restored])
          ..readFontInfo(_font);
        elapse(5000);
        others[' '] = 1;
        expect(fontMeasurements.readFontInfo(_font).isTrusted, false);
      });
    });

    test('tries again 5 seconds after the first font without a width', () {
      withTime((elapse) {
        final fontMeasurements = store.add(FontMeasurements(_reader({'n': 0})));
        var changes = 0;
        store.add(fontMeasurements.onDidChange.listen((_) => changes++));
        fontMeasurements.readFontInfo(_font);
        elapse(4000);
        fontMeasurements.readFontInfo(_fontWith(fontSize: 15));
        elapse(1000);
        expect(changes, 1);
      });
    });

    test('measures a restored font again, also one that was not saved', () {
      withTime((elapse) {
        final widths = <String, double>{};
        final fontMeasurements = store.add(FontMeasurements(_reader(widths)));
        final font = fontMeasurements.readFontInfo(_font);
        expect(font.isTrusted, true);
        fontMeasurements
          ..clearAllFontInfos()
          ..restoreFontInfos([font]);
        expect(fontMeasurements.measuredFontInfos, isNull);
        final restored = fontMeasurements.readFontInfo(_font);
        expect(restored, font.untrusted());
        expect(restored, isNot(font));

        widths['n'] = 9;
        elapse(5000);
        expect(
          fontMeasurements.readFontInfo(_font).typicalHalfwidthCharacterWidth,
          9,
        );
      });
    });

    test('finds a font also by one that was measured', () {
      final fontMeasurements = store.add(FontMeasurements(_reader()));
      final font = fontMeasurements.readFontInfo(_font);
      expect(fontMeasurements.readFontInfo(font), same(font));
      expect(fontMeasurements.measuredFontInfos, [font]);
    });

    test('measures a font once, until the fonts are cleared', () {
      var reads = 0;
      final fontMeasurements = store.add(
        FontMeasurements(_reader(const {}, (_) => reads++)),
      );
      var changes = 0;
      store.add(fontMeasurements.onDidChange.listen((_) => changes++));
      final font = fontMeasurements.readFontInfo(_font);
      final once = reads;
      expect(fontMeasurements.readFontInfo(_fontWith()), same(font));
      expect(reads, once);
      expect(fontMeasurements.measuredFontInfos, [font]);
      fontMeasurements.readFontInfo(_fontWith(fontSize: 15));
      expect(reads, 2 * once);

      expect(changes, 0);
      fontMeasurements.clearAllFontInfos();
      expect(changes, 1);
      expect(fontMeasurements.measuredFontInfos, isEmpty);
      fontMeasurements.readFontInfo(_font);
      expect(reads, 3 * once);
    });

    test('has nothing to try again after a clear or after its end', () {
      withTime((elapse) {
        for (final end in [
          (FontMeasurements it) => it.clearAllFontInfos(),
          (FontMeasurements it) => it.dispose(),
        ]) {
          final fontMeasurements = store.add(FontMeasurements(_reader()))
            ..restoreFontInfos([_restored]);
          var changes = 0;
          store.add(fontMeasurements.onDidChange.listen((_) => changes++));
          end(fontMeasurements);
          final before = changes;
          elapse(10000);
          expect(changes, before);
        }
      });
    });

    test('measures a restored font again after a while', () {
      withTime((elapse) {
        final fontMeasurements = store.add(
          FontMeasurements(_reader({'\uff4d': 15})),
        )..restoreFontInfos([_restored]);
        expect(fontMeasurements.readFontInfo(_font), _restored);
        elapse(5000);
        final font = fontMeasurements.readFontInfo(_font);
        expect(font.typicalFullwidthCharacterWidth, 15);
        expect(font.isTrusted, true);
        expect(fontMeasurements.measuredFontInfos, [font]);
      });
    });

    test('a restored font does not hide those that were measured', () {
      withTime((elapse) {
        final fontMeasurements = store.add(FontMeasurements(_reader()))
          ..restoreFontInfos([_restored]);
        final font = fontMeasurements.readFontInfo(_fontWith(fontSize: 15));
        expect(fontMeasurements.measuredFontInfos, [font]);
      });
    });
  });
}
