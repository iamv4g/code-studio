import 'package:donaco/src/editor/common/model/search_budget.dart';
import 'package:test/test.dart';

void main() {
  SearchBudget? of(
    String pattern, {
    bool matchCase = true,
    Duration limit = const Duration(minutes: 1),
  }) => SearchBudget.of(pattern, matchCase: matchCase, limit: limit);

  /// Whether [text] can be searched, after which nothing else could if not.
  bool allows(String pattern, String text, {bool matchCase = true}) {
    final budget = of(pattern, matchCase: matchCase)!;
    expect(budget.isOver, isFalse);
    final result = budget.allows(text);
    expect(budget.isOver, !result);
    expect(budget.allows(''), result);
    expect(budget.allowsLength(0), result);
    return result;
  }

  test('there is none for what can take for ever', () {
    expect(of('(a+)+b'), isNull);
    expect(of('a+b'), isNotNull);
  });

  test('an expression with more ways gets less text at once', () {
    expect(of('foo')!.partLength, 1 << 16);
    expect(of('a.*b')!.partLength, 1024);
    expect(of('.*.*b')!.partLength, 128);
    expect(of('(a?){40}b')!.partLength, 1);
    // 125 ways, and 125 characters that count for 16 each: a million steps
    final million = '[a]{0,4}[a]{0,4}[a]{0,4}${'x' * 101}';
    expect(of(million)!.partLength, 1024);
  });

  test('a line can be longer if it is harmless', () {
    // As long as one part it always can.
    expect(allows('.*.*b', 'b' * 128), isTrue);
    expect(allows('.*.*b', 'b' * 129), isFalse);
    expect(allows('a.*b', 'a' * 3000), isFalse);
    expect(allows('a.*b', 'x' * 3000), isTrue);
    expect(allows('a.*b', 'a' * 1000 + 'x' * 1000), isTrue);
    expect(allows('a.*b', 'a' * 1001 + 'x' * 999), isFalse);
    expect(allows('a.*b', 'A' * 3000), isTrue);
    expect(allows('a.*b', 'A' * 3000, matchCase: false), isFalse);
    expect(allows('a.*b', 'x' * (1 << 16)), isTrue);
    expect(allows('a.*b', 'x' * ((1 << 16) + 1)), isFalse);
    // Twice the text takes twice the steps.
    expect(allows('foo', 'x' * 2000000), isTrue);
    expect(allows('foo', 'x' * 2000001), isFalse);
  });

  test('a text over lines counts with its length only', () {
    final budget = of(r'foo\n')!;
    expect(budget.allowsLength(2000000), isTrue);
    expect(budget.allowsLength(2000001), isFalse);
    expect(budget.allowsLength(1), isFalse);
    expect(budget.isOver, isTrue);
    expect(of(r'a.*\n')!.allowsLength(3000), isFalse);
  });

  test('nothing is allowed when the time is over', () {
    // The clock of a browser can still stand.
    const limit = Duration(microseconds: -1);
    expect(of('foo', limit: limit)!.allows('a'), isFalse);
    expect(of('foo', limit: limit)!.allowsLength(1), isFalse);
  });
}
