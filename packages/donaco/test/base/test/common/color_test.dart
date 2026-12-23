// Upstream: src/vs/base/test/common/color.test.ts
import 'package:donaco/src/base/common/color.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('Color', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('isLighterColor', () {
      final color1 = EditorColor.hsla(Hsla(60, 1, 0.5, 1));
      final color2 = EditorColor.hsla(Hsla(0, 0, 0.753, 1));

      expect(color1.isLighterThan(color2), isTrue);

      // Abyss theme
      expect(
        EditorColor.fromHex('#770811')
            .isLighterThan(EditorColor.fromHex('#000c18')),
        isTrue,
      );
    });

    test('getLighterColor', () {
      final color1 = EditorColor.hsla(Hsla(60, 1, 0.5, 1));
      final color2 = EditorColor.hsla(Hsla(0, 0, 0.753, 1));

      expect(color1.toLighterThan(color2).hsla, color1.hsla);
      expect(color2.toLighterThan(color1).hsla, Hsla(0, 0, 0.916, 1));
      expect(color2.toLighterThan(color1, 0.3).hsla, Hsla(0, 0, 0.851, 1));
      expect(color2.toLighterThan(color1, 0.7).hsla, Hsla(0, 0, 0.981, 1));
      expect(color2.toLighterThan(color1, 1).hsla, Hsla(0, 0, 1, 1));
    });

    test('isDarkerColor', () {
      final color1 = EditorColor.hsla(Hsla(60, 1, 0.5, 1));
      final color2 = EditorColor.hsla(Hsla(0, 0, 0.753, 1));

      expect(color2.isDarkerThan(color1), isTrue);
    });

    test('getDarkerColor', () {
      final color1 = EditorColor.hsla(Hsla(60, 1, 0.5, 1));
      final color2 = EditorColor.hsla(Hsla(0, 0, 0.753, 1));

      expect(color2.toDarkerThan(color1).hsla, color2.hsla);
      expect(color1.toDarkerThan(color2).hsla, Hsla(60, 1, 0.392, 1));
      expect(color1.toDarkerThan(color2, 0.3).hsla, Hsla(60, 1, 0.435, 1));
      expect(color1.toDarkerThan(color2, 0.7).hsla, Hsla(60, 1, 0.349, 1));
      expect(color1.toDarkerThan(color2, 1).hsla, Hsla(60, 1, 0.284, 1));

      // Abyss theme
      expect(
        EditorColor.fromHex('#770811')
            .toDarkerThan(EditorColor.fromHex('#000c18'), 0.4)
            .hsla,
        Hsla(355, 0.874, 0.157, 1),
      );
    });

    test('luminance', () {
      expect(EditorColor(Rgba(0, 0, 0, 1)).relativeLuminance, 0);
      expect(EditorColor(Rgba(255, 255, 255, 1)).relativeLuminance, 1);

      expect(EditorColor(Rgba(255, 0, 0, 1)).relativeLuminance, 0.2126);
      expect(EditorColor(Rgba(0, 255, 0, 1)).relativeLuminance, 0.7152);
      expect(EditorColor(Rgba(0, 0, 255, 1)).relativeLuminance, 0.0722);

      expect(EditorColor(Rgba(255, 255, 0, 1)).relativeLuminance, 0.9278);
      expect(EditorColor(Rgba(0, 255, 255, 1)).relativeLuminance, 0.7874);
      expect(EditorColor(Rgba(255, 0, 255, 1)).relativeLuminance, 0.2848);

      expect(EditorColor(Rgba(192, 192, 192, 1)).relativeLuminance, 0.5271);

      expect(EditorColor(Rgba(128, 128, 128, 1)).relativeLuminance, 0.2159);
      expect(EditorColor(Rgba(128, 0, 0, 1)).relativeLuminance, 0.0459);
      expect(EditorColor(Rgba(128, 128, 0, 1)).relativeLuminance, 0.2003);
      expect(EditorColor(Rgba(0, 128, 0, 1)).relativeLuminance, 0.1544);
      expect(EditorColor(Rgba(128, 0, 128, 1)).relativeLuminance, 0.0615);
      expect(EditorColor(Rgba(0, 128, 128, 1)).relativeLuminance, 0.17);
      expect(EditorColor(Rgba(0, 0, 128, 1)).relativeLuminance, 0.0156);
    });

    test('blending', () {
      expect(
        EditorColor(Rgba(0, 0, 0, 0)).blend(EditorColor(Rgba(243, 34, 43))),
        EditorColor(Rgba(243, 34, 43)),
      );
      expect(
        EditorColor(Rgba(255, 255, 255)).blend(EditorColor(Rgba(243, 34, 43))),
        EditorColor(Rgba(255, 255, 255)),
      );
      expect(
        EditorColor(Rgba(122, 122, 122, 0.7))
            .blend(EditorColor(Rgba(243, 34, 43))),
        EditorColor(Rgba(158, 95, 98)),
      );
      expect(
        EditorColor(Rgba(0, 0, 0, 0.58))
            .blend(EditorColor(Rgba(255, 255, 255, 0.33))),
        EditorColor(Rgba(49, 49, 49, 0.719)),
      );
    });

    group('toString', () {
      test('alpha channel', () {
        expect(EditorColor.fromHex('#00000000').toString(), 'rgba(0, 0, 0, 0)');
        expect(
          EditorColor.fromHex('#00000080').toString(),
          'rgba(0, 0, 0, 0.5)',
        );
        expect(EditorColor.fromHex('#000000FF').toString(), '#000000');
      });

      test('opaque', () {
        expect(
          EditorColor.fromHex('#000000').toString().toUpperCase(),
          '#000000'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#FFFFFF').toString().toUpperCase(),
          '#FFFFFF'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#FF0000').toString().toUpperCase(),
          '#FF0000'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#00FF00').toString().toUpperCase(),
          '#00FF00'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#0000FF').toString().toUpperCase(),
          '#0000FF'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#FFFF00').toString().toUpperCase(),
          '#FFFF00'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#00FFFF').toString().toUpperCase(),
          '#00FFFF'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#FF00FF').toString().toUpperCase(),
          '#FF00FF'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#C0C0C0').toString().toUpperCase(),
          '#C0C0C0'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#808080').toString().toUpperCase(),
          '#808080'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#800000').toString().toUpperCase(),
          '#800000'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#808000').toString().toUpperCase(),
          '#808000'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#008000').toString().toUpperCase(),
          '#008000'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#800080').toString().toUpperCase(),
          '#800080'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#008080').toString().toUpperCase(),
          '#008080'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#000080').toString().toUpperCase(),
          '#000080'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#010203').toString().toUpperCase(),
          '#010203'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#040506').toString().toUpperCase(),
          '#040506'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#070809').toString().toUpperCase(),
          '#070809'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#0a0A0a').toString().toUpperCase(),
          '#0a0A0a'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#0b0B0b').toString().toUpperCase(),
          '#0b0B0b'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#0c0C0c').toString().toUpperCase(),
          '#0c0C0c'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#0d0D0d').toString().toUpperCase(),
          '#0d0D0d'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#0e0E0e').toString().toUpperCase(),
          '#0e0E0e'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#0f0F0f').toString().toUpperCase(),
          '#0f0F0f'.toUpperCase(),
        );
        expect(
          EditorColor.fromHex('#a0A0a0').toString().toUpperCase(),
          '#a0A0a0'.toUpperCase(),
        );
      });
    });

    group('toNumber32Bit', () {
      test('alpha channel', () {
        expect(EditorColor.fromHex('#00000000').toNumber32Bit(), 0x00000000);
        expect(EditorColor.fromHex('#00000080').toNumber32Bit(), 0x00000080);
        expect(EditorColor.fromHex('#000000FF').toNumber32Bit(), 0x000000FF);
      });

      test('opaque', () {
        expect(EditorColor.fromHex('#000000').toNumber32Bit(), 0x000000FF);
        expect(EditorColor.fromHex('#FFFFFF').toNumber32Bit(), 0xFFFFFFFF);
        expect(EditorColor.fromHex('#FF0000').toNumber32Bit(), 0xFF0000FF);
        expect(EditorColor.fromHex('#00FF00').toNumber32Bit(), 0x00FF00FF);
        expect(EditorColor.fromHex('#0000FF').toNumber32Bit(), 0x0000FFFF);
        expect(EditorColor.fromHex('#FFFF00').toNumber32Bit(), 0xFFFF00FF);
        expect(EditorColor.fromHex('#00FFFF').toNumber32Bit(), 0x00FFFFFF);
        expect(EditorColor.fromHex('#FF00FF').toNumber32Bit(), 0xFF00FFFF);
        expect(EditorColor.fromHex('#C0C0C0').toNumber32Bit(), 0xC0C0C0FF);
        expect(EditorColor.fromHex('#808080').toNumber32Bit(), 0x808080FF);
        expect(EditorColor.fromHex('#800000').toNumber32Bit(), 0x800000FF);
        expect(EditorColor.fromHex('#808000').toNumber32Bit(), 0x808000FF);
        expect(EditorColor.fromHex('#008000').toNumber32Bit(), 0x008000FF);
        expect(EditorColor.fromHex('#800080').toNumber32Bit(), 0x800080FF);
        expect(EditorColor.fromHex('#008080').toNumber32Bit(), 0x008080FF);
        expect(EditorColor.fromHex('#000080').toNumber32Bit(), 0x000080FF);
        expect(EditorColor.fromHex('#010203').toNumber32Bit(), 0x010203FF);
        expect(EditorColor.fromHex('#040506').toNumber32Bit(), 0x040506FF);
        expect(EditorColor.fromHex('#070809').toNumber32Bit(), 0x070809FF);
        expect(EditorColor.fromHex('#0a0A0a').toNumber32Bit(), 0x0a0A0aFF);
        expect(EditorColor.fromHex('#0b0B0b').toNumber32Bit(), 0x0b0B0bFF);
        expect(EditorColor.fromHex('#0c0C0c').toNumber32Bit(), 0x0c0C0cFF);
        expect(EditorColor.fromHex('#0d0D0d').toNumber32Bit(), 0x0d0D0dFF);
        expect(EditorColor.fromHex('#0e0E0e').toNumber32Bit(), 0x0e0E0eFF);
        expect(EditorColor.fromHex('#0f0F0f').toNumber32Bit(), 0x0f0F0fFF);
        expect(EditorColor.fromHex('#a0A0a0').toNumber32Bit(), 0xa0A0a0FF);
      });
    });

    group('HSLA', () {
      test('HSLA.toRGBA', () {
        expect(Hsla(0, 0, 0, 0).toRgba(), Rgba(0, 0, 0, 0));
        expect(Hsla(0, 0, 0, 1).toRgba(), Rgba(0, 0, 0, 1));
        expect(Hsla(0, 0, 1, 1).toRgba(), Rgba(255, 255, 255, 1));

        expect(Hsla(0, 1, 0.5, 1).toRgba(), Rgba(255, 0, 0, 1));
        expect(Hsla(120, 1, 0.5, 1).toRgba(), Rgba(0, 255, 0, 1));
        expect(Hsla(240, 1, 0.5, 1).toRgba(), Rgba(0, 0, 255, 1));

        expect(Hsla(60, 1, 0.5, 1).toRgba(), Rgba(255, 255, 0, 1));
        expect(Hsla(180, 1, 0.5, 1).toRgba(), Rgba(0, 255, 255, 1));
        expect(Hsla(300, 1, 0.5, 1).toRgba(), Rgba(255, 0, 255, 1));

        expect(Hsla(0, 0, 0.753, 1).toRgba(), Rgba(192, 192, 192, 1));

        expect(Hsla(0, 0, 0.502, 1).toRgba(), Rgba(128, 128, 128, 1));
        expect(Hsla(0, 1, 0.251, 1).toRgba(), Rgba(128, 0, 0, 1));
        expect(Hsla(60, 1, 0.251, 1).toRgba(), Rgba(128, 128, 0, 1));
        expect(Hsla(120, 1, 0.251, 1).toRgba(), Rgba(0, 128, 0, 1));
        expect(Hsla(300, 1, 0.251, 1).toRgba(), Rgba(128, 0, 128, 1));
        expect(Hsla(180, 1, 0.251, 1).toRgba(), Rgba(0, 128, 128, 1));
        expect(Hsla(240, 1, 0.251, 1).toRgba(), Rgba(0, 0, 128, 1));
      });

      test('HSLA.fromRGBA', () {
        expect(Hsla.fromRgba(Rgba(0, 0, 0, 0)), Hsla(0, 0, 0, 0));
        expect(Hsla.fromRgba(Rgba(0, 0, 0, 1)), Hsla(0, 0, 0, 1));
        expect(Hsla.fromRgba(Rgba(255, 255, 255, 1)), Hsla(0, 0, 1, 1));

        expect(Hsla.fromRgba(Rgba(255, 0, 0, 1)), Hsla(0, 1, 0.5, 1));
        expect(Hsla.fromRgba(Rgba(0, 255, 0, 1)), Hsla(120, 1, 0.5, 1));
        expect(Hsla.fromRgba(Rgba(0, 0, 255, 1)), Hsla(240, 1, 0.5, 1));

        expect(Hsla.fromRgba(Rgba(255, 255, 0, 1)), Hsla(60, 1, 0.5, 1));
        expect(Hsla.fromRgba(Rgba(0, 255, 255, 1)), Hsla(180, 1, 0.5, 1));
        expect(Hsla.fromRgba(Rgba(255, 0, 255, 1)), Hsla(300, 1, 0.5, 1));

        expect(Hsla.fromRgba(Rgba(192, 192, 192, 1)), Hsla(0, 0, 0.753, 1));

        expect(Hsla.fromRgba(Rgba(128, 128, 128, 1)), Hsla(0, 0, 0.502, 1));
        expect(Hsla.fromRgba(Rgba(128, 0, 0, 1)), Hsla(0, 1, 0.251, 1));
        expect(Hsla.fromRgba(Rgba(128, 128, 0, 1)), Hsla(60, 1, 0.251, 1));
        expect(Hsla.fromRgba(Rgba(0, 128, 0, 1)), Hsla(120, 1, 0.251, 1));
        expect(Hsla.fromRgba(Rgba(128, 0, 128, 1)), Hsla(300, 1, 0.251, 1));
        expect(Hsla.fromRgba(Rgba(0, 128, 128, 1)), Hsla(180, 1, 0.251, 1));
        expect(Hsla.fromRgba(Rgba(0, 0, 128, 1)), Hsla(240, 1, 0.251, 1));
      });
    });

    group('HSVA', () {
      test('HSVA.toRGBA', () {
        expect(Hsva(0, 0, 0, 0).toRgba(), Rgba(0, 0, 0, 0));
        expect(Hsva(0, 0, 0, 1).toRgba(), Rgba(0, 0, 0, 1));
        expect(Hsva(0, 0, 1, 1).toRgba(), Rgba(255, 255, 255, 1));

        expect(Hsva(0, 1, 1, 1).toRgba(), Rgba(255, 0, 0, 1));
        expect(Hsva(120, 1, 1, 1).toRgba(), Rgba(0, 255, 0, 1));
        expect(Hsva(240, 1, 1, 1).toRgba(), Rgba(0, 0, 255, 1));

        expect(Hsva(60, 1, 1, 1).toRgba(), Rgba(255, 255, 0, 1));
        expect(Hsva(180, 1, 1, 1).toRgba(), Rgba(0, 255, 255, 1));
        expect(Hsva(300, 1, 1, 1).toRgba(), Rgba(255, 0, 255, 1));

        expect(Hsva(0, 0, 0.753, 1).toRgba(), Rgba(192, 192, 192, 1));

        expect(Hsva(0, 0, 0.502, 1).toRgba(), Rgba(128, 128, 128, 1));
        expect(Hsva(0, 1, 0.502, 1).toRgba(), Rgba(128, 0, 0, 1));
        expect(Hsva(60, 1, 0.502, 1).toRgba(), Rgba(128, 128, 0, 1));
        expect(Hsva(120, 1, 0.502, 1).toRgba(), Rgba(0, 128, 0, 1));
        expect(Hsva(300, 1, 0.502, 1).toRgba(), Rgba(128, 0, 128, 1));
        expect(Hsva(180, 1, 0.502, 1).toRgba(), Rgba(0, 128, 128, 1));
        expect(Hsva(240, 1, 0.502, 1).toRgba(), Rgba(0, 0, 128, 1));

        expect(Hsva(360, 0, 0, 0).toRgba(), Rgba(0, 0, 0, 0));
        expect(Hsva(360, 0, 0, 1).toRgba(), Rgba(0, 0, 0, 1));
        expect(Hsva(360, 0, 1, 1).toRgba(), Rgba(255, 255, 255, 1));
        expect(Hsva(360, 1, 1, 1).toRgba(), Rgba(255, 0, 0, 1));
        expect(Hsva(360, 0, 0.753, 1).toRgba(), Rgba(192, 192, 192, 1));
        expect(Hsva(360, 0, 0.502, 1).toRgba(), Rgba(128, 128, 128, 1));
        expect(Hsva(360, 1, 0.502, 1).toRgba(), Rgba(128, 0, 0, 1));
      });

      test('HSVA.fromRGBA', () {
        expect(Hsva.fromRgba(Rgba(0, 0, 0, 0)), Hsva(0, 0, 0, 0));
        expect(Hsva.fromRgba(Rgba(0, 0, 0, 1)), Hsva(0, 0, 0, 1));
        expect(Hsva.fromRgba(Rgba(255, 255, 255, 1)), Hsva(0, 0, 1, 1));

        expect(Hsva.fromRgba(Rgba(255, 0, 0, 1)), Hsva(0, 1, 1, 1));
        expect(Hsva.fromRgba(Rgba(0, 255, 0, 1)), Hsva(120, 1, 1, 1));
        expect(Hsva.fromRgba(Rgba(0, 0, 255, 1)), Hsva(240, 1, 1, 1));

        expect(Hsva.fromRgba(Rgba(255, 255, 0, 1)), Hsva(60, 1, 1, 1));
        expect(Hsva.fromRgba(Rgba(0, 255, 255, 1)), Hsva(180, 1, 1, 1));
        expect(Hsva.fromRgba(Rgba(255, 0, 255, 1)), Hsva(300, 1, 1, 1));

        expect(Hsva.fromRgba(Rgba(192, 192, 192, 1)), Hsva(0, 0, 0.753, 1));

        expect(Hsva.fromRgba(Rgba(128, 128, 128, 1)), Hsva(0, 0, 0.502, 1));
        expect(Hsva.fromRgba(Rgba(128, 0, 0, 1)), Hsva(0, 1, 0.502, 1));
        expect(Hsva.fromRgba(Rgba(128, 128, 0, 1)), Hsva(60, 1, 0.502, 1));
        expect(Hsva.fromRgba(Rgba(0, 128, 0, 1)), Hsva(120, 1, 0.502, 1));
        expect(Hsva.fromRgba(Rgba(128, 0, 128, 1)), Hsva(300, 1, 0.502, 1));
        expect(Hsva.fromRgba(Rgba(0, 128, 128, 1)), Hsva(180, 1, 0.502, 1));
        expect(Hsva.fromRgba(Rgba(0, 0, 128, 1)), Hsva(240, 1, 0.502, 1));
      });

      test('Keep hue value when saturation is 0', () {
        expect(Hsva(10, 0, 0, 0).toRgba(), Hsva(20, 0, 0, 0).toRgba());
        expect(
          EditorColor.hsva(Hsva(10, 0, 0, 0)).rgba,
          EditorColor.hsva(Hsva(20, 0, 0, 0)).rgba,
        );
        expect(
          EditorColor.hsva(Hsva(10, 0, 0, 0)).hsva,
          isNot(EditorColor.hsva(Hsva(20, 0, 0, 0)).hsva),
        );
      });

      test('bug#36240', () {
        expect(
          Hsva.fromRgba(Rgba(92, 106, 196, 1)),
          Hsva(232, 0.531, 0.769, 1),
        );
        expect(
          Hsva.fromRgba(Rgba(92, 106, 196, 1)).toRgba(),
          Rgba(92, 106, 196, 1),
        );
      });
    });

    group('Format', () {
      group('CSS', () {
        group('parse', () {
          test('invalid', () {
            expect(EditorColor.parse(''), isNull);
            expect(EditorColor.parse('#'), isNull);
            expect(EditorColor.parse('#0102030'), isNull);
          });

          test('transparent', () {
            expect(EditorColor.parse('transparent')!.rgba, Rgba(0, 0, 0, 0));
          });

          test('named keyword', () {
            expect(
              EditorColor.parse('aliceblue')!.rgba,
              Rgba(240, 248, 255, 1),
            );
            expect(
              EditorColor.parse('antiquewhite')!.rgba,
              Rgba(250, 235, 215, 1),
            );
            expect(EditorColor.parse('aqua')!.rgba, Rgba(0, 255, 255, 1));
            expect(
              EditorColor.parse('aquamarine')!.rgba,
              Rgba(127, 255, 212, 1),
            );
            expect(EditorColor.parse('azure')!.rgba, Rgba(240, 255, 255, 1));
            expect(EditorColor.parse('beige')!.rgba, Rgba(245, 245, 220, 1));
            expect(EditorColor.parse('bisque')!.rgba, Rgba(255, 228, 196, 1));
            expect(EditorColor.parse('black')!.rgba, Rgba(0, 0, 0, 1));
            expect(
              EditorColor.parse('blanchedalmond')!.rgba,
              Rgba(255, 235, 205, 1),
            );
            expect(EditorColor.parse('blue')!.rgba, Rgba(0, 0, 255, 1));
            expect(
              EditorColor.parse('blueviolet')!.rgba,
              Rgba(138, 43, 226, 1),
            );
            expect(EditorColor.parse('brown')!.rgba, Rgba(165, 42, 42, 1));
            expect(
              EditorColor.parse('burlywood')!.rgba,
              Rgba(222, 184, 135, 1),
            );
            expect(EditorColor.parse('cadetblue')!.rgba, Rgba(95, 158, 160, 1));
            expect(EditorColor.parse('chartreuse')!.rgba, Rgba(127, 255, 0, 1));
            expect(EditorColor.parse('chocolate')!.rgba, Rgba(210, 105, 30, 1));
            expect(EditorColor.parse('coral')!.rgba, Rgba(255, 127, 80, 1));
            expect(
              EditorColor.parse('cornflowerblue')!.rgba,
              Rgba(100, 149, 237, 1),
            );
            expect(EditorColor.parse('cornsilk')!.rgba, Rgba(255, 248, 220, 1));
            expect(EditorColor.parse('crimson')!.rgba, Rgba(220, 20, 60, 1));
            expect(EditorColor.parse('cyan')!.rgba, Rgba(0, 255, 255, 1));
            expect(EditorColor.parse('darkblue')!.rgba, Rgba(0, 0, 139, 1));
            expect(EditorColor.parse('darkcyan')!.rgba, Rgba(0, 139, 139, 1));
            expect(
              EditorColor.parse('darkgoldenrod')!.rgba,
              Rgba(184, 134, 11, 1),
            );
            expect(EditorColor.parse('darkgray')!.rgba, Rgba(169, 169, 169, 1));
            expect(EditorColor.parse('darkgreen')!.rgba, Rgba(0, 100, 0, 1));
            expect(EditorColor.parse('darkgrey')!.rgba, Rgba(169, 169, 169, 1));
            expect(
              EditorColor.parse('darkkhaki')!.rgba,
              Rgba(189, 183, 107, 1),
            );
            expect(
              EditorColor.parse('darkmagenta')!.rgba,
              Rgba(139, 0, 139, 1),
            );
            expect(
              EditorColor.parse('darkolivegreen')!.rgba,
              Rgba(85, 107, 47, 1),
            );
            expect(EditorColor.parse('darkorange')!.rgba, Rgba(255, 140, 0, 1));
            expect(
              EditorColor.parse('darkorchid')!.rgba,
              Rgba(153, 50, 204, 1),
            );
            expect(EditorColor.parse('darkred')!.rgba, Rgba(139, 0, 0, 1));
            expect(
              EditorColor.parse('darksalmon')!.rgba,
              Rgba(233, 150, 122, 1),
            );
            expect(
              EditorColor.parse('darkseagreen')!.rgba,
              Rgba(143, 188, 143, 1),
            );
            expect(
              EditorColor.parse('darkslateblue')!.rgba,
              Rgba(72, 61, 139, 1),
            );
            expect(
              EditorColor.parse('darkslategray')!.rgba,
              Rgba(47, 79, 79, 1),
            );
            expect(
              EditorColor.parse('darkslategrey')!.rgba,
              Rgba(47, 79, 79, 1),
            );
            expect(
              EditorColor.parse('darkturquoise')!.rgba,
              Rgba(0, 206, 209, 1),
            );
            expect(EditorColor.parse('darkviolet')!.rgba, Rgba(148, 0, 211, 1));
            expect(EditorColor.parse('deeppink')!.rgba, Rgba(255, 20, 147, 1));
            expect(
              EditorColor.parse('deepskyblue')!.rgba,
              Rgba(0, 191, 255, 1),
            );
            expect(EditorColor.parse('dimgray')!.rgba, Rgba(105, 105, 105, 1));
            expect(EditorColor.parse('dimgrey')!.rgba, Rgba(105, 105, 105, 1));
            expect(
              EditorColor.parse('dodgerblue')!.rgba,
              Rgba(30, 144, 255, 1),
            );
            expect(EditorColor.parse('firebrick')!.rgba, Rgba(178, 34, 34, 1));
            expect(
              EditorColor.parse('floralwhite')!.rgba,
              Rgba(255, 250, 240, 1),
            );
            expect(
              EditorColor.parse('forestgreen')!.rgba,
              Rgba(34, 139, 34, 1),
            );
            expect(EditorColor.parse('fuchsia')!.rgba, Rgba(255, 0, 255, 1));
            expect(
              EditorColor.parse('gainsboro')!.rgba,
              Rgba(220, 220, 220, 1),
            );
            expect(
              EditorColor.parse('ghostwhite')!.rgba,
              Rgba(248, 248, 255, 1),
            );
            expect(EditorColor.parse('gold')!.rgba, Rgba(255, 215, 0, 1));
            expect(EditorColor.parse('goldenrod')!.rgba, Rgba(218, 165, 32, 1));
            expect(EditorColor.parse('gray')!.rgba, Rgba(128, 128, 128, 1));
            expect(EditorColor.parse('green')!.rgba, Rgba(0, 128, 0, 1));
            expect(
              EditorColor.parse('greenyellow')!.rgba,
              Rgba(173, 255, 47, 1),
            );
            expect(EditorColor.parse('grey')!.rgba, Rgba(128, 128, 128, 1));
            expect(EditorColor.parse('honeydew')!.rgba, Rgba(240, 255, 240, 1));
            expect(EditorColor.parse('hotpink')!.rgba, Rgba(255, 105, 180, 1));
            expect(EditorColor.parse('indianred')!.rgba, Rgba(205, 92, 92, 1));
            expect(EditorColor.parse('indigo')!.rgba, Rgba(75, 0, 130, 1));
            expect(EditorColor.parse('ivory')!.rgba, Rgba(255, 255, 240, 1));
            expect(EditorColor.parse('khaki')!.rgba, Rgba(240, 230, 140, 1));
            expect(EditorColor.parse('lavender')!.rgba, Rgba(230, 230, 250, 1));
            expect(
              EditorColor.parse('lavenderblush')!.rgba,
              Rgba(255, 240, 245, 1),
            );
            expect(EditorColor.parse('lawngreen')!.rgba, Rgba(124, 252, 0, 1));
            expect(
              EditorColor.parse('lemonchiffon')!.rgba,
              Rgba(255, 250, 205, 1),
            );
            expect(
              EditorColor.parse('lightblue')!.rgba,
              Rgba(173, 216, 230, 1),
            );
            expect(
              EditorColor.parse('lightcoral')!.rgba,
              Rgba(240, 128, 128, 1),
            );
            expect(
              EditorColor.parse('lightcyan')!.rgba,
              Rgba(224, 255, 255, 1),
            );
            expect(
              EditorColor.parse('lightgoldenrodyellow')!.rgba,
              Rgba(250, 250, 210, 1),
            );
            expect(
              EditorColor.parse('lightgray')!.rgba,
              Rgba(211, 211, 211, 1),
            );
            expect(
              EditorColor.parse('lightgreen')!.rgba,
              Rgba(144, 238, 144, 1),
            );
            expect(
              EditorColor.parse('lightgrey')!.rgba,
              Rgba(211, 211, 211, 1),
            );
            expect(
              EditorColor.parse('lightpink')!.rgba,
              Rgba(255, 182, 193, 1),
            );
            expect(
              EditorColor.parse('lightsalmon')!.rgba,
              Rgba(255, 160, 122, 1),
            );
            expect(
              EditorColor.parse('lightseagreen')!.rgba,
              Rgba(32, 178, 170, 1),
            );
            expect(
              EditorColor.parse('lightskyblue')!.rgba,
              Rgba(135, 206, 250, 1),
            );
            expect(
              EditorColor.parse('lightslategray')!.rgba,
              Rgba(119, 136, 153, 1),
            );
            expect(
              EditorColor.parse('lightslategrey')!.rgba,
              Rgba(119, 136, 153, 1),
            );
            expect(
              EditorColor.parse('lightsteelblue')!.rgba,
              Rgba(176, 196, 222, 1),
            );
            expect(
              EditorColor.parse('lightyellow')!.rgba,
              Rgba(255, 255, 224, 1),
            );
            expect(EditorColor.parse('lime')!.rgba, Rgba(0, 255, 0, 1));
            expect(EditorColor.parse('limegreen')!.rgba, Rgba(50, 205, 50, 1));
            expect(EditorColor.parse('linen')!.rgba, Rgba(250, 240, 230, 1));
            expect(EditorColor.parse('magenta')!.rgba, Rgba(255, 0, 255, 1));
            expect(EditorColor.parse('maroon')!.rgba, Rgba(128, 0, 0, 1));
            expect(
              EditorColor.parse('mediumaquamarine')!.rgba,
              Rgba(102, 205, 170, 1),
            );
            expect(EditorColor.parse('mediumblue')!.rgba, Rgba(0, 0, 205, 1));
            expect(
              EditorColor.parse('mediumorchid')!.rgba,
              Rgba(186, 85, 211, 1),
            );
            expect(
              EditorColor.parse('mediumpurple')!.rgba,
              Rgba(147, 112, 219, 1),
            );
            expect(
              EditorColor.parse('mediumseagreen')!.rgba,
              Rgba(60, 179, 113, 1),
            );
            expect(
              EditorColor.parse('mediumslateblue')!.rgba,
              Rgba(123, 104, 238, 1),
            );
            expect(
              EditorColor.parse('mediumspringgreen')!.rgba,
              Rgba(0, 250, 154, 1),
            );
            expect(
              EditorColor.parse('mediumturquoise')!.rgba,
              Rgba(72, 209, 204, 1),
            );
            expect(
              EditorColor.parse('mediumvioletred')!.rgba,
              Rgba(199, 21, 133, 1),
            );
            expect(
              EditorColor.parse('midnightblue')!.rgba,
              Rgba(25, 25, 112, 1),
            );
            expect(
              EditorColor.parse('mintcream')!.rgba,
              Rgba(245, 255, 250, 1),
            );
            expect(
              EditorColor.parse('mistyrose')!.rgba,
              Rgba(255, 228, 225, 1),
            );
            expect(EditorColor.parse('moccasin')!.rgba, Rgba(255, 228, 181, 1));
            expect(
              EditorColor.parse('navajowhite')!.rgba,
              Rgba(255, 222, 173, 1),
            );
            expect(EditorColor.parse('navy')!.rgba, Rgba(0, 0, 128, 1));
            expect(EditorColor.parse('oldlace')!.rgba, Rgba(253, 245, 230, 1));
            expect(EditorColor.parse('olive')!.rgba, Rgba(128, 128, 0, 1));
            expect(EditorColor.parse('olivedrab')!.rgba, Rgba(107, 142, 35, 1));
            expect(EditorColor.parse('orange')!.rgba, Rgba(255, 165, 0, 1));
            expect(EditorColor.parse('orangered')!.rgba, Rgba(255, 69, 0, 1));
            expect(EditorColor.parse('orchid')!.rgba, Rgba(218, 112, 214, 1));
            expect(
              EditorColor.parse('palegoldenrod')!.rgba,
              Rgba(238, 232, 170, 1),
            );
            expect(
              EditorColor.parse('palegreen')!.rgba,
              Rgba(152, 251, 152, 1),
            );
            expect(
              EditorColor.parse('paleturquoise')!.rgba,
              Rgba(175, 238, 238, 1),
            );
            expect(
              EditorColor.parse('palevioletred')!.rgba,
              Rgba(219, 112, 147, 1),
            );
            expect(
              EditorColor.parse('papayawhip')!.rgba,
              Rgba(255, 239, 213, 1),
            );
            expect(
              EditorColor.parse('peachpuff')!.rgba,
              Rgba(255, 218, 185, 1),
            );
            expect(EditorColor.parse('peru')!.rgba, Rgba(205, 133, 63, 1));
            expect(EditorColor.parse('pink')!.rgba, Rgba(255, 192, 203, 1));
            expect(EditorColor.parse('plum')!.rgba, Rgba(221, 160, 221, 1));
            expect(
              EditorColor.parse('powderblue')!.rgba,
              Rgba(176, 224, 230, 1),
            );
            expect(EditorColor.parse('purple')!.rgba, Rgba(128, 0, 128, 1));
            expect(
              EditorColor.parse('rebeccapurple')!.rgba,
              Rgba(102, 51, 153, 1),
            );
            expect(EditorColor.parse('red')!.rgba, Rgba(255, 0, 0, 1));
            expect(
              EditorColor.parse('rosybrown')!.rgba,
              Rgba(188, 143, 143, 1),
            );
            expect(EditorColor.parse('royalblue')!.rgba, Rgba(65, 105, 225, 1));
            expect(
              EditorColor.parse('saddlebrown')!.rgba,
              Rgba(139, 69, 19, 1),
            );
            expect(EditorColor.parse('salmon')!.rgba, Rgba(250, 128, 114, 1));
            expect(
              EditorColor.parse('sandybrown')!.rgba,
              Rgba(244, 164, 96, 1),
            );
            expect(EditorColor.parse('seagreen')!.rgba, Rgba(46, 139, 87, 1));
            expect(EditorColor.parse('seashell')!.rgba, Rgba(255, 245, 238, 1));
            expect(EditorColor.parse('sienna')!.rgba, Rgba(160, 82, 45, 1));
            expect(EditorColor.parse('silver')!.rgba, Rgba(192, 192, 192, 1));
            expect(EditorColor.parse('skyblue')!.rgba, Rgba(135, 206, 235, 1));
            expect(EditorColor.parse('slateblue')!.rgba, Rgba(106, 90, 205, 1));
            expect(
              EditorColor.parse('slategray')!.rgba,
              Rgba(112, 128, 144, 1),
            );
            expect(
              EditorColor.parse('slategrey')!.rgba,
              Rgba(112, 128, 144, 1),
            );
            expect(EditorColor.parse('snow')!.rgba, Rgba(255, 250, 250, 1));
            expect(
              EditorColor.parse('springgreen')!.rgba,
              Rgba(0, 255, 127, 1),
            );
            expect(EditorColor.parse('steelblue')!.rgba, Rgba(70, 130, 180, 1));
            expect(EditorColor.parse('tan')!.rgba, Rgba(210, 180, 140, 1));
            expect(EditorColor.parse('teal')!.rgba, Rgba(0, 128, 128, 1));
            expect(EditorColor.parse('thistle')!.rgba, Rgba(216, 191, 216, 1));
            expect(EditorColor.parse('tomato')!.rgba, Rgba(255, 99, 71, 1));
            expect(EditorColor.parse('turquoise')!.rgba, Rgba(64, 224, 208, 1));
            expect(EditorColor.parse('violet')!.rgba, Rgba(238, 130, 238, 1));
            expect(EditorColor.parse('wheat')!.rgba, Rgba(245, 222, 179, 1));
            expect(EditorColor.parse('white')!.rgba, Rgba(255, 255, 255, 1));
            expect(
              EditorColor.parse('whitesmoke')!.rgba,
              Rgba(245, 245, 245, 1),
            );
            expect(EditorColor.parse('yellow')!.rgba, Rgba(255, 255, 0, 1));
            expect(
              EditorColor.parse('yellowgreen')!.rgba,
              Rgba(154, 205, 50, 1),
            );
          });

          test('hex-color', () {
            // somewhat valid
            expect(EditorColor.parse('#FFFFG0')!.rgba, Rgba(255, 255, 0, 1));
            expect(EditorColor.parse('#FFFFg0')!.rgba, Rgba(255, 255, 0, 1));
            expect(EditorColor.parse('#-FFF00')!.rgba, Rgba(15, 255, 0, 1));

            // valid
            expect(EditorColor.parse('#000000')!.rgba, Rgba(0, 0, 0, 1));
            expect(EditorColor.parse('#FFFFFF')!.rgba, Rgba(255, 255, 255, 1));

            expect(EditorColor.parse('#FF0000')!.rgba, Rgba(255, 0, 0, 1));
            expect(EditorColor.parse('#00FF00')!.rgba, Rgba(0, 255, 0, 1));
            expect(EditorColor.parse('#0000FF')!.rgba, Rgba(0, 0, 255, 1));

            expect(EditorColor.parse('#FFFF00')!.rgba, Rgba(255, 255, 0, 1));
            expect(EditorColor.parse('#00FFFF')!.rgba, Rgba(0, 255, 255, 1));
            expect(EditorColor.parse('#FF00FF')!.rgba, Rgba(255, 0, 255, 1));

            expect(EditorColor.parse('#C0C0C0')!.rgba, Rgba(192, 192, 192, 1));

            expect(EditorColor.parse('#808080')!.rgba, Rgba(128, 128, 128, 1));
            expect(EditorColor.parse('#800000')!.rgba, Rgba(128, 0, 0, 1));
            expect(EditorColor.parse('#808000')!.rgba, Rgba(128, 128, 0, 1));
            expect(EditorColor.parse('#008000')!.rgba, Rgba(0, 128, 0, 1));
            expect(EditorColor.parse('#800080')!.rgba, Rgba(128, 0, 128, 1));
            expect(EditorColor.parse('#008080')!.rgba, Rgba(0, 128, 128, 1));
            expect(EditorColor.parse('#000080')!.rgba, Rgba(0, 0, 128, 1));

            expect(EditorColor.parse('#010203')!.rgba, Rgba(1, 2, 3, 1));
            expect(EditorColor.parse('#040506')!.rgba, Rgba(4, 5, 6, 1));
            expect(EditorColor.parse('#070809')!.rgba, Rgba(7, 8, 9, 1));
            expect(EditorColor.parse('#0a0A0a')!.rgba, Rgba(10, 10, 10, 1));
            expect(EditorColor.parse('#0b0B0b')!.rgba, Rgba(11, 11, 11, 1));
            expect(EditorColor.parse('#0c0C0c')!.rgba, Rgba(12, 12, 12, 1));
            expect(EditorColor.parse('#0d0D0d')!.rgba, Rgba(13, 13, 13, 1));
            expect(EditorColor.parse('#0e0E0e')!.rgba, Rgba(14, 14, 14, 1));
            expect(EditorColor.parse('#0f0F0f')!.rgba, Rgba(15, 15, 15, 1));
            expect(EditorColor.parse('#a0A0a0')!.rgba, Rgba(160, 160, 160, 1));
            expect(EditorColor.parse('#CFA')!.rgba, Rgba(204, 255, 170, 1));
            expect(
              EditorColor.parse('#CFA8')!.rgba,
              Rgba(204, 255, 170, 0.533),
            );
          });

          test('rgb()', () {
            // somewhat valid / unusual
            expect(EditorColor.parse('rgb(-255, 0, 0)')!.rgba, Rgba(0, 0, 0));
            expect(EditorColor.parse('rgb(+255, 0, 0)')!.rgba, Rgba(255, 0, 0));
            expect(EditorColor.parse('rgb(800, 0, 0)')!.rgba, Rgba(255, 0, 0));

            // valid
            expect(EditorColor.parse('rgb(0, 0, 0)')!.rgba, Rgba(0, 0, 0, 1));
            expect(
              EditorColor.parse('rgb(255, 255, 255)')!.rgba,
              Rgba(255, 255, 255, 1),
            );

            expect(
              EditorColor.parse('rgb(255, 0, 0)')!.rgba,
              Rgba(255, 0, 0, 1),
            );
            expect(
              EditorColor.parse('rgb(0, 255, 0)')!.rgba,
              Rgba(0, 255, 0, 1),
            );
            expect(
              EditorColor.parse('rgb(0, 0, 255)')!.rgba,
              Rgba(0, 0, 255, 1),
            );

            expect(
              EditorColor.parse('rgb(255, 255, 0)')!.rgba,
              Rgba(255, 255, 0, 1),
            );
            expect(
              EditorColor.parse('rgb(0, 255, 255)')!.rgba,
              Rgba(0, 255, 255, 1),
            );
            expect(
              EditorColor.parse('rgb(255, 0, 255)')!.rgba,
              Rgba(255, 0, 255, 1),
            );

            expect(
              EditorColor.parse('rgb(192, 192, 192)')!.rgba,
              Rgba(192, 192, 192, 1),
            );

            expect(
              EditorColor.parse('rgb(128, 128, 128)')!.rgba,
              Rgba(128, 128, 128, 1),
            );
            expect(
              EditorColor.parse('rgb(128, 0, 0)')!.rgba,
              Rgba(128, 0, 0, 1),
            );
            expect(
              EditorColor.parse('rgb(128, 128, 0)')!.rgba,
              Rgba(128, 128, 0, 1),
            );
            expect(
              EditorColor.parse('rgb(0, 128, 0)')!.rgba,
              Rgba(0, 128, 0, 1),
            );
            expect(
              EditorColor.parse('rgb(128, 0, 128)')!.rgba,
              Rgba(128, 0, 128, 1),
            );
            expect(
              EditorColor.parse('rgb(0, 128, 128)')!.rgba,
              Rgba(0, 128, 128, 1),
            );
            expect(
              EditorColor.parse('rgb(0, 0, 128)')!.rgba,
              Rgba(0, 0, 128, 1),
            );

            expect(EditorColor.parse('rgb(1, 2, 3)')!.rgba, Rgba(1, 2, 3, 1));
            expect(EditorColor.parse('rgb(4, 5, 6)')!.rgba, Rgba(4, 5, 6, 1));
            expect(EditorColor.parse('rgb(7, 8, 9)')!.rgba, Rgba(7, 8, 9, 1));
            expect(
              EditorColor.parse('rgb(10, 10, 10)')!.rgba,
              Rgba(10, 10, 10, 1),
            );
            expect(
              EditorColor.parse('rgb(11, 11, 11)')!.rgba,
              Rgba(11, 11, 11, 1),
            );
            expect(
              EditorColor.parse('rgb(12, 12, 12)')!.rgba,
              Rgba(12, 12, 12, 1),
            );
            expect(
              EditorColor.parse('rgb(13, 13, 13)')!.rgba,
              Rgba(13, 13, 13, 1),
            );
            expect(
              EditorColor.parse('rgb(14, 14, 14)')!.rgba,
              Rgba(14, 14, 14, 1),
            );
            expect(
              EditorColor.parse('rgb(15, 15, 15)')!.rgba,
              Rgba(15, 15, 15, 1),
            );
          });

          test('rgba()', () {
            // somewhat valid / unusual
            expect(
              EditorColor.parse('rgba(0, 0, 0, 255)')!.rgba,
              Rgba(0, 0, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(-255, 0, 0, 1)')!.rgba,
              Rgba(0, 0, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(+255, 0, 0, 1)')!.rgba,
              Rgba(255, 0, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(800, 0, 0, 1)')!.rgba,
              Rgba(255, 0, 0, 1),
            );

            // alpha values
            expect(
              EditorColor.parse('rgba(255, 0, 0, 0.2)')!.rgba,
              Rgba(255, 0, 0, 0.2),
            );
            expect(
              EditorColor.parse('rgba(255, 0, 0, 0.5)')!.rgba,
              Rgba(255, 0, 0, 0.5),
            );
            expect(
              EditorColor.parse('rgba(255, 0, 0, 0.75)')!.rgba,
              Rgba(255, 0, 0, 0.75),
            );

            // valid
            expect(
              EditorColor.parse('rgba(0, 0, 0, 1)')!.rgba,
              Rgba(0, 0, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(255, 255, 255, 1)')!.rgba,
              Rgba(255, 255, 255, 1),
            );

            expect(
              EditorColor.parse('rgba(255, 0, 0, 1)')!.rgba,
              Rgba(255, 0, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(0, 255, 0, 1)')!.rgba,
              Rgba(0, 255, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(0, 0, 255, 1)')!.rgba,
              Rgba(0, 0, 255, 1),
            );

            expect(
              EditorColor.parse('rgba(255, 255, 0, 1)')!.rgba,
              Rgba(255, 255, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(0, 255, 255, 1)')!.rgba,
              Rgba(0, 255, 255, 1),
            );
            expect(
              EditorColor.parse('rgba(255, 0, 255, 1)')!.rgba,
              Rgba(255, 0, 255, 1),
            );

            expect(
              EditorColor.parse('rgba(192, 192, 192, 1)')!.rgba,
              Rgba(192, 192, 192, 1),
            );

            expect(
              EditorColor.parse('rgba(128, 128, 128, 1)')!.rgba,
              Rgba(128, 128, 128, 1),
            );
            expect(
              EditorColor.parse('rgba(128, 0, 0, 1)')!.rgba,
              Rgba(128, 0, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(128, 128, 0, 1)')!.rgba,
              Rgba(128, 128, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(0, 128, 0, 1)')!.rgba,
              Rgba(0, 128, 0, 1),
            );
            expect(
              EditorColor.parse('rgba(128, 0, 128, 1)')!.rgba,
              Rgba(128, 0, 128, 1),
            );
            expect(
              EditorColor.parse('rgba(0, 128, 128, 1)')!.rgba,
              Rgba(0, 128, 128, 1),
            );
            expect(
              EditorColor.parse('rgba(0, 0, 128, 1)')!.rgba,
              Rgba(0, 0, 128, 1),
            );

            expect(
              EditorColor.parse('rgba(1, 2, 3, 1)')!.rgba,
              Rgba(1, 2, 3, 1),
            );
            expect(
              EditorColor.parse('rgba(4, 5, 6, 1)')!.rgba,
              Rgba(4, 5, 6, 1),
            );
            expect(
              EditorColor.parse('rgba(7, 8, 9, 1)')!.rgba,
              Rgba(7, 8, 9, 1),
            );
            expect(
              EditorColor.parse('rgba(10, 10, 10, 1)')!.rgba,
              Rgba(10, 10, 10, 1),
            );
            expect(
              EditorColor.parse('rgba(11, 11, 11, 1)')!.rgba,
              Rgba(11, 11, 11, 1),
            );
            expect(
              EditorColor.parse('rgba(12, 12, 12, 1)')!.rgba,
              Rgba(12, 12, 12, 1),
            );
            expect(
              EditorColor.parse('rgba(13, 13, 13, 1)')!.rgba,
              Rgba(13, 13, 13, 1),
            );
            expect(
              EditorColor.parse('rgba(14, 14, 14, 1)')!.rgba,
              Rgba(14, 14, 14, 1),
            );
            expect(
              EditorColor.parse('rgba(15, 15, 15, 1)')!.rgba,
              Rgba(15, 15, 15, 1),
            );
          });
        });

        test('parseHex', () {
          // invalid
          expect(EditorColor.parseHex(''), isNull);
          expect(EditorColor.parseHex('#'), isNull);
          expect(EditorColor.parseHex('#0102030'), isNull);

          // somewhat valid
          expect(EditorColor.parseHex('#FFFFG0')!.rgba, Rgba(255, 255, 0, 1));
          expect(EditorColor.parseHex('#FFFFg0')!.rgba, Rgba(255, 255, 0, 1));
          expect(EditorColor.parseHex('#-FFF00')!.rgba, Rgba(15, 255, 0, 1));

          // valid
          expect(EditorColor.parseHex('#000000')!.rgba, Rgba(0, 0, 0, 1));
          expect(EditorColor.parseHex('#FFFFFF')!.rgba, Rgba(255, 255, 255, 1));

          expect(EditorColor.parseHex('#FF0000')!.rgba, Rgba(255, 0, 0, 1));
          expect(EditorColor.parseHex('#00FF00')!.rgba, Rgba(0, 255, 0, 1));
          expect(EditorColor.parseHex('#0000FF')!.rgba, Rgba(0, 0, 255, 1));

          expect(EditorColor.parseHex('#FFFF00')!.rgba, Rgba(255, 255, 0, 1));
          expect(EditorColor.parseHex('#00FFFF')!.rgba, Rgba(0, 255, 255, 1));
          expect(EditorColor.parseHex('#FF00FF')!.rgba, Rgba(255, 0, 255, 1));

          expect(EditorColor.parseHex('#C0C0C0')!.rgba, Rgba(192, 192, 192, 1));

          expect(EditorColor.parseHex('#808080')!.rgba, Rgba(128, 128, 128, 1));
          expect(EditorColor.parseHex('#800000')!.rgba, Rgba(128, 0, 0, 1));
          expect(EditorColor.parseHex('#808000')!.rgba, Rgba(128, 128, 0, 1));
          expect(EditorColor.parseHex('#008000')!.rgba, Rgba(0, 128, 0, 1));
          expect(EditorColor.parseHex('#800080')!.rgba, Rgba(128, 0, 128, 1));
          expect(EditorColor.parseHex('#008080')!.rgba, Rgba(0, 128, 128, 1));
          expect(EditorColor.parseHex('#000080')!.rgba, Rgba(0, 0, 128, 1));

          expect(EditorColor.parseHex('#010203')!.rgba, Rgba(1, 2, 3, 1));
          expect(EditorColor.parseHex('#040506')!.rgba, Rgba(4, 5, 6, 1));
          expect(EditorColor.parseHex('#070809')!.rgba, Rgba(7, 8, 9, 1));
          expect(EditorColor.parseHex('#0a0A0a')!.rgba, Rgba(10, 10, 10, 1));
          expect(EditorColor.parseHex('#0b0B0b')!.rgba, Rgba(11, 11, 11, 1));
          expect(EditorColor.parseHex('#0c0C0c')!.rgba, Rgba(12, 12, 12, 1));
          expect(EditorColor.parseHex('#0d0D0d')!.rgba, Rgba(13, 13, 13, 1));
          expect(EditorColor.parseHex('#0e0E0e')!.rgba, Rgba(14, 14, 14, 1));
          expect(EditorColor.parseHex('#0f0F0f')!.rgba, Rgba(15, 15, 15, 1));
          expect(EditorColor.parseHex('#a0A0a0')!.rgba, Rgba(160, 160, 160, 1));
          expect(EditorColor.parseHex('#CFA')!.rgba, Rgba(204, 255, 170, 1));
          expect(
            EditorColor.parseHex('#CFA8')!.rgba,
            Rgba(204, 255, 170, 0.533),
          );
        });

        group('format', () {
          test('formatHSL should use whole numbers for percentages', () {
            // Test case matching the issue: color with fractional percentages that should be rounded
            final color1 = EditorColor.hsla(
              Hsla(0, 0.857, 0.437, 1),
            ); // Should format as hsl(0, 86%, 44%)
            expect(color1.formatHsl(), 'hsl(0, 86%, 44%)');

            // Test edge cases
            final color2 = EditorColor.hsla(
              Hsla(120, 0.5, 0.75, 1),
            ); // Should format as hsl(120, 50%, 75%)
            expect(color2.formatHsl(), 'hsl(120, 50%, 75%)');

            // Test case with values that would round differently
            final color3 = EditorColor.hsla(
              Hsla(240, 0.334, 0.666, 1),
            ); // Should format as hsl(240, 33%, 67%)
            expect(color3.formatHsl(), 'hsl(240, 33%, 67%)');
          });

          test('formatHSLA should use whole numbers for percentages', () {
            // Test case with alpha
            final color1 = EditorColor.hsla(
              Hsla(0, 0.857, 0.437, 0.85),
            ); // Should format as hsla(0, 86%, 44%, 0.85)
            expect(color1.formatHsla(), 'hsla(0, 86%, 44%, 0.85)');

            // Test edge cases
            final color2 = EditorColor.hsla(
              Hsla(180, 0.25, 0.5, 0.5),
            ); // Should format as hsla(180, 25%, 50%, 0.50)
            expect(color2.formatHsla(), 'hsla(180, 25%, 50%, 0.50)');
          });
        });
      });
    });
  });

  // The tests below are our own.

  group('EditorColor, more', () {
    final color = EditorColor(Rgba(100, 150, 200, 0.5));

    test('isLighter', () {
      expect(EditorColor(Rgba(128, 128, 128)).isLighter, isTrue);
      expect(EditorColor(Rgba(127, 128, 128)).isLighter, isFalse);
    });

    test('changes', () {
      expect(color.lighten(0.5).hsla, Hsla(210, 0.476, 0.882, 0.5));
      expect(color.darken(0.5).hsla, Hsla(210, 0.476, 0.294, 0.5));
      expect(color.fade(0.5).rgba, Rgba(100, 150, 200, 0.25));
      expect(color.opposite().rgba, Rgba(155, 105, 55, 0.5));
      expect(color.mix(EditorColor.black).rgba, Rgba(50, 75, 100, 0.75));
      expect(color.mix(EditorColor.black, 0.1).rgba, Rgba(90, 135, 180, 0.55));
      expect(color.mix(EditorColor.black, 2).rgba, Rgba(0, 0, 0));
      expect(color.mix(EditorColor.black, -1).rgba, color.rgba);
      expect(color.blend(EditorColor.transparent).rgba, color.rgba);
      expect(
        EditorColor.transparent.blend(EditorColor(Rgba(1, 2, 3, 0))),
        same(EditorColor.transparent),
      );
    });

    test('makeOpaque', () {
      expect(color.makeOpaque(EditorColor.white).rgba, Rgba(177, 202, 227));
      expect(color.makeOpaque(color), same(color));
      expect(
        EditorColor.red.makeOpaque(EditorColor.white),
        same(EditorColor.red),
      );
    });

    test('flatten', () {
      expect(color.flatten([EditorColor.white]).rgba, Rgba(177, 202, 227));
      expect(
        color.flatten([color, EditorColor.black]).rgba,
        Rgba(75, 112, 150),
      );
      expect(() => color.flatten([]), throwsStateError);
    });

    test('formats', () {
      expect(color.formatRgb(), 'rgba(100, 150, 200, 0.5)');
      expect(EditorColor.red.formatRgb(), 'rgb(255, 0, 0)');
      expect(EditorColor.red.formatRgba(), 'rgba(255, 0, 0, 1)');
      expect(color.formatHsl(), 'hsla(210, 48%, 59%, 0.50)');
      expect(color.formatHex(), '#6496c8');
      expect(color.formatHexA(), '#6496c880');
      expect(color.formatHexA(compact: true), '#6496c880');
      expect(EditorColor.red.formatHexA(), '#ff0000ff');
      expect(EditorColor.red.formatHexA(compact: true), '#ff0000');
    });

    test('parses only what is right', () {
      expect(EditorColor.parse('Red'), isNull);
      expect(EditorColor.parse('toString'), isNull);
      for (final css in ['rgb(1, 2)', 'rgba(1, 2, 3)', 'rgba(1, 2, 3, .5)']) {
        expect(() => EditorColor.parse(css), throwsFormatException);
      }
      expect(
        EditorColor.parse('rgb(${'9' * 400}, 1, 1)')!.rgba,
        Rgba(255, 1, 1),
      );
      expect(EditorColor.parseHex('123456'), isNull);
      expect(EditorColor.fromHex('123456'), same(EditorColor.red));
      expect(EditorColor.fromHex('#@G`g/:').rgba, Rgba(0, 0, 0));
    });

    test('equal are those with equal values', () {
      expect(color, EditorColor(Rgba(100, 150, 200, 0.5)));
      expect(color.hashCode, EditorColor(Rgba(100, 150, 200, 0.5)).hashCode);
      // The same in red, green and blue.
      expect(
        EditorColor.hsla(Hsla(10, 0, 0, 1)),
        isNot(EditorColor.hsla(Hsla(20, 0, 0, 1))),
      );
      expect(
        EditorColor.hsva(Hsva(10, 0, 0, 1)),
        isNot(EditorColor.hsva(Hsva(20, 0, 0, 1))),
      );
    });

    test('equality looks at every value', () {
      final values = [
        [Rgba(1, 2, 3, 1), Rgba(1, 2, 3, 1)],
        [Hsla(1, 0.2, 0.3, 1), Hsla(1, 0.2, 0.3, 1)],
        [Hsva(1, 0.2, 0.3, 1), Hsva(1, 0.2, 0.3, 1)],
      ];
      for (final [a, b] in values) {
        expect(a, b);
        expect(a.hashCode, b.hashCode);
      }
      for (final (a, b) in [
        (Rgba(1, 2, 3, 1), Rgba(0, 2, 3, 1)),
        (Rgba(1, 2, 3, 1), Rgba(1, 0, 3, 1)),
        (Rgba(1, 2, 3, 1), Rgba(1, 2, 0, 1)),
        (Rgba(1, 2, 3, 1), Rgba(1, 2, 3, 0)),
        (Hsla(1, 0.2, 0.3, 1), Hsla(0, 0.2, 0.3, 1)),
        (Hsla(1, 0.2, 0.3, 1), Hsla(1, 0, 0.3, 1)),
        (Hsla(1, 0.2, 0.3, 1), Hsla(1, 0.2, 0, 1)),
        (Hsla(1, 0.2, 0.3, 1), Hsla(1, 0.2, 0.3, 0)),
        (Hsva(1, 0.2, 0.3, 1), Hsva(0, 0.2, 0.3, 1)),
        (Hsva(1, 0.2, 0.3, 1), Hsva(1, 0, 0.3, 1)),
        (Hsva(1, 0.2, 0.3, 1), Hsva(1, 0.2, 0, 1)),
        (Hsva(1, 0.2, 0.3, 1), Hsva(1, 0.2, 0.3, 0)),
      ]) {
        expect(a, isNot(b));
      }
      // So close that they have the same hue, saturation and so on.
      final a = EditorColor(Rgba(255, 0, 0));
      final b = EditorColor(Rgba(255, 1, 0));
      expect((a.hsla, a.hsva), (b.hsla, b.hsva));
      expect(a, isNot(b));
    });

    test('what is not a number', () {
      final mixed = EditorColor.red.mix(EditorColor.blue, double.nan).rgba;
      expect([mixed.r, mixed.g, mixed.b, mixed.a], [0, 0, 0, isNaN]);
      expect(
        EditorColor.red.toDarkerThan(EditorColor.blue, double.nan).rgba,
        Rgba(171, 0, 0),
      );
      final black = EditorColor.black.toLighterThan(EditorColor.black);
      expect(black.formatHsl(), 'hsl(0, 0%, NaN%)');
      final color = EditorColor(Rgba(1, 2, 3, double.nan));
      expect(color.formatHexA(), '#0102030NaN');
      expect(color.toNumber32Bit(), 0x01020300);
      expect('$color', 'rgba(1, 2, 3, NaN)');
    });

    test('parses as loosely as upstream', () {
      expect(EditorColor.parse('rgb(1,  2,3)')!.rgba, Rgba(1, 2, 3));
      expect(EditorColor.parse('rgb(1,2,3)x')!.rgba, Rgba(1, 2, 3));
      expect(EditorColor.parse('rgb(x) rgb(4,5,6)')!.rgba, Rgba(4, 5, 6));
      expect(
        EditorColor.parse('rgba(1,2,3,  0.25)x')!.rgba,
        Rgba(1, 2, 3, 0.25),
      );
      expect(() => EditorColor.parse('rgb(1,\t2,3)'), throwsFormatException);
      expect(() => EditorColor.parse('rgba(1,2,3,\t1)'), throwsFormatException);
      expect(EditorColor.parse(' red'), isNull);
    });

    test('a color that cannot be made lighter stays black', () {
      // 0 / 0, which is not a number.
      expect(
        EditorColor.black.toLighterThan(EditorColor.black).rgba,
        Rgba(0, 0, 0),
      );
    });

    test('a luminosity of one half belongs to the upper half', () {
      // The formula for the lower half would give 111 for green.
      expect(Hsla(5, 0.16, 0.5, 1).toRgba(), Rgba(148, 110, 107));
    });

    test('the constants', () {
      expect(
        [
          EditorColor.white,
          EditorColor.black,
          EditorColor.red,
          EditorColor.blue,
          EditorColor.green,
          EditorColor.cyan,
          EditorColor.lightgrey,
          EditorColor.transparent,
        ].map((color) => color.formatHexA()),
        [
          '#ffffffff',
          '#000000ff',
          '#ff0000ff',
          '#0000ffff',
          '#00ff00ff',
          '#00ffffff',
          '#d3d3d3ff',
          '#00000000',
        ],
      );
    });
  });
}
