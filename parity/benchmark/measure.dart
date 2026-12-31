/// The part of the names to which `benchmark.dart` limits the operations. It is
/// encoded, because `dart compile` cuts a value at each comma.
final String _only = Uri.decodeComponent(const String.fromEnvironment('only'));

/// Whether some operation of [part] can be wanted, whose names start with it and
/// a colon. A program asks before it prepares a large file.
bool isWanted(String part) =>
    !_only.contains(':') || part.endsWith(_only.split(':').first);

/// Prints the nanoseconds that [body] needs for one of its [operations], as the
/// median of 15 rounds of about 30 ms after a warm-up. Work that takes so long
/// that the rounds need more than 3 s gets fewer of them, at least 3.
void measure(String name, int operations, void Function(int i) body) {
  if (!name.contains(_only)) {
    return;
  }
  final warmUp = Stopwatch()..start();
  var i = 0;
  while (warmUp.elapsedMilliseconds < 420) {
    body(i++);
  }
  final runs = (i / 14).ceil();
  final rounds = <double>[];
  final total = Stopwatch()..start();
  while (rounds.length < 15 &&
      (rounds.length < 3 || total.elapsedMilliseconds < 3000)) {
    rounds.add(_round(runs, () => body(i++)));
  }
  rounds.sort();
  final median = rounds[rounds.length ~/ 2];
  print('$name, ns\t${(median / operations).toStringAsFixed(1)}');
}

double _round(int runs, void Function() body) {
  final watch = Stopwatch()..start();
  for (var run = 0; run < runs; run++) {
    body();
  }
  return watch.elapsedMicroseconds * 1000 / runs;
}

/// Prints what the work gave. It has to be the same for the port and upstream.
void check(String name, Object result) => print('check $name\t$result');

/// Uses [result], so that no compiler leaves the work out.
void keep(int result) {
  if (result == -42) {
    print(result);
  }
}
