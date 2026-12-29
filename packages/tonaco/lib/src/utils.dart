import 'regex/scanner.dart';

/// The scopes that a rule gives, with a blank between two of them. It can have
/// parts of the match: `$1`, or `${2:/downcase}` in small letters.
class RuleName(
  /// As it stands in the grammar.
  final String? source,
) {
  late final bool _hasCaptures = source?.contains(_capture) ?? false;

  static final _capture = RegExp(r'\$(\d+)|\$\{(\d+):/(downcase|upcase)\}');

  /// The scopes for [match] in [text].
  String? of(String text, ScanMatch match) =>
      _hasCaptures ? _filled(source!, text, match) : source;

  static String _filled(String source, String text, ScanMatch match) =>
      source.replaceAllMapped(_capture, (capture) {
        final group = int.tryParse(capture[1] ?? capture[2]!);
        // What is no group of the match stays as it is.
        if (group == null || group >= match.groupCount) return capture[0]!;
        var value = match.textOf(group, text);
        // A scope cannot begin with a dot.
        if (value.startsWith('.')) value = value.replaceFirst(_dots, '');
        return switch (capture[3]) {
          'downcase' => value.toLowerCase(),
          'upcase' => value.toUpperCase(),
          _ => value,
        };
      });

  static final _dots = RegExp(r'^\.+');
}

final _signs = RegExp(r'[\\|([{}\]).?*+^$]');

/// An expression that matches [text] and nothing else.
String escapeRegExpCharacters(String text) =>
    text.replaceAllMapped(_signs, (sign) => '\\${sign[0]}');
