import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../encoded_token_attributes.dart';
import '../theme.dart';

/// The font of a scope. What is null is as in the rest of the editor.
@immutable
class const FontAttributes(
  final String? family,

  /// How many times as large as others.
  final num? size,
  final num? lineHeight,
) {
  /// This with what [style] says.
  FontAttributes overriddenBy(StyleAttributes style) => FontAttributes(
    style.fontFamily ?? family,
    style.fontSize ?? size,
    style.lineHeight ?? lineHeight,
  );

  @override
  bool operator ==(Object other) =>
      other is FontAttributes &&
      family == other.family &&
      size == other.size &&
      lineHeight == other.lineHeight;

  @override
  int get hashCode => Object.hash(family, size, lineHeight);

  @override
  String toString() => 'FontAttributes($family, $size, $lineHeight)';
}

/// What a `TokenEncoder` has made of a scope.
class const ScopeAttributes(
  /// The encoder. For another one this does not count.
  final Object owner, {

  /// Those of a token with the scope.
  required final EncodedTokenAttributes attributes,

  /// Those that go on to the scopes within it, without what selectors say, which
  /// look at each scope anew.
  required final EncodedTokenAttributes inherited,
  required final FontAttributes font,

  /// How much of each sequence of names is there, up to this scope.
  required final Uint16List progress,

  /// What the selectors say.
  required final StandardTokenType? ownType,
  required final bool hasBrackets,
});
