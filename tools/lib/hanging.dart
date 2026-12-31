/// Faults that made a scenario hang in an earlier nightly run, so that the next
/// one need not wait for them as long again.
///
/// A fault that ends in a loop counts as noticed once a step has taken four times
/// as long as without it. That is some minutes for the step with the first inputs
/// of all scenarios. The one scenario in which the fault hung shows it after some
/// seconds, but a fault that is only slow must not pass for one that hangs. So the
/// short limit is only for a fault that ran into the long one before, in a file
/// that has not changed since. Any other fault is tried as if there were no list.
library;

import 'dart:convert';

import 'caught.dart';

/// What stands before the name of a scenario on stderr of `parity/bin/replay.dart`,
/// as in `parity/lib/batches.dart`.
const kScenarioBegins = 'begins: ';

/// A line of the list: [scenario] hung with the fault [id] in [file].
class const HangingFault({
  required final String file,
  required final String id,

  /// The [hashOf] the whole file without the fault.
  required final String source,
  required final String scenario,

  /// Whether this run took the short way, and rests on the proof of another one.
  required final bool isFromList,
}) {
  /// Reads the lines of an earlier run. They are data from outside: it leaves out
  /// a line that is none, and one with a file or scenario that is not in [files]
  /// or [scenarios].
  static List<HangingFault> parse(
    String content, {
    required Set<String> files,
    required Set<String> scenarios,
  }) => [
    for (final line in const LineSplitter().convert(content))
      if (line.split('\t')
          case [
            final file,
            final id,
            final source,
            final scenario,
            _kFromList || _kProven,
          ]
          when files.contains(file) && scenarios.contains(scenario))
        HangingFault(
          file: file,
          id: id,
          source: source,
          scenario: scenario,
          isFromList: line.endsWith(_kFromList),
        ),
  ];

  static const _kFromList = 'from the list';
  static const _kProven = 'proven in this run';

  static String hashOf(String source) => '${ContentHash()..addText(source)}';

  @override
  String toString() =>
      '$file\t$id\t$source\t$scenario\t${isFromList ? _kFromList : _kProven}';
}

/// What became of a fault: its [outcome], and where it hung if it did.
typedef Tried<T> = ({T outcome, String? hungIn, bool isFromList});

/// Tries a fault, for which an earlier run has proven that it hangs in the
/// scenario [proven] if that is not null.
///
/// Then [hangsAgain] tries this scenario alone, with a short limit. If the fault
/// does not hang there, that says nothing about it: [ordinary] tries it as any
/// other, and it does not come onto the list again, whatever the result.
Future<Tried<T>> tryFault<T>({
  required String? proven,
  required Future<bool> Function(String scenario) hangsAgain,
  required Future<({T outcome, String? hungIn})> Function() ordinary,
  required T hanging,
}) async {
  if (proven != null && await hangsAgain(proven)) {
    return (outcome: hanging, hungIn: proven, isFromList: true);
  }
  final (:outcome, :hungIn) = await ordinary();
  return (
    outcome: outcome,
    hungIn: proven == null ? hungIn : null,
    isFromList: false,
  );
}
