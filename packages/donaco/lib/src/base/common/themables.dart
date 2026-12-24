import 'package:meta/meta.dart';

/// A color that the theme defines under the name [id].
///
/// The registered colors are `ColorIdentifier`s, which implement this class.
@immutable
interface class const ThemeColor(final String id) {
  @override
  bool operator ==(Object other) => other is ThemeColor && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'ThemeColor($id)';
}

/// An icon that the theme defines under the name [id], in a [color] if it has
/// one.
@immutable
final class const ThemeIcon(final String id, {final ThemeColor? color}) {
  @override
  bool operator ==(Object other) =>
      other is ThemeIcon && other.id == id && other.color == color;

  @override
  int get hashCode => Object.hash(id, color);

  @override
  String toString() =>
      color == null ? 'ThemeIcon($id)' : 'ThemeIcon($id, ${color!.id})';
}
