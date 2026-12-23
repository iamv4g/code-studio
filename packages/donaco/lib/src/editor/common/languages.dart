import 'package:meta/meta.dart';

import 'encoded_token_attributes.dart';

/// Turns the names of languages into the numbers that tokens store, and back.
abstract interface class ILanguageIdCodec {
  LanguageId encodeLanguageId(String languageId);

  String decodeLanguageId(LanguageId languageId);
}

/// Who gives suggestions, or what else changes the text.
@immutable
class const ProviderId({
  final String? extensionId,
  final String? extensionVersion,
  final String? providerId,
}) {
  @override
  String toString() {
    final result = [
      ?extensionId,
      if (extensionVersion case final version? when version.isNotEmpty)
        '@$version',
      if (providerId case final id? when id.isNotEmpty) ':$id',
    ].join();
    return result.isEmpty ? 'unknown' : result;
  }

  String toStringWithoutVersion() => [
    ?extensionId,
    if (providerId case final id? when id.isNotEmpty) ':$id',
  ].join();
}

@immutable
class const VersionedExtensionId(
  final String extensionId,
  final String version,
) {
  /// Returns null if one of the two is missing or empty.
  static VersionedExtensionId? tryCreate(
    String? extensionId,
    String? version,
  ) =>
      extensionId == null ||
          extensionId.isEmpty ||
          version == null ||
          version.isEmpty
      ? null
      : VersionedExtensionId(extensionId, version);

  @override
  String toString() => '$extensionId@$version';
}

/// How to indent the text that a formatter writes.
@immutable
class const FormattingOptions({
  /// Size of a tab in spaces.
  required final int tabSize,

  /// Prefer spaces over tabs.
  required final bool insertSpaces,
});
