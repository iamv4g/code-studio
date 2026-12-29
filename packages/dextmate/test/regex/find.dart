import 'package:dextmate/src/regex/compiler.dart';
import 'package:dextmate/src/regex/machine.dart';
import 'package:dextmate/src/regex/oniguruma_reader.dart';
import 'package:dextmate/src/regex/program.dart';
import 'package:test/test.dart';

Program programOf(String pattern) => compile(readOniguruma(pattern));

/// Where the first match of [pattern] and its groups start and end, with null for
/// a group that has none. Null if there is no match.
List<(int, int)?>? find(
  String pattern,
  String text, {
  int start = 0,
  SearchOptions options = const SearchOptions(),
}) {
  final program = programOf(pattern);
  final machine = Machine()..setText(text);
  return switch (machine.search(program, start, options)) {
    .failed => null,
    .gaveUp => throw StateError('The machine gave up'),
    .matched => [
      for (var group = 0; group < program.groupCount; group++)
        machine.startOf(group) < 0
            ? null
            : (machine.startOf(group), machine.endOf(group)),
    ],
  };
}

/// What the first match of [pattern] in [text] has, or null.
String? match(
  String pattern,
  String text, {
  int start = 0,
  SearchOptions options = const SearchOptions(),
}) => switch (find(pattern, text, start: start, options: options)?.first) {
  (final from, final to) => text.substring(from, to),
  null => null,
};

/// Checks where expressions and their groups match in a text.
void expectMatches(List<(String, String, List<(int, int)?>?)> cases) {
  for (final (pattern, text, expected) in cases) {
    expect(find(pattern, text), expected, reason: '$pattern in $text');
  }
}
