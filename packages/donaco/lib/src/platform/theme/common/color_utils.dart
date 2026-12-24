import 'package:meta/meta.dart';

import '../../../base/common/color.dart';
import '../../../base/common/themables.dart';
import 'theme.dart';
import 'theme_service.dart';

/// A Color Value is either a color literal, a reference to an other color or a
/// derived color.
@immutable
sealed class const ColorValue() {
  /// A color as text, see [HexColor].
  const factory hex(String hex) = HexColor;

  /// See [DarkenedColor].
  const factory darken(ColorValue value, double factor) = DarkenedColor;

  /// See [LightenedColor].
  const factory lighten(ColorValue value, double factor) = LightenedColor;

  /// See [FadedColor].
  const factory transparent(ColorValue value, double factor) = FadedColor;

  /// See [ColorWithOpacity].
  const factory withOpacity(ColorValue value, double opacity) =
      ColorWithOpacity;

  /// See [OpaqueColor].
  const factory opaque(ColorValue value, ColorValue background) = OpaqueColor;

  /// See [FirstColorOf].
  const factory oneOf(List<ColorValue> values) = FirstColorOf;

  /// See [ConditionalColor].
  const factory ifDefinedThenElse(
    ThemeColor condition,
    ColorValue then,
    ColorValue otherwise,
  ) = ConditionalColor;

  /// See [LessProminentColor].
  const factory lessProminent(
    ColorValue value,
    ColorValue background, {
    required double factor,
    required double transparency,
  }) = LessProminentColor;

  /// Resolves this value in the context of a [theme]. Null if the theme lacks a
  /// color that it needs.
  EditorColor? resolve(IColorTheme theme);
}

/// The same color in every theme, as #RGB, #RGBA, #RRGGBB or #RRGGBBAA.
final class const HexColor(final String hex) extends ColorValue {
  @override
  EditorColor resolve(IColorTheme theme) => .fromHex(hex);
}

/// The same color in every theme, with an [alpha] from 0 to 1.
///
/// A [HexColor] knows only 256 steps of it.
final class const RgbaColor(
  final int red,
  final int green,
  final int blue,
  final double alpha,
) extends ColorValue {
  @override
  EditorColor resolve(IColorTheme theme) =>
      EditorColor(Rgba(red, green, blue, alpha));
}

/// The color that the theme has under the name [id].
///
/// Equal to every other [ThemeColor] with this name.
final class const ColorIdentifier(@override final String id)
    extends ColorValue
    implements ThemeColor {
  @override
  EditorColor? resolve(IColorTheme theme) => theme.getColor(this);

  @override
  bool operator ==(Object other) => other is ThemeColor && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'ColorIdentifier($id)';
}

/// A color that themes can set, with the value for those that do not.
///
/// Null means that there is no such color without the theme. Equal to every
/// other [ThemeColor] with this name, also when the defaults differ.
final class const ColorContribution(
  super.id, {
  required final ColorValue? dark,
  required final ColorValue? light,
  required final ColorValue? hcDark,
  required final ColorValue? hcLight,
}) extends ColorIdentifier {
  /// A color with the same default in every kind of theme.
  const new all(String id, ColorValue? value)
    : this(id, dark: value, light: value, hcDark: value, hcLight: value);

  /// The default for a theme of the given [kind].
  ColorValue? defaultFor(EditorColorScheme kind) => switch (kind) {
    .dark => dark,
    .light => light,
    .highContrastDark => hcDark,
    .highContrastLight => hcLight,
  };
}

final class const DarkenedColor(final ColorValue value, final double factor)
    extends ColorValue {
  @override
  EditorColor? resolve(IColorTheme theme) =>
      value.resolve(theme)?.darken(factor);
}

final class const LightenedColor(final ColorValue value, final double factor)
    extends ColorValue {
  @override
  EditorColor? resolve(IColorTheme theme) =>
      value.resolve(theme)?.lighten(factor);
}

/// [value] with its alpha multiplied by [factor].
final class const FadedColor(final ColorValue value, final double factor)
    extends ColorValue {
  @override
  EditorColor? resolve(IColorTheme theme) => value.resolve(theme)?.fade(factor);
}

/// [value] with the alpha [opacity], whatever it had before.
final class const ColorWithOpacity(final ColorValue value, final double opacity)
    extends ColorValue {
  @override
  EditorColor? resolve(IColorTheme theme) => switch (value.resolve(theme)) {
    EditorColor(rgba: Rgba(:final r, :final g, :final b)) => EditorColor(
      Rgba(r, g, b, opacity),
    ),
    null => null,
  };
}

/// [value] over [background], or as it is if the theme has no [background].
final class const OpaqueColor(
  final ColorValue value,
  final ColorValue background,
) extends ColorValue {
  @override
  EditorColor? resolve(IColorTheme theme) {
    final color = value.resolve(theme);
    final background = this.background.resolve(theme);
    return background == null ? color : color?.makeOpaque(background);
  }
}

/// The first of [values] that the theme has.
final class const FirstColorOf(final List<ColorValue> values)
    extends ColorValue {
  @override
  EditorColor? resolve(IColorTheme theme) {
    for (final candidate in values) {
      if (candidate.resolve(theme) case final color?) {
        return color;
      }
    }
    return null;
  }
}

/// [then] if the theme itself sets the color [condition], and [otherwise] if it
/// leaves it to the default.
final class const ConditionalColor(
  final ThemeColor condition,
  final ColorValue then,
  final ColorValue otherwise,
) extends ColorValue {
  @override
  EditorColor? resolve(IColorTheme theme) =>
      (theme.defines(condition) ? then : otherwise).resolve(theme);
}

/// [value] nearer to [background] by [factor], and then with its alpha
/// multiplied by [transparency].
final class const LessProminentColor(
  final ColorValue value,
  final ColorValue background, {
  required final double factor,
  required final double transparency,
}) extends ColorValue {
  @override
  EditorColor? resolve(IColorTheme theme) {
    final from = value.resolve(theme);
    if (from == null) {
      return null;
    }
    final background = this.background.resolve(theme);
    if (background == null) {
      return from.fade(factor * transparency);
    }
    final color = from.isDarkerThan(background)
        ? from.toLighterThan(background, factor)
        : from.toDarkerThan(background, factor);
    return color.fade(transparency);
  }
}

/// The colors that themes can set.
class ColorRegistry(Iterable<ColorContribution> colors) {
  final Map<String, ColorContribution> _colorsById = {
    for (final color in colors) color.id: color,
  };

  /// Adds [color], in place of an earlier one with the same id.
  void register(ColorContribution color) => _colorsById[color.id] = color;

  /// All colors, in the order in which their ids were registered.
  List<ColorContribution> get colors => [..._colorsById.values];

  /// Gives the default of [color] in [theme], or null if it has none.
  ///
  /// A [ColorContribution] that is not registered gives its own default.
  EditorColor? resolveDefaultColor(ThemeColor color, IColorTheme theme) {
    final contribution =
        _colorsById[color.id] ?? (color is ColorContribution ? color : null);
    return contribution?.defaultFor(theme.type)?.resolve(theme);
  }
}
