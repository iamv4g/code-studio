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
  /// line begins with its time. Of a file that a part did not finish it takes the
  /// faults up to the last line that says how many were tried. The [source] stands
  /// in the first line.
  ///
  /// A slow machine takes 1.6 times as long as a fast one, and a file often lies on
  /// one alone. So the times are those of a machine in the middle, by how long each
  /// took for the same inputs without a fault: the first ones of each scenario, and in
  /// older runs all. A part without a fault in the core does not say it.
  ///
  /// It has only the files that take longer or shorter than others by five
  /// minutes and more, for all their faults together.
  static String tableOf(Iterable<String> logs, {required String source}) {
    final times = <String, ({int faults, double seconds})>{};
    void add(String file, int faults, int withRow, Duration time) {
      final before = times[file] ?? (faults: 0, seconds: 0);
      times[file] = (
        faults: before.faults + faults - withRow,
        seconds:
            before.seconds +
            time.inMilliseconds / 1000 -
            withRow * _secondsWithRow(file),
      );
    }

    final speeds = [
      for (final log in logs)
        if (_sameInputs.firstMatch(log) case final match?) int.parse(match[1]!),
    ]..sort();
    for (final log in logs) {
      final factor = switch (_sameInputs.firstMatch(log)) {
        final match? => speeds[speeds.length ~/ 2] / int.parse(match[1]!),
        null => 1.0,
      };
      DateTime? begin;
      // The file that is not finished, and how far it has come.
      var file = '';
      (int, Duration)? tried;
      for (final line in log.split('\n')) {
        final match = _line.firstMatch(line);
        if (match == null) continue;
        final time = DateTime.parse(match[1]!);
        Duration since(DateTime begin) => time.difference(begin) * factor;
        final text = match[2]!;
        if (_begin.firstMatch(text) case final match?) {
          (begin, file, tried) = (time, match[1]!, null);
        }
        if (_progress.firstMatch(text) case final match? when begin != null) {
          tried = (int.parse(match[1]!), since(begin));
        }
        final result = _result.firstMatch(text);
        if (result == null || begin == null) continue;
        final [faults, survived, unexplained] = [
          for (var i = 2; i <= 4; i++) int.parse(result[i]!),
        ];
        final withRow = survived - unexplained;
        add(result[1]!, faults, withRow, since(begin));
        (begin, tried) = (time, null);
      }
      // Which of them have a row is not known here.
      if (tried case (final faults, final time)) add(file, faults, 0, time);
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

  static final _sameInputs = RegExp(
    r'The step "(?:all stored inputs|first inputs of each scenario)" '
    r'takes (\d+) s\.',
  );

  /// The time before the first file is for the inputs without a fault.
  static final _begin = RegExp(r'^(packages/\S+): begins\.$');
  static final _progress = RegExp(r'^  (\d+) of \d+ tried,');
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
