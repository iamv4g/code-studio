import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenario.dart';
import 'package:code_studio_parity/scenarios.dart';
import 'package:test/test.dart';

void main() {
  test('equal results have no mismatch', () {
    final results = {
      'a': [
        {'x': 1},
        null,
      ],
    };
    expect(
      compareResults(
        {
          'a': [1, 2],
        },
        results,
        results,
      ),
      isEmpty,
    );
  });

  test('reports the smallest differing input', () {
    final [mismatch] = compareResults(
      {
        'a': [
          [1, 2, 3],
          [1],
          [2],
        ],
      },
      {
        'a': [
          {'x': 1},
          [true],
          0,
        ],
      },
      {
        'a': [
          {'x': 2},
          [false],
          0,
        ],
      },
    );
    expect(mismatch.count, 2);
    expect(mismatch.input, '[1]');
    expect(mismatch.detail, 'at [0]: upstream true, port false');
  });

  test('an input for which both sides throw is a mismatch', () {
    final results = {
      'a': [
        {'threw': true},
      ],
    };
    expect(
      compareResults(
        {
          'a': [1],
        },
        results,
        results,
      ),
      hasLength(1),
    );
  });

  test('a missing scenario or key is a mismatch', () {
    final cases = {
      'a': [1],
    };
    expect(
      compareResults(cases, {
        'a': [1],
      }, {}),
      hasLength(1),
    );
    expect(
      compareResults(
        cases,
        {
          'a': [
            {'x': null},
          ],
        },
        {
          'a': [<String, Object?>{}],
        },
      ),
      hasLength(1),
    );
  });

  group('texts', () {
    final cases = {
      'a': [1, 2],
    };

    test('equal ones have no mismatch', () {
      const text = '{"a":[{"x":1},null]}';
      expect(compareTexts(cases, text, text), isEmpty);
    });

    test('other texts of equal results have none either', () {
      expect(
        compareTexts(
          cases,
          '{"a":[{"x":1,"y":2},"\u20ac"]}',
          r'{"a":[{"y":2.0,"x":1.0},"\u20ac"]}',
        ),
        isEmpty,
      );
    });

    test('a different result is a mismatch', () {
      final [mismatch] = compareTexts(cases, '{"a":[1,2]}', '{"a":[1,3]}');
      expect(mismatch.scenario, 'a');
      expect(mismatch.input, '2');
      expect(mismatch.detail, 'at : upstream 2, port 3');
    });

    test('an input for which both sides throw is a mismatch', () {
      const text = '{"a":[1,{"threw":true}]}';
      expect(compareTexts(cases, text, text), hasLength(1));
    });

    test('a missing scenario is a mismatch', () {
      expect(compareTexts(cases, '{"a":[1,2]}', '{}'), hasLength(1));
    });
  });

  test('the generator is reproducible', () {
    final a = Rng(7);
    final b = Rng(7);
    final values = [for (var i = 0; i < 50; i++) a.below(10)];
    expect(values, [for (var i = 0; i < 50; i++) b.below(10)]);
    expect(values.toSet().length, greaterThan(5));
  });

  test('the sequences of two seeds do not meet', () {
    // About what a run takes for a scenario. With other seeds the test could
    // fail by chance, once in 70 times: two pairs of numbers can be the same.
    const length = 2000000;
    Iterable<int> pairs(int seed) sync* {
      final rng = Rng.forScenario(seed, 'observables');
      var last = rng.below(1 << 24);
      for (var i = 1; i < length; i++) {
        final next = rng.below(1 << 24);
        yield last << 24 | next;
        last = next;
      }
    }

    // These two gave the same input when the sequence was a short one.
    final seen = pairs(1000113).toSet();
    expect(pairs(1000166).where(seen.contains), isEmpty);
  });

  test('each scenario has its own sequence for each seed', () {
    String start(int seed, String name) {
      final rng = Rng.forScenario(seed, name);
      return [for (var i = 0; i < 4; i++) rng.below(1000000)].join(',');
    }

    // Written down, so that another version of Dart gives the same inputs.
    expect(start(1, 'range'), '553533,285003,858852,432483');
    expect({
      for (final seed in [1, 2, 51660273434])
        for (final scenario in scenarios) start(seed, scenario.name),
    }, hasLength(3 * scenarios.length));
  });
}
