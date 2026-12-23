import 'package:donaco/src/base/common/reg_exp.dart';
import 'package:test/test.dart';

void main() {
  group('matchesFrom', () {
    List<(int, int)> matches(RegExp regExp, String text, [int start = 0]) => [
      // More would be a loop without an end.
      for (final match in regExp.matchesFrom(text, start).take(20))
        (match.start, match.end),
    ];

    test('finds what allMatches finds', () {
      final regExp = RegExp(r'\d+');
      expect(matches(regExp, '1 22 333'), [(0, 1), (2, 4), (5, 8)]);
      expect(matches(regExp, '1 22 333', 3), [(3, 4), (5, 8)]);
      expect(matches(regExp, 'a'), isEmpty);
    });

    test('starts at the start of the text', () {
      expect(RegExp('a').matchesFrom('ab').single.start, 0);
    });

    test('goes on after an empty match', () {
      expect(matches(RegExp('a*'), 'baa'), [(0, 0), (1, 3), (3, 3)]);
      expect(matches(RegExp(''), '😀'), [(0, 0), (1, 1), (2, 2)]);
    });

    test('goes on after an empty match of a unicode pattern', () {
      expect(matches(RegExp('', unicode: true), '😀'), [(0, 0), (2, 2)]);
      expect(matches(RegExp(r'\b', unicode: true), 'zAAB😀'), [(0, 0), (4, 4)]);
      expect(matches(RegExp(r'\b', unicode: true), '😀B'), [(2, 2), (3, 3)]);
      expect(matches(RegExp('', unicode: true), '\ud83d'), [(0, 0), (1, 1)]);
    });

    test('finds nothing after the end', () {
      expect(matches(RegExp(''), 'ab', 2), [(2, 2)]);
      expect(matches(RegExp(''), 'ab', 3), isEmpty);
    });
  });
}
