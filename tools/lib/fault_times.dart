import 'dart:math';

/// How long the faults of each file take, so that the parts of a run can take
/// about the same time.
///
/// It decides only in which part a fault is tried. Without a row, with a wrong
/// one or with an empty table the parts are less even, and each fault is still in
/// exactly one of them.
class const FaultTimes(final Map<String, int> _seconds) {
  /// Reads the table that [tableOf] writes. Lines with `#` are comments.
  factory parse(String table) => FaultTimes({
    for (final line in table.split('\n'))
      if (line.split('\t') case [final file, final seconds]
          when !line.startsWith('#'))
        file: int.parse(seconds),
  });

  /// Makes the table from the [logs] of the parts, as GitHub gives them: each
  /// line begins with its time. A file that a part did not finish is left out
  /// there. The [source] stands in the first line.
  ///
  /// It has only the files that take longer or shorter than others by five
  /// minutes and more, for all their faults together.
  static String tableOf(Iterable<String> logs, {required String source}) {
    final times = <String, ({int faults, double seconds})>{};
    for (final log in logs) {
      DateTime? begin;
      for (final line in log.split('\n')) {
        final match = _line.firstMatch(line);
        if (match == null) continue;
        final time = DateTime.parse(match[1]!);
        final text = match[2]!;
        if (_command.hasMatch(text)) begin ??= time;
        final result = _result.firstMatch(text);
        if (result == null || begin == null) continue;
        final [faults, survived, unexplained] = [
          for (var i = 2; i <= 4; i++) int.parse(result[i]!),
        ];
        final withRow = survived - unexplained;
        final before = times[result[1]!] ?? (faults: 0, seconds: 0);
        times[result[1]!] = (
          faults: before.faults + faults - withRow,
          seconds:
              before.seconds +
              time.difference(begin).inMilliseconds / 1000 -
              withRow * _secondsWithRow(result[1]!),
        );
        begin = time;
      }
    }
    return [
      '# The seconds for a fault of a file, where they are far from '
          '$_usualSeconds. $source',
      for (final file in times.keys.toList()..sort())
        if (times[file]! case (:final faults, :final seconds)
            when (seconds - faults * _usualSeconds).abs() >= 300)
          '$file\t${max(1, (seconds / max(1, faults)).round())}',
      '',
    ].join('\n');
  }

  static final _line = RegExp(r'^\uFEFF?(\d{4}-\d\d-\d\dT[\d:.]+Z) (.*?)\r?$');
  static final _command = RegExp(
    r'^##\[group\]Run dart run tools/mutate\.dart',
  );
  static final _result = RegExp(
    r'^(packages/\S+): (\d+) faults, .* (\d+) survived \((\d+) unexplained\)\.$',
  );

  /// The seconds for a fault of a file without a row: the median of the files in
  /// the nightly run of 2026-12-28, which has two faults at a time.
  static const _usualSeconds = 11;

  /// Those for a fault with a row in `equivalent_mutants.tsv`. It survives, so
  /// that it runs every test file and all stored inputs of the scenarios that call
  /// its function. Those of `donaco` are many. With these numbers the times of the
  /// nightly run of 2026-12-30 fit well; it was the second one with `--called`.
  static int _secondsWithRow(String file) =>
      file.startsWith('packages/donaco/') ? 140 : 45;

  /// The seconds that a fault of [file] takes, about. [hasRow] says whether it
  /// has one in `equivalent_mutants.tsv`.
  int secondsFor(String file, {required bool hasRow}) =>
      hasRow ? _secondsWithRow(file) : max(1, _seconds[file] ?? _usualSeconds);
}
