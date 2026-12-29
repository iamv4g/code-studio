import 'dart:convert';

import 'package:test/test.dart';

import '../read_upstream.dart'
    if (dart.library.js_interop) '../read_upstream_web.dart';
import 'find.dart';

/// A case of `test_utf8.c`: what a group of [pattern] matches in [text], null if
/// there is no match, and whether the expression is not valid.
typedef _Case = ({
  String pattern,
  String text,
  int group,
  (int, int)? place,
  bool isValid,
});

/// The cases with another result here, and why.
const _kDifferent = {
  r'(z)()()(?<_9>a)\g<_9>': _kPlainGroups,
  r'\g<_A>\g<_A>|\zEND(.a.)(?<_A>.b.)': _kPlainGroups,
  r'(?!abc).*\z':
      'In VS Code, what begins with `.*` is only tried at the start of a line.',
  r'a(?~(?~)).':
      'An absent function within another. Oniguruma says itself that its results '
      'are strange.',
  r'\p{InBasicLatin}': _kNoBlocks,
  r'\p{In_Enclosed_CJK_Letters_and_Months}': _kNoBlocks,
};

const _kPlainGroups =
    'VS Code sets ONIG_OPTION_CAPTURE_GROUP, so that groups without a name count '
    'beside those with one.';
const _kNoBlocks = 'No grammar of VS Code names a block of Unicode.';

/// How many cases have what no grammar of VS Code has.
const _kUnsupported = {
  'levels of references are not supported': 4,
  'text segments are not supported': 55,
  'callouts are not supported': 7,
  'the options C, I and L are not supported': 26,
};

void main() {
  test('cases of Oniguruma', () async {
    final (:cases, :skipped) = _parse(
      (await readUpstream(const ['oniguruma/test/test_utf8.c'])).values.single,
    );
    final unsupported = <String, int>{};
    final failures = <String>{};
    for (final (:pattern, :text, :group, :place, :isValid) in cases) {
      Object? result;
      try {
        result = switch (find(pattern, text)) {
          final groups? => groups[group],
          null => null,
        };
      } on FormatException catch (error) {
        final message = error.message;
        if (message.endsWith('not supported')) {
          unsupported.update(message, (count) => count + 1, ifAbsent: () => 1);
          continue;
        }
        result = message;
      }
      if (isValid ? result != place : result is! String) {
        failures.add(pattern);
      }
    }
    expect(failures, _kDifferent.keys.toSet());
    expect(unsupported, _kUnsupported);
    // So that none is missed because it is written in another way.
    expect((cases.length, skipped), (1438, 6));
  });
}

final _call = RegExp(
  r'^\s*(x2|x3|n|e)\(((?:\s*"(?:[^"\\]|\\.)*")+),\s*((?:\s*"(?:[^"\\]|\\.)*")+)'
  r'(?:,\s*(\w+))?(?:,\s*(\d+))?(?:,\s*(\d+))?\);',
  multiLine: true,
);
final _literal = RegExp(r'"((?:[^"\\]|\\.)*)"');
final _escape = RegExp(
  r'\\(?:x([0-9a-fA-F]{1,2})|([0-7]{1,3})|u([0-9a-fA-F]{4})|(.))',
);

/// Leaves out the cases with bytes that are no UTF-8, which no string has.
({List<_Case> cases, int skipped}) _parse(String source) {
  final cases = <_Case>[];
  var skipped = 0;
  for (final match in _call.allMatches(source)) {
    final List<int> text;
    final String pattern;
    try {
      pattern = utf8.decode(_bytesOf(match[2]!));
      text = _bytesOf(match[3]!);
      utf8.decode(text);
    } on FormatException {
      skipped++;
      continue;
    }
    int place(int group) =>
        utf8.decode(text.sublist(0, int.parse(match[group]!))).length;
    final kind = match[1]!;
    cases.add((
      pattern: pattern,
      text: utf8.decode(text),
      group: kind == 'x3' ? int.parse(match[6]!) : 0,
      place: kind.startsWith('x') ? (place(4), place(5)) : null,
      isValid: kind != 'e',
    ));
  }
  return (cases: cases, skipped: skipped);
}

/// The bytes of one or several literals of C that stand beside each other.
List<int> _bytesOf(String literals) => [
  for (final literal in _literal.allMatches(literals))
    ..._bytesOfOne(literal[1]!),
];

Iterable<int> _bytesOfOne(String literal) sync* {
  var end = 0;
  for (final escape in _escape.allMatches(literal)) {
    yield* utf8.encode(literal.substring(end, escape.start));
    end = escape.end;
    if (escape[3] case final codePoint?) {
      yield* utf8.encode(String.fromCharCode(int.parse(codePoint, radix: 16)));
      continue;
    }
    yield switch (escape) {
      _ when escape[1] != null => int.parse(escape[1]!, radix: 16),
      _ when escape[2] != null => int.parse(escape[2]!, radix: 8),
      _ => switch (escape[4]!) {
        'n' => 0x0a,
        't' => 0x09,
        'r' => 0x0d,
        'f' => 0x0c,
        'v' => 0x0b,
        'a' => 0x07,
        final letter => letter.codeUnitAt(0),
      },
    };
  }
  yield* utf8.encode(literal.substring(end));
}
