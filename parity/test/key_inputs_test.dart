import 'package:code_studio_parity/key_inputs.dart';
import 'package:test/test.dart';

void main() {
  Map<String, Object?> result(List<List<int>> selections) => {
    'selections': selections,
  };
  const compose = {
    'keys': [
      {
        'compose': 'a',
        'selected': [1, 1],
      },
    ],
  };
  const type = {
    'keys': [
      {'text': 'a'},
    ],
  };

  group('a composed text is compared', () {
    int count(List<List<int>> selections, {Map<String, Object?> step = type}) =>
        comparableResults(
          {
            'steps': [
              {'focus': true},
              step,
              compose,
              type,
            ],
          },
          [
            result([
              [1, 1, 1, 1],
            ]),
            for (var i = 0; i < 4; i++) result(selections),
          ],
        );

    test('with one cursor, and with others that are not before it', () {
      expect(
        count([
          [1, 2, 1, 2],
        ]),
        5,
      );
      expect(
        count([
          [3, 2, 2, 2],
          [1, 2, 1, 2],
          [4, 1, 5, 1],
          [5, 2, 5, 2],
        ]),
        5,
      );
      // Behind it in the same line, on both its lines, and one line above
      for (final other in [
        [2, 3, 2, 4],
        [3, 4, 3, 4],
        [4, 1, 3, 4],
        [1, 9, 1, 1],
      ]) {
        expect(
          count([
            [3, 2, 2, 2],
            other,
          ], step: compose),
          5,
        );
      }
    });

    test('until another cursor is before the first one in its line', () {
      for (final other in [
        [2, 1, 2, 1],
        [1, 1, 2, 1],
        [2, 1, 1, 9],
      ]) {
        final selections = [
          [3, 2, 2, 2],
          other,
        ];
        expect(count(selections), 3);
        expect(count(selections, step: compose), 2);
      }
    });
  });

  test('a text without any room is not compared, all else is', () {
    Map<String, Object?> result(num contentWidth) => {
      'text': 'a',
      'contentWidth': contentWidth,
      'numbers': <Object?>[],
      'lines': <Object?>[],
      'targets': <Object?>[],
    };
    final results = [result(0), result(-1), result(56)];
    expect(leaveOutHiddenText(results), 1);
    expect(results, [
      result(0),
      {'text': 'a', 'contentWidth': -1, 'numbers': <Object?>[]},
      result(56),
    ]);
  });
}
