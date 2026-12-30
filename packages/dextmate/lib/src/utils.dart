import 'regex/scanner.dart';

/// The scopes that a rule gives, with a blank between two of them. It can have
/// parts of the match: `$1`, or `${2:/downcase}` in small letters.
class RuleName(
  /// As it stands in the grammar.
  final String? source,
) {
  late final bool _hasCaptures =
      source != null && source!.contains(r'$') && source!.contains(_capture);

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

// Generated using https://github.com/alexdima/unicode-utils/blob/main/rtl-test.js
final RegExp _containsRtl = RegExp(
  r'(?:[\u05BE\u05C0\u05C3\u05C6\u05D0-\u05F4\u0608\u060B\u060D\u061B-'
  r'\u064A\u066D-\u066F\u0671-\u06D5\u06E5\u06E6\u06EE\u06EF\u06FA-'
  r'\u0710\u0712-\u072F\u074D-\u07A5\u07B1-\u07EA\u07F4\u07F5\u07FA'
  r'\u07FE-\u0815\u081A\u0824\u0828\u0830-\u0858\u085E-\u088E\u08A0-'
  r'\u08C9\u200F\uFB1D\uFB1F-\uFB28\uFB2A-\uFD3D\uFD50-\uFDC7\uFDF0-'
  r'\uFDFC\uFE70-\uFEFC]|\uD802[\uDC00-\uDD1B\uDD20-\uDE00\uDE10-'
  r'\uDE35\uDE40-\uDEE4\uDEEB-\uDF35\uDF40-\uDFFF]|\uD803[\uDC00-'
  r'\uDD23\uDE80-\uDEA9\uDEAD-\uDF45\uDF51-\uDF81\uDF86-\uDFF6]|'
  r'\uD83A[\uDC00-\uDCCF\uDD00-\uDD43\uDD4B-\uDFFF]|\uD83B[\uDC00-'
  r'\uDEBB])',
);

/// Whether [text] has a letter that is written from right to left.
bool containsRtl(String text) {
  for (var i = 0; i < text.length; i++) {
    // Most texts have none of the code units with which a match can begin, and
    // need no expression.
    final unit = text.codeUnitAt(i);
    if (unit >= 0x5be &&
        (unit <= 0x8c9 ||
            unit == 0x200f ||
            unit >= 0xfb1d ||
            unit == 0xd802 ||
            unit == 0xd803 ||
            unit == 0xd83a ||
            unit == 0xd83b)) {
      return _containsRtl.hasMatch(text);
    }
  }
  return false;
}
