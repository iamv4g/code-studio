/// Runs callbacks at most [timesPerSecond] times each second, and drops the
/// others.
class RateLimiter([final double timesPerSecond = 5]) {
  int _lastRun = 0;
  final double _minimumTimeBetweenRuns =
      Duration.millisecondsPerSecond / timesPerSecond;

  void runIfNotLimited(void Function() callback) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastRun >= _minimumTimeBetweenRuns) {
      _lastRun = now;
      callback();
    }
  }
}
