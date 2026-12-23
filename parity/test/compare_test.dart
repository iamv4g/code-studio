import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenario.dart';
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

  test('the generator is reproducible', () {
    final a = Rng(7);
    final b = Rng(7);
    final values = [for (var i = 0; i < 50; i++) a.below(10)];
    expect(values, [for (var i = 0; i < 50; i++) b.below(10)]);
    expect(values.toSet().length, greaterThan(5));
  });
}
