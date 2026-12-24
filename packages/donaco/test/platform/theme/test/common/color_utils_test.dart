// Upstream: src/vs/platform/theme/test/common/colorUtils.test.ts
import 'package:donaco/src/base/common/color.dart';
import 'package:donaco/src/base/common/themables.dart';
import 'package:donaco/src/platform/theme/common/color_utils.dart';
import 'package:donaco/src/platform/theme/common/theme.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import 'test_theme_service.dart';

void main() {
  group('Color transforms', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('withOpacity replaces alpha without changing RGB', () {
      final theme = TestColorTheme();
      const colors = ['#123456', '#12345622', '#12345600'];

      expect(
        [
          for (final color in colors)
            ColorValue.withOpacity(.hex(color), 0.8).resolve(theme)?.rgba,
        ],
        [for (final _ in colors) Rgba(18, 52, 86, 0.8)],
      );
    });

    test('withOpacity resolves theme colours, nested transforms and missing colours', () {
      final theme = TestColorTheme({'source': '#12345622'});
      const source = ColorIdentifier('source');

      expect(
        [
          const ColorValue.withOpacity(source, 0.8).resolve(theme)?.rgba,
          const ColorValue.withOpacity(
            .lighten(source, 1),
            0.6,
          ).resolve(theme)?.rgba,
          const ColorValue.withOpacity(
            ColorIdentifier('missing'),
            0.8,
          ).resolve(theme),
        ],
        [Rgba(18, 52, 86, 0.8), Rgba(36, 104, 172, 0.6), null],
      );
    });

    test('withOpacity clamps alpha to its valid range', () {
      final theme = TestColorTheme();

      expect(
        [
          for (final opacity in const [0.0, 1.0, -1.0, 2.0])
            ColorValue.withOpacity(
              const .hex('#12345622'),
              opacity,
            ).resolve(theme)?.rgba,
        ],
        [
          Rgba(18, 52, 86, 0),
          Rgba(18, 52, 86, 1),
          Rgba(18, 52, 86, 0),
          Rgba(18, 52, 86, 1),
        ],
      );
    });
  });

  // Not in upstream.
  group('ColorValue', () {
    const white = ColorValue.hex('#ffffff');
    const black = ColorValue.hex('#000000');
    const missing = ColorIdentifier('missing');
    final theme = TestColorTheme({'gray': '#808080', 'half': '#ff000080'});
    const gray = ColorIdentifier('gray');
    const half = ColorIdentifier('half');

    String? resolve(ColorValue value) => value.resolve(theme)?.formatHexA();

    test('literals', () {
      expect(resolve(const .hex('#1234')), '#11223344');
      expect(resolve(const .hex('nonsense')), '#ff0000ff');
      expect(
        const RgbaColor(1, 2, 3, 0.35).resolve(theme).rgba,
        Rgba(1, 2, 3, 0.35),
      );
    });

    test('transforms change the color', () {
      expect(resolve(const .darken(gray, 0.5)), '#404040ff');
      expect(resolve(const .lighten(gray, 0.5)), '#c0c0c0ff');
      expect(resolve(const .transparent(half, 0.5)), '#ff000040');
    });

    test('transforms of a missing color are missing', () {
      for (final value in const <ColorValue>[
        missing,
        .darken(missing, 0.5),
        .lighten(missing, 0.5),
        .transparent(missing, 0.5),
        .opaque(missing, white),
        .opaque(missing, missing),
        .oneOf([]),
        .oneOf([missing]),
        .lessProminent(missing, white, factor: 0.3, transparency: 0.5),
      ]) {
        expect(value.resolve(theme), isNull);
      }
    });

    test('opaque', () {
      expect(resolve(const .opaque(half, white)), '#ff7e7eff');
      expect(resolve(const .opaque(half, missing)), '#ff000080');
    });

    test('oneOf takes the first color that the theme has', () {
      expect(resolve(const .oneOf([missing, half, white])), '#ff000080');
    });

    test('ifDefinedThenElse asks what the theme itself sets', () {
      expect(
        resolve(const .ifDefinedThenElse(gray, white, black)),
        '#ffffffff',
      );
      expect(
        resolve(const .ifDefinedThenElse(missing, white, black)),
        '#000000ff',
      );
    });

    test('lessProminent goes towards the background', () {
      ColorValue change(ColorValue background) =>
          .lessProminent(gray, background, factor: 0.3, transparency: 0.5);
      final color = EditorColor.fromHex('#808080');
      final light = EditorColor.fromHex('#ffffff');
      final dark = EditorColor.fromHex('#000000');

      expect(
        change(white).resolve(theme),
        color.toLighterThan(light, 0.3).fade(0.5),
      );
      expect(
        change(black).resolve(theme),
        color.toDarkerThan(dark, 0.3).fade(0.5),
      );
      expect(change(white).resolve(theme), isNot(change(black).resolve(theme)));
      expect(change(missing).resolve(theme), color.fade(0.3 * 0.5));
    });

    test('a reference equals every theme color with its name', () {
      const contribution = ColorContribution.all('gray', white);
      const other = ThemeColor('gray');
      final same = ColorIdentifier(['gr', 'ay'].join());

      expect(gray, same);
      expect(gray, other);
      expect(other, gray);
      expect(gray, contribution);
      expect(gray, isNot(half));
      expect(
        {gray.hashCode, same.hashCode, contribution.hashCode},
        {other.hashCode},
      );
      expect('$gray', 'ColorIdentifier(gray)');
    });
  });

  group('ColorRegistry', () {
    const color = ColorContribution(
      'a',
      dark: .hex('#000001'),
      light: .hex('#000002'),
      hcDark: .hex('#000003'),
      hcLight: null,
    );
    String? resolve(
      ColorRegistry registry,
      ThemeColor color, [
      TestColorTheme? theme,
    ]) => registry
        .resolveDefaultColor(color, theme ?? TestColorTheme())
        ?.formatHex();

    test('takes the default of the kind of theme', () {
      final registry = ColorRegistry(const [color]);

      expect(
        [
          for (final kind in EditorColorScheme.values)
            resolve(registry, const ThemeColor('a'), TestColorTheme({}, kind)),
        ],
        ['#000001', '#000002', '#000003', null],
      );
    });

    test('a default can refer to a color of the theme', () {
      final registry = ColorRegistry(const [
        color,
        .all('b', color),
        .all('c', null),
      ]);
      final theme = TestColorTheme({'a': '#123456'});

      expect(resolve(registry, const ThemeColor('b'), theme), '#123456');
      expect(resolve(registry, const ThemeColor('b')), isNull);
      expect(resolve(registry, const ThemeColor('c'), theme), isNull);
      expect(resolve(registry, const ThemeColor('d'), theme), isNull);
    });

    test('register adds a color or takes the place of one', () {
      final registry = ColorRegistry(const [color, .all('b', null)]);
      const again = ColorContribution.all('a', .hex('#111111'));
      const added = ColorContribution.all('c', .hex('#222222'));

      // Its own default, because the registry does not know it.
      expect(resolve(registry, added), '#222222');

      registry
        ..register(again)
        ..register(added);

      expect(registry.colors.map((color) => color.id), ['a', 'b', 'c']);
      expect(resolve(registry, const ThemeColor('a')), '#111111');
      // The registry goes before the default that the color carries.
      expect(resolve(registry, color), '#111111');
      expect(resolve(registry, const ThemeColor('c')), '#222222');
    });
  });
}
