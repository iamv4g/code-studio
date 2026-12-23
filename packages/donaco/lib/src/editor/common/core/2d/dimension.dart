import 'package:meta/meta.dart';

/// A width and a height in pixels.
///
/// It also takes the place of upstream's `IDimension`.
@immutable
class const Dimension(final double width, final double height) {
  @override
  bool operator ==(Object other) =>
      other is Dimension && width == other.width && height == other.height;

  @override
  int get hashCode => Object.hash(width, height);
}
