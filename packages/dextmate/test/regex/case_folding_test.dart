import 'package:dextmate/src/regex/case_folding.dart';
import 'package:dextmate/src/regex/char_set.dart';
import 'package:test/test.dart';

int _of(String letter) => letter.runes.single;

CharSet _set(String letters) =>
    CharSet([for (final c in letters.runes) (c, c)]);

void main() {
  test('folds to the letter that stands for all', () {
    const folds = {
      ...{'A': 'a', 'Z': 'z', 'a': 'a', '@': '@', '[': '[', 'É': 'é'},
      ...{'\u212a': 'k', 'ſ': 's', 'Σ': 'σ', 'ς': 'σ', 'Ā': 'ā', 'ā': 'ā'},
      ...{'\u{10400}': '\u{10428}', '日': '日', 'µ': 'μ'},
    };
    folds.forEach((from, to) {
      expect(CaseFolding.fold(_of(from)), _of(to), reason: from);
    });
  });

  test('all folds of Unicode 14', () {
    var count = 0;
    var sum = 0;
    for (var c = 0; c <= kMaxCodePoint; c++) {
      final fold = CaseFolding.fold(c);
      if (fold == c) continue;
      count++;
      sum = (sum * 31 + c * 7 + fold) % 1000000007;
    }
    expect((count, sum), (1426, 683362235));
  });

  test('folds to several letters', () {
    expect(CaseFolding.foldToSeveral(_of('ß')), 'ss');
    expect(CaseFolding.foldToSeveral(_of('ẞ')), 'ss');
    expect(CaseFolding.foldToSeveral(_of('ﬃ')), 'ffi');
    expect(CaseFolding.foldToSeveral(_of('s')), isNull);
    expect(CaseFolding.foldToSeveral(0xde), isNull);
    var count = 0;
    for (var c = 0; c <= kMaxCodePoint; c++) {
      if (CaseFolding.foldToSeveral(c) != null) count++;
    }
    expect(count, 104);
  });

  test('letters that are equal', () {
    expect(CaseFolding.equalTo(_of('k')), _set('kK\u212a'));
    expect(CaseFolding.equalTo(_of('\u212a')), _set('kK\u212a'));
    expect(CaseFolding.equalTo(_of('ß')), _set('ßẞ'));
    expect(CaseFolding.equalTo(_of('1')), _set('1'));
    expect(CaseFolding.equalTo(_of('ﬅ')), _set('ﬅﬆ'));
  });

  test('closes a set', () {
    expect(CaseFolding.close(_set('kb1')), _set('kK\u212abB1'));
    final digits = CharSet.range(0x30, 0x39);
    expect(CaseFolding.close(digits), same(digits));
  });

  test('several letters that a set can match', () {
    expect(CaseFolding.several(_set('ßẞ')), ['ss']);
    // Then a set would have to match one or two letters at the same place.
    expect(CaseFolding.several(_set('sß')), isEmpty);
    expect(CaseFolding.several(_set('ab')), isEmpty);
    expect(CaseFolding.startsSeveral, contains(_of('f')));
    expect(CaseFolding.startsSeveral, isNot(contains(_of('k'))));
  });
}
