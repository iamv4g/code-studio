/// Prints the nanoseconds that [body] needs for one of its [operations], as the
/// median of 15 rounds after a warm-up.
void measure(String name, int operations, void Function(int i) body) {
  final warmUp = Stopwatch()..start();
  var i = 0;
  while (warmUp.elapsedMilliseconds < 1000) {
    body(i++);
  }
  // A round takes about 100 ms, because the clock can be as coarse as 1 ms on
  // the web.
  final runs = (i / 10).ceil();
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
