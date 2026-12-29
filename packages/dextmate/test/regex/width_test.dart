import 'package:dextmate/src/regex/oniguruma_reader.dart';
import 'package:dextmate/src/regex/width.dart';
import 'package:test/test.dart';

(int, int?) _widthOf(String pattern, {bool foldsSeveral = true}) {
  final tree = readOniguruma(pattern);
  final width = WidthFinder(
    tree.groups,
    foldsSeveral: foldsSeveral,
  ).of(tree.root);
  return (width.min, width.max);
}

void main() {
  test('how much expressions match', () {
    const widths = <String, (int, int?)>{
      '': (0, 0),
      'abc': (3, 3),
      '[ab].': (2, 2),
      'ab|c|def': (1, 3),
      'a*': (0, null),
      'a+b': (2, null),
      'a{2,5}': (2, 5),
      '(?:ab){2,5}?c': (5, 11),
      '(?:){3,}': (0, 0),
      '(a|bc)': (1, 2),
      '(?>ab?)': (1, 2),
      r'(ab)\1': (4, 4),
      r'(?<n>a)|(?<n>bcd)\k<n>': (1, 6),
      r'(a|b\1)': (1, null),
      r'(ab?)\g<1>': (2, 4),
      r'(a\g<1>?b)': (2, null),
      r'(?=abc)(?!a)^$\b\K': (0, 0),
      '(?(a)bc|d)': (1, 3),
      '(a)?(?(1)bc|d)': (1, 3),
      '(?~abc)': (0, null),
      '(?~|abc|de)': (2, 2),
      '(?~|abc)d(?~|)': (1, 1),
    };
    widths.forEach((pattern, width) {
      expect(_widthOf(pattern), width, reason: pattern);
    });
  });

  test('without the case, letters can stand for several others', () {
    expect(_widthOf('(?i)ss'), (1, 6));
    expect(_widthOf('(?i)abc'), (1, 9));
    final tree = readOniguruma('(?i)s');
    expect(WidthFinder(tree.groups).of(tree.root).max, 3);
    expect(_widthOf('(?i)abcd'), (2, 12));
    expect(_widthOf('(?i)abcd', foldsSeveral: false), (4, 4));
  });

  test('repeats within each other stay below the largest number', () {
    final (min, max) = _widthOf('(?:(?:(?:a{99999}b){99999}c){99999}d){99999}');
    expect((min, max), (0x3fffffff, 0x3fffffff));
  });

  test('is fixed', () {
    expect(const Width(2, 2).isFixed, isTrue);
    expect(const Width(2, 3).isFixed, isFalse);
    expect(const Width(0, null).isFixed, isFalse);
  });
}
