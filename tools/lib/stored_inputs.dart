/// What one machine finds out about all stored inputs, for the many that try the
/// faults of the same commit.
///
/// Without a fault the port gives the same for the same inputs on each machine, so
/// that one of them can say that all agree with upstream, and which scenarios call
/// which function. But a machine can also be slower or have less memory. So a fault
/// that only all stored inputs notice counts when they pass on the same machine
/// without it, see [StoredInputsProof]. One that nothing notices needs no proof.
library;

import 'dart:convert';

import 'reach.dart';

/// Comes from a run of all stored inputs without a fault, as a file.
class const StoredInputs({
  /// The commit of the run, and how large its inputs and the results of upstream
  /// were. Nothing holds for others.
  required final String commit,
  required final int casesLength,
  required final int resultsLength,

  /// How long it took on that machine.
  required final Duration time,

  /// The functions, and what `parity/bin/called.dart` printed for them.
  required final List<MarkedBody> bodies,
  required final String called,
}) {
  factory parse(String json) {
    final value = jsonDecode(json) as Object?;
    if (value case {
      'commit': final String commit,
      'cases': final int casesLength,
      'results': final int resultsLength,
      'seconds': final int seconds,
      'bodies': final List<Object?> bodies,
      'called': final String called,
    }) {
      return StoredInputs(
        commit: commit,
        casesLength: casesLength,
        resultsLength: resultsLength,
        time: Duration(seconds: seconds),
        bodies: [
          for (final body in bodies)
            if (body case [final String file, final int start, final int end])
              (file: file, start: start, end: end)
            else
              throw FormatException('No body of a function', body),
        ],
        called: called,
      );
    }
    throw FormatException('Not what a run of all stored inputs writes', json);
  }

  Reach get reach => Reach(bodies, called);

  /// Whether this is about the files of [commit] with inputs and results so large.
  bool isFor({
    required String commit,
    required int casesLength,
    required int resultsLength,
  }) =>
      this.commit == commit &&
      this.casesLength == casesLength &&
      this.resultsLength == resultsLength;

  @override
  String toString() => jsonEncode({
    'commit': commit,
    'cases': casesLength,
    'results': resultsLength,
    'seconds': time.inSeconds,
    'bodies': [
      for (final (:file, :start, :end) in bodies) [file, start, end],
    ],
    'called': called,
  });
}

/// How all stored inputs noticed a fault.
sealed class const Notice();

/// [scenario] gave something else than upstream.
class const Differs(final String scenario) extends Notice;

/// It took longer than [limit], that of [StoredInputsProof.limit].
class const TooSlow(final Duration limit) extends Notice;

/// It ended without saying where.
class const Crashes() extends Notice;

/// Shows on this machine that it was the fault which all stored inputs noticed, and
/// not the machine.
///
/// Each proof is made once, for all faults that need it.
class StoredInputsProof({
  /// How long all stored inputs took on the other machine.
  required Duration time,

  /// The limit for a step that takes so long without a fault.
  required final Duration Function(Duration time) _limitFor,
}) {
  final Map<String?, Future<Duration>> _times = {};

  /// How long all stored inputs may take with a fault.
  ///
  /// It is short until they ran here without one. What takes longer has to be tried
  /// again then, so that a fault that hangs should not take long the first time.
  Duration get limit => _limit;
  Duration _limit = time * 1.5;

  /// Whether [notice] counts. If not, this machine is so slow that the fault has to
  /// be tried again, with the new [limit].
  ///
  /// [runUnchanged] runs all stored inputs of one scenario, or of all with null,
  /// without a fault, and returns how long it took. It throws if they do not pass.
  Future<bool> check(
    Notice notice, {
    required Future<Duration> Function(String? scenario) runUnchanged,
  }) async {
    final scenario = switch (notice) {
      Differs(:final scenario) => scenario,
      TooSlow() || Crashes() => null,
    };
    final time = await (_times[scenario] ??= runUnchanged(scenario));
    // The run that `--called` measures also marks the functions, and takes a little
    // longer. Too long a limit loses only time.
    if (scenario == null) _limit = _limitFor(time * 1.25);
    return notice is! TooSlow || notice.limit >= _limit;
  }
}
