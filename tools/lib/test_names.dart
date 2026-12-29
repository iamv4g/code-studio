/// Reads test names from upstream TypeScript tests and from Dart tests.
library;

/// The tests one source file declares.
class TestNames {
  TestNames({
    required this.active,
    required this.skipped,
    required this.dynamicCount,
  });

  /// Literal names of the tests that run, in source order.
  final List<String> active;

  /// Literal names of the tests that are declared but skipped.
  final List<String> skipped;

  /// Declarations whose name is computed. They cannot be matched by name.
  final int dynamicCount;
}

final _call = RegExp(
  r'^[ \t]*test(?:Widgets|Lib)?(\.skip|\.only)?\(\s*',
  multiLine: true,
);

/// Extracts the names of the `test(...)` and `testWidgets(...)` calls of [source],
/// and of `testLib(...)`, the helper of `vscode-oniguruma`.
///
/// This is a scan, not a parse. Tests declared through a helper with another
/// name are not seen; the port of such a file must be reviewed by hand.
TestNames readTestNames(String source) {
  final active = <String>[];
  final skipped = <String>[];
  var dynamicCount = 0;
  for (final match in _call.allMatches(source)) {
    final name = _readLiteral(source, match.end);
    if (name == null) {
      dynamicCount++;
    } else if (match[1] == '.skip') {
      skipped.add(name);
    } else {
      active.add(name);
    }
  }
  return TestNames(
    active: active,
    skipped: skipped,
    dynamicCount: dynamicCount,
  );
}

String? _readLiteral(String source, int start) {
  var index = start;
  final raw = source.startsWith('r', index);
  if (raw) index++;
  if (index >= source.length) return null;
  final quote = source[index];
  if (quote != "'" && quote != '"' && quote != '`') return null;
  final buffer = StringBuffer();
  for (index++; index < source.length; index++) {
    final char = source[index];
    if (char == quote) {
      // A concatenated name is computed.
      final rest = source.substring(index + 1).trimLeft();
      return rest.startsWith('+') ? null : buffer.toString();
    }
    if (char == r'$' && !raw) {
      final next = index + 1 < source.length ? source[index + 1] : '';
      if (quote == '`' && next == '{') return null;
    }
    if (char == r'\' && !raw && index + 1 < source.length) {
      index++;
      buffer.write(switch (source[index]) {
        'n' => '\n',
        't' => '\t',
        'r' => '\r',
        final other => other,
      });
    } else {
      buffer.write(char);
    }
  }
  return null;
}
