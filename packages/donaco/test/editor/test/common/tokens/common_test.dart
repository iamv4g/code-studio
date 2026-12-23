import 'package:donaco/src/editor/common/tokens/common.dart';
import 'package:test/test.dart';

void main() {
  group('RateLimiter', () {
    int runs(RateLimiter limiter, int times) {
      var runs = 0;
      for (var i = 0; i < times; i++) {
        limiter.runIfNotLimited(() => runs++);
      }
      return runs;
    }

    test('drops what comes too early', () {
      expect(RateLimiter().timesPerSecond, 5);
      expect(runs(RateLimiter(0.001), 100), 1);
    });

    test('runs what comes at the first moment that is allowed', () {
      expect(runs(RateLimiter(double.infinity), 100), 100);
    });

    test('runs again after the time between two runs', () async {
      final limiter = RateLimiter(50);
      expect(runs(limiter, 1), 1);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(runs(limiter, 1), 1);
    });

    test('counts in milliseconds', () async {
      // One run each second
      final limiter = RateLimiter(1);
      expect(runs(limiter, 1), 1);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(runs(limiter, 1), 0);
    });
  });
}
