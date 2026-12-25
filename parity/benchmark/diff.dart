import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/default_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/legacy_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/package_lines_diff_computer.dart';

import 'measure.dart';

/// The same work as in `diff.ts`: the diff of two whole texts.
void main() {
  for (final lineCount in [100, 1000, 10000]) {
    final text = _text(lineCount);
    _measure('$lineCount lines, 1% changed', text, _edit(text, 10));
    _measure('$lineCount lines, 20% changed', text, _edit(text, 200));
  }
  final large = _text(50000);
  _measure('50000 lines, 1% changed', large, _edit(large, 10));
  final vietnamese = _text(1000, _vietnamese);
  _measure(
    '1000 Vietnamese lines, 5% changed',
    vietnamese,
    _edit(vietnamese, 50, _vietnamese),
  );
  final words = _line(_words, 2000).split(' ');
  final changedWords = [...words];
  for (var i = 0; i < 40; i++) {
    changedWords[_below(words.length)] = 'changed';
  }
  _measure(
    'a line of 13000 characters, 40 words changed',
    [words.join(' ')],
    [changedWords.join(' ')],
  );
  _measure('300 lines, all different', _text(300), _text(300));
  final text = _text(5000);
  _measure('5000 lines, 400 moved', text, [
    ...text.sublist(500, 900),
    ...text.sublist(0, 500),
    ...text.sublist(900),
  ], computeMoves: true);
  _measure('5000 lines, all indented', text, [
    for (final line in text) '  $line',
  ], ignoreTrimWhitespace: false);
}

void _measure(
  String name,
  List<String> original,
  List<String> modified, {
  bool computeMoves = false,
  bool ignoreTrimWhitespace = true,
}) {
  final options = LinesDiffComputerOptions(
    ignoreTrimWhitespace: ignoreTrimWhitespace,
    computeMoves: computeMoves,
  );
  const computers = <(String, ILinesDiffComputer)>[
    ('advanced', DefaultLinesDiffComputer()),
    ('default', PackageLinesDiffComputer()),
    ('legacy', LegacyLinesDiffComputer()),
  ];
  for (final (algorithm, computer) in computers) {
    LinesDiff compute() => computer.computeDiff(original, modified, options);
    final LinesDiff(:changes, :moves) = compute();
    check(
      '$algorithm: $name',
      '${changes.length} ${changes.first} ${changes.last} ${moves.length}',
    );
    measure('$algorithm: $name', 1, (_) => keep(compute().changes.length));
  }
}

const _words = [
  ...['final', 'value', '=', 'compute(range,', 'offset);', 'return', 'the'],
  ...['lines', 'that', 'changed', 'between', 'two', 'versions', 'of', 'a'],
  'file',
];
const _vietnamese = [
  ...['Tôi', 'muốn', 'trình', 'soạn', 'thảo', 'chạy', 'thật', 'nhanh', 'với'],
  ...['tiếng', 'Việt', 'có', 'dấu', 'và', 'những', 'dòng', 'rất', 'dài'],
];

var _seed = 7;
int _below(int max) => (_seed = _seed * 48271 % 2147483647) % max;

String _line(List<String> words, int length) =>
    '  ' * _below(4) +
    [for (var i = 0; i < length; i++) words[_below(words.length)]].join(' ');

List<String> _text(int lineCount, [List<String> words = _words]) => [
  for (var i = 0; i < lineCount; i++) _line(words, 8),
];

List<String> _edit(
  List<String> text,
  int perThousand, [
  List<String> words = _words,
]) => [
  for (final line in text)
    ...switch (_below(1000)) {
      final n when n >= perThousand => [line],
      final n => switch (n % 4) {
        0 => const [],
        1 => [line, _line(words, 8)],
        2 => [_line(words, 8)],
        _ => [_changeWord(line)],
      },
    },
];

String _changeWord(String line) {
  final words = line.split(' ');
  words[_below(words.length)] = 'changed';
  return words.join(' ');
}
