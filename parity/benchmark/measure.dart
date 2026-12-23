/// The part of the names to which `benchmark.dart` limits the operations.
const _only = String.fromEnvironment('only');

/// Prints the nanoseconds that [body] needs for one of its [operations], as the
/// median of 15 rounds of about 30 ms after a warm-up.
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
  final rounds = [
    for (var round = 0; round < 15; round++) _round(runs, () => body(i++)),
  ]..sort();
  print('$name, ns\t${(rounds[7] / operations).toStringAsFixed(1)}');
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
