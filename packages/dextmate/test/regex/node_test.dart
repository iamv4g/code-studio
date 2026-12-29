import 'package:dextmate/src/regex/node.dart';
import 'package:dextmate/src/regex/oniguruma_reader.dart';
import 'package:test/test.dart';

void main() {
  test('what nodes are when nothing else is said', () {
    const text = TextNode([0x61]);
    expect(text.ignoreCase, isFalse);
    expect(const RepeatNode(text, min: 0, max: null).isLazy, isFalse);
    const reference = BackreferenceNode([1]);
    expect((reference.ignoreCase, reference.isWithin), (false, false));
    final tree = RegexTree(root: text, groups: [GroupNode(0, text)], names: {});
    expect(tree.isTriedOncePerLine, isFalse);
  });

  test('only a group that something calls says so', () {
    List<bool> called(String pattern) => [
      for (final group in readOniguruma(pattern).groups) group.isCalled,
    ];
    expect(called('(a)(b)'), [false, false, false]);
    expect(called(r'(a)(b)\g<2>'), [false, false, true]);
    expect(called(r'(?<n>a\g<0>?)'), [true, false]);
  });
}
