import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'char_code.dart';
import 'js_number.dart';

/// Limits [value] to 0-1 and rounds it to three decimal points. Not a number
/// stays so, although [num.clamp] would make it 1.
double _fraction(num value) =>
    value.isNaN ? .nan : _roundFloat(value.clamp(0, 1).toDouble(), 1000);

/// Rounds [number] to a multiple of 1 / [decimal].
double _roundFloat(double number, int decimal) =>
    (number * decimal).roundToDouble() / decimal;

/// Limits [value] to 0-[max] and cuts off what is after the point. Not a number
/// becomes 0.
int _integer(num value, int max) =>
    value.isNaN ? 0 : value.clamp(0, max).toInt();

/// A color in red, green and blue.
///
/// Unlike in `Rgba8`, alpha is a fraction.
@immutable
class Rgba(num r, num g, num b, [num a = 1]) {
  /// Red: integer in [0-255]
  final int r = _integer(r, 255);

  /// Green: integer in [0-255]
  final int g = _integer(g, 255);

  /// Blue: integer in [0-255]
  final int b = _integer(b, 255);

  /// Alpha: float in [0-1]
  final double a = _fraction(a);

  @override
  bool operator ==(Object other) =>
      other is Rgba &&
      r == other.r &&
      g == other.g &&
      b == other.b &&
      a == other.a;

  @override
  int get hashCode => Object.hash(r, g, b, a);

  @override
  String toString() => 'Rgba($r, $g, $b, $a)';
}

/// A color in hue, saturation and luminosity.
@immutable
class Hsla(num h, num s, num l, num a) {
  /// Hue: integer in [0, 360]
  final int h = _integer(h, 360);

  /// Saturation: float in [0, 1]
  final double s = _fraction(s);

  /// Luminosity: float in [0, 1]
  final double l = _fraction(l);

  /// Alpha: float in [0, 1]
  final double a = _fraction(a);

  /// Converts an RGB color value to HSL. Conversion formula
  /// adapted from http://en.wikipedia.org/wiki/HSL_color_space.
  factory fromRgba(Rgba rgba) {
    final r = rgba.r / 255;
    final g = rgba.g / 255;
    final b = rgba.b / 255;

    final max = math.max(r, math.max(g, b));
    final min = math.min(r, math.min(g, b));
    var h = 0.0;
    var s = 0.0;
    final l = (min + max) / 2;
    final chroma = max - min;

    if (chroma > 0) {
      s = math.min(l <= 0.5 ? chroma / (2 * l) : chroma / (2 - (2 * l)), 1);

      if (max == r) {
        h = (g - b) / chroma + (g < b ? 6 : 0);
      } else if (max == g) {
        h = (b - r) / chroma + 2;
      } else {
        h = (r - g) / chroma + 4;
      }

      h *= 60;
      h = h.roundToDouble();
    }
    return Hsla(h, s, l, rgba.a);
  }

  static double _hueToRgb(double p, double q, double t) {
    if (t < 0) {
      t += 1;
    }
    if (t > 1) {
      t -= 1;
    }
    if (t < 1 / 6) {
      return p + (q - p) * 6 * t;
    }
    if (t < 1 / 2) {
      return q;
    }
    if (t < 2 / 3) {
      return p + (q - p) * (2 / 3 - t) * 6;
    }
    return p;
  }

  /// Converts an HSL color value to RGB. Conversion formula
  /// adapted from http://en.wikipedia.org/wiki/HSL_color_space.
  Rgba toRgba() {
    final h = this.h / 360;
    double r, g, b;

    if (s == 0) {
      r = g = b = l; // achromatic
    } else {
      final q = l < 0.5 ? l * (1 + s) : l + s - l * s;
      final p = 2 * l - q;
      r = _hueToRgb(p, q, h + 1 / 3);
      g = _hueToRgb(p, q, h);
      b = _hueToRgb(p, q, h - 1 / 3);
    }

    return Rgba(
      (r * 255).roundToDouble(),
      (g * 255).roundToDouble(),
      (b * 255).roundToDouble(),
      a,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Hsla &&
      h == other.h &&
      s == other.s &&
      l == other.l &&
      a == other.a;

  @override
  int get hashCode => Object.hash(h, s, l, a);

  @override
  String toString() => 'Hsla($h, $s, $l, $a)';
}

/// A color in hue, saturation and value.
@immutable
class Hsva(num h, num s, num v, num a) {
  /// Hue: integer in [0, 360]
  final int h = _integer(h, 360);

  /// Saturation: float in [0, 1]
  final double s = _fraction(s);

  /// Value: float in [0, 1]
  final double v = _fraction(v);

  /// Alpha: float in [0, 1]
  final double a = _fraction(a);

  // from http://www.rapidtables.com/convert/color/rgb-to-hsv.htm
  factory fromRgba(Rgba rgba) {
    final r = rgba.r / 255;
    final g = rgba.g / 255;
    final b = rgba.b / 255;
    final cmax = math.max(r, math.max(g, b));
    final cmin = math.min(r, math.min(g, b));
    final delta = cmax - cmin;
    final s = cmax == 0 ? 0 : delta / cmax;
    final double m;

    if (delta == 0) {
      m = 0;
    } else if (cmax == r) {
      m = (((g - b) / delta).remainder(6) + 6).remainder(6);
    } else if (cmax == g) {
      m = ((b - r) / delta) + 2;
    } else {
      m = ((r - g) / delta) + 4;
    }

    return Hsva((m * 60).roundToDouble(), s, cmax, rgba.a);
  }

  // from http://www.rapidtables.com/convert/color/hsv-to-rgb.htm
  Rgba toRgba() {
    final c = v * s;
    final x = c * (1 - ((h / 60) % 2 - 1).abs());
    final m = v - c;
    final (r, g, b) = switch (h) {
      < 60 => (c, x, 0.0),
      < 120 => (x, c, 0.0),
      < 180 => (0.0, c, x),
      < 240 => (0.0, x, c),
      < 300 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };

    return Rgba(
      ((r + m) * 255).roundToDouble(),
      ((g + m) * 255).roundToDouble(),
      ((b + m) * 255).roundToDouble(),
      a,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Hsva &&
      h == other.h &&
      s == other.s &&
      v == other.v &&
      a == other.a;

  @override
  int get hashCode => Object.hash(h, s, v, a);

  @override
  String toString() => 'Hsva($h, $s, $v, $a)';
}

/// A color of the editor and its themes.
///
/// It is not the `Color` of Flutter, which knows no [hsla] and no CSS.
@immutable
class EditorColor._(final Rgba rgba, final Hsla? _hsla, final Hsva? _hsva) {
  new(Rgba rgba) : this._(rgba, null, null);

  /// Keeps [hsla] as it is, because [rgba] is less exact.
  new hsla(Hsla hsla) : this._(hsla.toRgba(), hsla, null);

  /// Keeps [hsva] as it is, because [rgba] is less exact.
  new hsva(Hsva hsva) : this._(hsva.toRgba(), null, hsva);

  /// Like [parseHex], but red if [hex] is not a color.
  factory fromHex(String hex) => parseHex(hex) ?? red;

  Hsla get hsla => _hsla ?? .fromRgba(rgba);

  Hsva get hsva => _hsva ?? .fromRgba(rgba);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EditorColor &&
          rgba == other.rgba &&
          // Those that were not kept follow from [rgba].
          (_hsla == null && other._hsla == null || hsla == other.hsla) &&
          (_hsva == null && other._hsva == null || hsva == other.hsva);

  @override
  int get hashCode => rgba.hashCode;

  /// http://www.w3.org/TR/WCAG20/#relativeluminancedef
  /// Returns the number in the set [0, 1]. O => Darkest Black. 1 => Lightest
  /// white.
  double get relativeLuminance {
    final r = _relativeLuminanceForComponent(rgba.r);
    final g = _relativeLuminanceForComponent(rgba.g);
    final b = _relativeLuminanceForComponent(rgba.b);
    final luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;

    return _roundFloat(luminance, 10000);
  }

  static double _relativeLuminanceForComponent(int color) {
    final c = color / 255;
    return c <= 0.03928
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  /// http://24ways.org/2010/calculating-color-contrast
  /// Return 'true' if lighter color otherwise 'false'
  bool get isLighter {
    final yiq = (rgba.r * 299 + rgba.g * 587 + rgba.b * 114) / 1000;
    return yiq >= 128;
  }

  bool isLighterThan(EditorColor another) =>
      relativeLuminance > another.relativeLuminance;

  bool isDarkerThan(EditorColor another) =>
      relativeLuminance < another.relativeLuminance;

  EditorColor lighten(double factor) {
    final Hsla(:h, :s, :l, :a) = hsla;
    return .hsla(Hsla(h, s, l + l * factor, a));
  }

  EditorColor darken(double factor) {
    final Hsla(:h, :s, :l, :a) = hsla;
    return .hsla(Hsla(h, s, l - l * factor, a));
  }

  /// Returns this color with its alpha multiplied by [factor].
  EditorColor fade(double factor) {
    final Rgba(:r, :g, :b, :a) = rgba;
    return EditorColor(Rgba(r, g, b, a * factor));
  }

  bool get isTransparent => rgba.a == 0;

  bool get isOpaque => rgba.a == 1;

  EditorColor opposite() =>
      EditorColor(Rgba(255 - rgba.r, 255 - rgba.g, 255 - rgba.b, rgba.a));

  /// Puts this color over [c].
  EditorColor blend(EditorColor c) {
    final other = c.rgba;

    // Convert to 0..1 opacity
    final thisA = rgba.a;
    final colorA = other.a;

    final a = thisA + colorA * (1 - thisA);
    if (a < 1e-6) {
      return transparent;
    }

    final r = rgba.r * thisA / a + other.r * colorA * (1 - thisA) / a;
    final g = rgba.g * thisA / a + other.g * colorA * (1 - thisA) / a;
    final b = rgba.b * thisA / a + other.b * colorA * (1 - thisA) / a;

    return EditorColor(Rgba(r, g, b, a));
  }

  /// Mixes the current color with the provided [color] based on the given
  /// [factor]: 0 means this color, 1 means the input color, 0.5 means equal
  /// mix.
  EditorColor mix(EditorColor color, [double factor = 0.5]) {
    final normalize = factor.isNaN ? factor : factor.clamp(0, 1);
    final other = color.rgba;

    final r = rgba.r + (other.r - rgba.r) * normalize;
    final g = rgba.g + (other.g - rgba.g) * normalize;
    final b = rgba.b + (other.b - rgba.b) * normalize;
    final a = rgba.a + (other.a - rgba.a) * normalize;

    return EditorColor(Rgba(r, g, b, a));
  }

  EditorColor makeOpaque(EditorColor opaqueBackground) {
    if (isOpaque || !opaqueBackground.isOpaque) {
      // only allow to blend onto a non-opaque color onto a opaque color
      return this;
    }

    final Rgba(:r, :g, :b, :a) = rgba;
    final background = opaqueBackground.rgba;

    // https://stackoverflow.com/questions/12228548/finding-equivalent-color-with-opacity
    return EditorColor(
      Rgba(
        background.r - a * (background.r - r),
        background.g - a * (background.g - g),
        background.b - a * (background.b - b),
      ),
    );
  }

  /// Returns the opaque color that this one gives over [backgrounds], of which
  /// the last is the lowest. There must be at least one.
  EditorColor flatten(List<EditorColor> backgrounds) => ._over(
    this,
    backgrounds.reversed.reduce(
      (accumulator, color) => ._over(color, accumulator),
    ),
  );

  factory _over(EditorColor foreground, EditorColor background) {
    final Rgba(:r, :g, :b, :a) = foreground.rgba;
    final other = background.rgba;
    final backgroundAlpha = 1 - a;
    return EditorColor(
      Rgba(
        backgroundAlpha * other.r + a * r,
        backgroundAlpha * other.g + a * g,
        backgroundAlpha * other.b + a * b,
      ),
    );
  }

  /// The color as 0xRRGGBBAA.
  int toNumber32Bit() => _number32Bit;

  late final int _number32Bit =
      // Not with shifts, whose result has a sign on the web.
      ((rgba.r * 0x100 + rgba.g) * 0x100 + rgba.b) * 0x100 +
      (rgba.a.isNaN ? 0 : (rgba.a * 0xFF).toInt());

  /// Returns this color, made lighter if it is not lighter than [relative].
  ///
  /// A [factor] that is 0 or not a number counts as 0.5.
  EditorColor toLighterThan(EditorColor relative, [double factor = 0.5]) {
    if (isLighterThan(relative)) {
      return this;
    }
    final lum1 = relativeLuminance;
    final lum2 = relative.relativeLuminance;
    return lighten(_factorOrHalf(factor) * (lum2 - lum1) / lum2);
  }

  /// Returns this color, made darker if it is not darker than [relative].
  ///
  /// A [factor] that is 0 or not a number counts as 0.5.
  EditorColor toDarkerThan(EditorColor relative, [double factor = 0.5]) {
    if (isDarkerThan(relative)) {
      return this;
    }
    final lum1 = relativeLuminance;
    final lum2 = relative.relativeLuminance;
    return darken(_factorOrHalf(factor) * (lum1 - lum2) / lum1);
  }

  static double _factorOrHalf(double factor) =>
      factor == 0 || factor.isNaN ? 0.5 : factor;

  static final white = EditorColor(Rgba(255, 255, 255));
  static final black = EditorColor(Rgba(0, 0, 0));
  static final red = EditorColor(Rgba(255, 0, 0));
  static final blue = EditorColor(Rgba(0, 0, 255));
  static final green = EditorColor(Rgba(0, 255, 0));
  static final cyan = EditorColor(Rgba(0, 255, 255));
  static final lightgrey = EditorColor(Rgba(211, 211, 211));
  static final transparent = EditorColor(Rgba(0, 0, 0, 0));

  // Color.Format.CSS

  String formatRgb() {
    final Rgba(:r, :g, :b) = rgba;
    return isOpaque ? 'rgb($r, $g, $b)' : formatRgba();
  }

  String formatRgba() {
    final Rgba(:r, :g, :b, :a) = rgba;
    final alpha = formatJsNumber(double.parse(a.toStringAsFixed(2)));
    return 'rgba($r, $g, $b, $alpha)';
  }

  String formatHsl() {
    final Hsla(:h, :s, :l, :a) = hsla;
    return a == 1 ? 'hsl($h, ${_percent(s)}, ${_percent(l)})' : formatHsla();
  }

  String formatHsla() {
    final Hsla(:h, :s, :l, :a) = hsla;
    return 'hsla($h, ${_percent(s)}, ${_percent(l)}, ${a.toStringAsFixed(2)})';
  }

  static String _percent(double value) =>
      value.isNaN ? 'NaN%' : '${(value * 100).round()}%';

  static String _toTwoDigitHex(int n) => n.toRadixString(16).padLeft(2, '0');

  /// Formats the color as #RRGGBB
  String formatHex() {
    final Rgba(:r, :g, :b) = rgba;
    return '#${_toTwoDigitHex(r)}${_toTwoDigitHex(g)}${_toTwoDigitHex(b)}';
  }

  /// Formats the color as #RRGGBBAA
  /// If 'compact' is set, colors without transparency will be printed as
  /// #RRGGBB
  String formatHexA({bool compact = false}) => compact && isOpaque
      ? formatHex()
      : formatHex() +
            // As upstream writes it.
            (rgba.a.isNaN ? '0NaN' : _toTwoDigitHex((rgba.a * 255).round()));

  /// The default format will use HEX if opaque and RGBA otherwise.
  @override
  String toString() => _formatted;

  late final String _formatted = isOpaque ? formatHex() : formatRgba();

  /// Parse a CSS color and return a [EditorColor], or null if it is none.
  ///
  /// Throws a [FormatException] if it starts with `rgb(` or `rgba(` and is not
  /// valid.
  ///
  /// See https://drafts.csswg.org/css-color/#typedef-color
  static EditorColor? parse(String css) {
    if (css == 'transparent') {
      return transparent;
    }
    if (css.startsWith('#')) {
      return parseHex(css);
    }
    if (css.startsWith('rgba(')) {
      return ._parseFunction(css, _rgbaFunction);
    }
    if (css.startsWith('rgb(')) {
      return ._parseFunction(css, _rgbFunction);
    }
    // TODO: Support more formats as needed
    return switch (_kNamedColors[css]) {
      final rgb? => EditorColor(Rgba(rgb >> 16, rgb >> 8 & 0xFF, rgb & 0xFF)),
      null => null,
    };
  }

  static final _rgbaFunction = RegExp(
    r'rgba\(([+-]?\d+), *([+-]?\d+), *([+-]?\d+), *([+-]?\d+(?:\.\d+)?)\)',
  );
  static final _rgbFunction = RegExp(
    r'rgb\(([+-]?\d+), *([+-]?\d+), *([+-]?\d+)\)',
  );

  factory _parseFunction(String css, RegExp pattern) {
    final match = pattern.firstMatch(css);
    if (match == null) {
      throw FormatException('Invalid color format $css');
    }
    // As double, because there may be any number of digits.
    double number(int group) => double.parse(match[group]!);
    return EditorColor(
      Rgba(
        number(1),
        number(2),
        number(3),
        match.groupCount == 4 ? number(4) : 1,
      ),
    );
  }

  /// Converts an Hex color value to a Color, or returns null if it has another
  /// form than #RGB, #RGBA, #RRGGBB or #RRGGBBAA. What is not a digit counts as
  /// 0.
  static EditorColor? parseHex(String hex) {
    if (!hex.startsWith('#')) {
      // Does not begin with a #
      return null;
    }

    int digit(int index) => _parseHexDigit(hex.codeUnitAt(index));
    int short(int index) => 17 * digit(index);
    int long(int index) => 16 * digit(index) + digit(index + 1);

    return switch (hex.length) {
      // #RRGGBB format
      7 => EditorColor(Rgba(long(1), long(3), long(5))),
      // #RRGGBBAA format
      9 => EditorColor(Rgba(long(1), long(3), long(5), long(7) / 255)),
      // #RGB format
      4 => EditorColor(Rgba(short(1), short(2), short(3))),
      // #RGBA format
      5 => EditorColor(Rgba(short(1), short(2), short(3), short(4) / 255)),
      // Invalid color
      _ => null,
    };
  }

  static int _parseHexDigit(int charCode) => switch (charCode) {
    >= CharCode.digit0 && <= CharCode.digit9 => charCode - CharCode.digit0,
    >= CharCode.lowerA && <= CharCode.lowerF => charCode - CharCode.lowerA + 10,
    >= CharCode.upperA && <= CharCode.upperF => charCode - CharCode.upperA + 10,
    _ => 0,
  };
}

/// https://drafts.csswg.org/css-color/#named-colors
const _kNamedColors = {
  'aliceblue': 0xf0f8ff,
  'antiquewhite': 0xfaebd7,
  'aqua': 0x00ffff,
  'aquamarine': 0x7fffd4,
  'azure': 0xf0ffff,
  'beige': 0xf5f5dc,
  'bisque': 0xffe4c4,
  'black': 0x000000,
  'blanchedalmond': 0xffebcd,
  'blue': 0x0000ff,
  'blueviolet': 0x8a2be2,
  'brown': 0xa52a2a,
  'burlywood': 0xdeb887,
  'cadetblue': 0x5f9ea0,
  'chartreuse': 0x7fff00,
  'chocolate': 0xd2691e,
  'coral': 0xff7f50,
  'cornflowerblue': 0x6495ed,
  'cornsilk': 0xfff8dc,
  'crimson': 0xdc143c,
  'cyan': 0x00ffff,
  'darkblue': 0x00008b,
  'darkcyan': 0x008b8b,
  'darkgoldenrod': 0xb8860b,
  'darkgray': 0xa9a9a9,
  'darkgreen': 0x006400,
  'darkgrey': 0xa9a9a9,
  'darkkhaki': 0xbdb76b,
  'darkmagenta': 0x8b008b,
  'darkolivegreen': 0x556b2f,
  'darkorange': 0xff8c00,
  'darkorchid': 0x9932cc,
  'darkred': 0x8b0000,
  'darksalmon': 0xe9967a,
  'darkseagreen': 0x8fbc8f,
  'darkslateblue': 0x483d8b,
  'darkslategray': 0x2f4f4f,
  'darkslategrey': 0x2f4f4f,
  'darkturquoise': 0x00ced1,
  'darkviolet': 0x9400d3,
  'deeppink': 0xff1493,
  'deepskyblue': 0x00bfff,
  'dimgray': 0x696969,
  'dimgrey': 0x696969,
  'dodgerblue': 0x1e90ff,
  'firebrick': 0xb22222,
  'floralwhite': 0xfffaf0,
  'forestgreen': 0x228b22,
  'fuchsia': 0xff00ff,
  'gainsboro': 0xdcdcdc,
  'ghostwhite': 0xf8f8ff,
  'gold': 0xffd700,
  'goldenrod': 0xdaa520,
  'gray': 0x808080,
  'green': 0x008000,
  'greenyellow': 0xadff2f,
  'grey': 0x808080,
  'honeydew': 0xf0fff0,
  'hotpink': 0xff69b4,
  'indianred': 0xcd5c5c,
  'indigo': 0x4b0082,
  'ivory': 0xfffff0,
  'khaki': 0xf0e68c,
  'lavender': 0xe6e6fa,
  'lavenderblush': 0xfff0f5,
  'lawngreen': 0x7cfc00,
  'lemonchiffon': 0xfffacd,
  'lightblue': 0xadd8e6,
  'lightcoral': 0xf08080,
  'lightcyan': 0xe0ffff,
  'lightgoldenrodyellow': 0xfafad2,
  'lightgray': 0xd3d3d3,
  'lightgreen': 0x90ee90,
  'lightgrey': 0xd3d3d3,
  'lightpink': 0xffb6c1,
  'lightsalmon': 0xffa07a,
  'lightseagreen': 0x20b2aa,
  'lightskyblue': 0x87cefa,
  'lightslategray': 0x778899,
  'lightslategrey': 0x778899,
  'lightsteelblue': 0xb0c4de,
  'lightyellow': 0xffffe0,
  'lime': 0x00ff00,
  'limegreen': 0x32cd32,
  'linen': 0xfaf0e6,
  'magenta': 0xff00ff,
  'maroon': 0x800000,
  'mediumaquamarine': 0x66cdaa,
  'mediumblue': 0x0000cd,
  'mediumorchid': 0xba55d3,
  'mediumpurple': 0x9370db,
  'mediumseagreen': 0x3cb371,
  'mediumslateblue': 0x7b68ee,
  'mediumspringgreen': 0x00fa9a,
  'mediumturquoise': 0x48d1cc,
  'mediumvioletred': 0xc71585,
  'midnightblue': 0x191970,
  'mintcream': 0xf5fffa,
  'mistyrose': 0xffe4e1,
  'moccasin': 0xffe4b5,
  'navajowhite': 0xffdead,
  'navy': 0x000080,
  'oldlace': 0xfdf5e6,
  'olive': 0x808000,
  'olivedrab': 0x6b8e23,
  'orange': 0xffa500,
  'orangered': 0xff4500,
  'orchid': 0xda70d6,
  'palegoldenrod': 0xeee8aa,
  'palegreen': 0x98fb98,
  'paleturquoise': 0xafeeee,
  'palevioletred': 0xdb7093,
  'papayawhip': 0xffefd5,
  'peachpuff': 0xffdab9,
  'peru': 0xcd853f,
  'pink': 0xffc0cb,
  'plum': 0xdda0dd,
  'powderblue': 0xb0e0e6,
  'purple': 0x800080,
  'rebeccapurple': 0x663399,
  'red': 0xff0000,
  'rosybrown': 0xbc8f8f,
  'royalblue': 0x4169e1,
  'saddlebrown': 0x8b4513,
  'salmon': 0xfa8072,
  'sandybrown': 0xf4a460,
  'seagreen': 0x2e8b57,
  'seashell': 0xfff5ee,
  'sienna': 0xa0522d,
  'silver': 0xc0c0c0,
  'skyblue': 0x87ceeb,
  'slateblue': 0x6a5acd,
  'slategray': 0x708090,
  'slategrey': 0x708090,
  'snow': 0xfffafa,
  'springgreen': 0x00ff7f,
  'steelblue': 0x4682b4,
  'tan': 0xd2b48c,
  'teal': 0x008080,
  'thistle': 0xd8bfd8,
  'tomato': 0xff6347,
  'turquoise': 0x40e0d0,
  'violet': 0xee82ee,
  'wheat': 0xf5deb3,
  'white': 0xffffff,
  'whitesmoke': 0xf5f5f5,
  'yellow': 0xffff00,
  'yellowgreen': 0x9acd32,
};
