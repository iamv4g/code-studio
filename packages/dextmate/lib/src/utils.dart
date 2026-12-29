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

/// Whether [scope] is [name] or a more exact one, as `string.quoted` is of
/// `string`.
bool isKindOf(String scope, String name) =>
    scope.startsWith(name) &&
    (scope.length == name.length || scope.codeUnitAt(name.length) == 0x2e);

/// Compares lists of names, the shorter one first. None at all comes before an
/// empty one.
int compareNames(List<String>? a, List<String>? b) {
  if (a == null || b == null) {
    return (a == null ? 0 : 1) - (b == null ? 0 : 1);
  }
  if (a.length != b.length) return a.length - b.length;
  for (var i = 0; i < a.length; i++) {
    final result = a[i].compareTo(b[i]);
    if (result != 0) return result;
  }
  return 0;
}
