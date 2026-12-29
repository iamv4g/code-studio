import 'package:dextmate/src/regex/node.dart';
import 'package:dextmate/src/regex/oniguruma_reader.dart';
import 'package:test/test.dart';

import 'find.dart';

// What is expected here is what the wasm of `vscode-oniguruma` does.
void main() {
  test(
    'texts and escapes that stand for a character',
    () => expectMatches(const [
      (r'a\.b', 'a.b', [(0, 3)]),
      (r'a\.b', 'axb', null),
      (r'\n\t\r\f\v\a\e', '\n\t\r\u000c\u000b\u0007\u001b', [(0, 7)]),
      (r'\x41\x{42}\u0043\104\o{105}', 'ABCDE', [(0, 5)]),
      (r'\x{41 42 43}', 'ABC', [(0, 3)]),
      (r'\x{41 42 43 }', 'ABC', [(0, 3)]),
      (r'\cA\C-b\c?\M-\101', '\u0001', null),
      (r'\cA\C-b\c?', '\u0001\u0002\u007f', [(0, 3)]),
      (r'\xE3\x81\x82', 'あ', [(0, 1)]),
      (r'\xc3\251', 'é', [(0, 1)]),
      (r'\x{1f600}', '😀', [(0, 2)]),
      (r'\q\-\é', 'q-é', [(0, 3)]),
      (r'\0', '\u0000', [(0, 1)]),
      (r'\x', '\u0000', null),
      (r'\x4', '\u0004', [(0, 1)]),
      ('{a', '{a', [(0, 2)]),
      ('a{,b', 'a{,b', [(0, 4)]),
      ('a{x}', 'a{x}', [(0, 4)]),
      (r'\c\a', '\u0007', [(0, 1)]),
      (r'\C-\M-a', 'a', null),
      (r'a(?#a comment \) )b', 'ab', [(0, 2)]),
      (r'\18', '\u00018', [(0, 2)]),
      (r'\400', '\u0000', [(0, 1)]),
      (r'\x{d800}', 'a\ud800', [(1, 2)]),
      (r'\x{110000}|a', 'a', [(0, 1)]),
      (r'\x{41 110000}|a', 'a', [(0, 1)]),
      (r'\xff?a', 'a', [(0, 1)]),
    ]),
  );

  test(
    'sets that a letter stands for',
    () => expectMatches(const [
      (r'\w+', '_aé日1-', [(0, 5)]),
      (r'\W+', 'ab -c', [(2, 4)]),
      (r'\d+', 'a12٣b', [(1, 4)]),
      (r'\D', '1a', [(1, 2)]),
      (r'\s+', 'a \t\n\u000b\u0085　b', [(1, 7)]),
      (r'\S+', ' ab ', [(1, 3)]),
      (r'\h+', 'xaF9g', [(1, 4)]),
      (r'\H', 'aFg', [(2, 3)]),
      (r'\N+', 'ab\nc', [(0, 2)]),
      (r'\O+', 'ab\nc', [(0, 4)]),
      ('.+', '\nab\nc', [(1, 3)]),
      ('(?m:.+)', 'ab\nc', [(0, 4)]),
      (r'\R', 'a\r\nb', [(1, 3)]),
      (r'\R', '\n', [(0, 1)]),
      (r'\R', '\u2028', [(0, 1)]),
      (r'\R', '\u0085', [(0, 1)]),
      (r'\R', 'a\rb', [(1, 2)]),
      (r'\p{Lu}\p{^Lu}\P{Lu}\P{^Lu}', 'AbcD', [(0, 4)]),
      (r'\p{alpha}+', '1ab2', [(1, 3)]),
    ]),
  );

  test(
    'options',
    () => expectMatches(const [
      ('(?i)aB', 'Ab', [(0, 2)]),
      ('(?i)aB', 'xB', null),
      ('a(?i)b|c', 'aB', [(0, 2)]),
      ('a(?i)b|c', 'C', null),
      ('(?i:a)b', 'Ab', [(0, 2)]),
      ('(?i:a)b', 'AB', null),
      ('(?i)a(?-i)b', 'Ab', [(0, 2)]),
      ('(?i)a(?-i)b', 'AB', null),
      ('(?x) a b # c\n [ ] c', 'ab c', [(0, 4)]),
      ('(?x: a )  b', 'a  b', [(0, 4)]),
      (r'(?W)\w+', 'aé', [(0, 1)]),
      (r'(?W)\bb', 'éb', [(1, 2)]),
      (r'(?W)\B.', 'éb', [(0, 1)]),
      (r'(?D)\d+', '1٣', [(0, 1)]),
      (r'(?S)\s+', ' 　', [(0, 1)]),
      (r'(?P)\w\d\s', 'é1 a1 ', [(3, 6)]),
      ('(?P)[[:alpha:]]+', 'aé', [(0, 1)]),
      (r'(?P)\p{alpha}+', 'aé', [(0, 1)]),
      (r'(?D)\p{digit}+', '1٣', [(0, 1)]),
      (r'(?S)\p{space}+', ' 　', [(0, 1)]),
      (r'(?W)\p{word}+', 'aé', [(0, 1)]),
      ('(?m)a.b', 'a\nb', [(0, 3)]),
      ('(?mi)A.B', 'a\nb', [(0, 3)]),
      ('(?i-m)A.b', 'a\nb', null),
      ('(?y{g})a', 'a', [(0, 1)]),
    ]),
  );

  test(
    'classes',
    () => expectMatches(const [
      ('[a-c]+', 'xabcd', [(1, 4)]),
      ('[^a-c]+', 'abcde', [(3, 5)]),
      ('[]a]+', 'a]', [(0, 2)]),
      ('[^]a]+', 'a]b', [(2, 3)]),
      ('[a-]+', '-a-', [(0, 3)]),
      ('[-a]+', '-a-', [(0, 3)]),
      (r'[a\-c]+', 'b-ac', [(1, 4)]),
      ('[+--]+', '+,-.', [(0, 3)]),
      ('[a-c-e]+', 'd-ce', [(1, 4)]),
      (r'[a\]]+', 'a]', [(0, 2)]),
      ('[[a-c]&&[^b]]+', 'bca', [(1, 3)]),
      ('[a-f&&b-g&&^c]+', 'abcd', [(2, 3)]),
      ('[a-c[x-z]]+', '-ayb-', [(1, 4)]),
      ('[[:digit:]a]+', '1a2b', [(0, 3)]),
      ('[[:^digit:]]+', '1ab2', [(1, 3)]),
      ('[[:foo]]+', ':fo[', [(0, 3)]),
      ('[:alpha:]+', ':alph1', [(0, 5)]),
      (r'[\w&&[^\d]]+', '1ab2', [(1, 3)]),
      (r'[\n\x41-\x43]+', 'B\nAD', [(0, 3)]),
      (r'[\x{41-43 61}]+', 'BCaD', [(0, 3)]),
      (r'[\d\s-]+', '1 -a', [(0, 3)]),
      ('[a&&]', 'a', null),
      ('[a&]+', '&a', [(0, 2)]),
      (r'[\p{Lu}\P{L}]+', 'a1Ab', [(1, 3)]),
      (r'[\b]', '\u0008', [(0, 1)]),
      (r'[\b]', 'b', null),
      ('(?i)[a-c]+', 'xABcd', [(1, 4)]),
      ('(?i)[^a-c]+', 'ABcd', [(3, 4)]),
      ('(?i)[ß]', 'ss', [(0, 2)]),
      ('(?i)[ß]', 'SS', [(0, 2)]),
      ('(?i)[ß]', 'ẞ', [(0, 1)]),
      ('(?i)[ß]', 's', null),
      ('(?i)[^ß]+', 'ßẞs', [(2, 3)]),
      ('(?x)[ a]+', 'b a', [(1, 3)]),
      ('[é-ü]+', 'éöa', [(0, 2)]),
      ('[日月]+', 'a日月', [(1, 3)]),
      ('[a-c&&[b-d]&&[^c]]+', 'abc', [(1, 2)]),
      (r'[^\d\D]', 'a', null),
      (r'[\x{10fffe}-\x{1fffff}]', 'a􏿿', [(1, 3)]),
      (r'[\x{10fffe}-\x{ffffffff}]', 'a􏿿', [(1, 3)]),
      (r'[\x{110000}a]+', 'ba', [(1, 2)]),
      (r'[a\x{110000}-\x{110001}]+', 'ba', [(1, 2)]),
    ]),
  );

  test(
    'what Oniguruma reads in a way of its own',
    () => expectMatches(const [
      (r'(?:(a\g<1>)){0}a', 'a', [(0, 1), null]),
      ('[[:a:b:]]', 'b]', [(0, 2)]),
      ('(?:ab){1}*', 'abab', [(0, 2)]),
      ('(?:ab){1}?c', 'ac', [(0, 2)]),
      ('(?:ab){1}{1}*', 'abbb', [(0, 4)]),
      ('(ab){1}*', 'abab', [(0, 4), (2, 4)]),
      (r'\99999999999', '99999999999', [(0, 11)]),
      (r'\12345678901', 'S45678901', [(0, 9)]),
      (r'\1234567890', 'S4567890', [(0, 8)]),
      (r'\800', '800', [(0, 3)]),
      ('[a-[b]]+', 'ab-', [(1, 2)]),
      ('[a-[b]c]+', 'abc-', [(1, 3)]),
      ('[xa-[b]]+', 'xab-', [(0, 1)]),
      ('[a-[b]-c]+', 'abc-', [(1, 4)]),
      ('[!-[b]]+', '!"#-b', [(4, 5)]),
      (r'\o{}', 'o{}', [(0, 3)]),
      (r'\o{z}', 'o{z}', [(0, 4)]),
      (r'[\o{z}]', 'o', [(0, 1)]),
      (r'[\377]', 'a', null),
      (r'(?P)\p{al-pha}', 'é', null),
      (r'(?P)\p{Al pha}', 'é', null),
      (r'(?S)\p{sp_ace}', '　', null),
      (r'(?W)\p{WORD}', 'é', null),
      (r'[\x{41-41 }]', 'A', [(0, 1)]),
      (r'[\x{41-43 45}]+', 'ABCDE', [(0, 3)]),
      ('[[:abcdefghijabcdefghija:]]', 'a:]', [(1, 3)]),
      ('a{,3}b', 'aab', [(0, 3)]),
      (r'(?:\nss){1}?', 'k', [(0, 0)]),
      (r'(?:a\-b){1}*', 'a-bbb', [(0, 5)]),
      (r'(?:a\x41){1}?c', 'ac', [(1, 2)]),
      (r'(?:a\é){1}?c', 'ac', [(0, 2)]),
      ('(?i:ab){1}?c', 'ac', [(1, 2)]),
      ('(?:(?i)ab){1}?c', 'ac', [(1, 2)]),
      ('(?:(?:ab)){1}?c', 'ac', [(0, 2)]),
      ('(?:(?:ab)c){1}?d', 'abd', [(2, 3)]),
      ('(?:(?:ab)c){1}?', 'x', [(0, 0)]),
      ('(?:a(?#x)b){1}?c', 'ac', [(0, 2)]),
      ('(?x)(?:a b){1}?c', 'ac', [(0, 2)]),
      ('(?:a){1}?c', 'c', [(0, 1)]),
      ('(?:a|b){1}?c', 'c', [(0, 1)]),
      ('(?:ab{1}){1}?c', 'c', null),
      ('(?:ab{1}){1}?c', 'ac', [(0, 2)]),
      (r'(?:a\.){1}?c', 'ac', [(0, 2)]),
      ('(?:aé日){1}*', 'aé日日', [(0, 4)]),
      ('(?i)(?:ab){1}?c', 'ac', [(0, 2)]),
      ('(?:a{1}b){1}?c', 'ac', [(1, 2)]),
      (r'(?:a\tb){1}?', 'x', [(0, 0)]),
      ('(?:){1}*a', 'a', [(0, 1)]),
      ('(?:(?:ab){1}){1}?c', 'ac', [(0, 2)]),
      ('(?:ab]){1}?c', 'abc', [(0, 3)]),
      ('(?:a{b){1}?c', 'a{c', [(0, 3)]),
      ('(?:ab{1}*){1}?c', 'ac', [(0, 2)]),
      ('(?:ab{1}){1}{1}?c', 'ac', [(0, 2)]),
      ('(?-i:ab){1}?c', 'ac', [(1, 2)]),
      ('(?m:ab){1}?c', 'ac', [(1, 2)]),
      ('(?(a)(?:(?=b)){1}c)', 'aac', [(2, 2)]),
      ('(?(a)(?:(?=b))?{1}?c)', 'aac', [(1, 3)]),
      ('(?(a)(?:(?=b))??c)', 'aac', [(1, 3)]),
      ('(?(a)(?:ab){1}?c)', 'aac', [(0, 3)]),
      ('(?(a)(?:ab){1}*c)', 'aac', [(0, 3)]),
      ('(?(a)(?:(?i:(?=b))){1}?c)', 'aac', [(1, 3)]),
      ('(?(a)(?i:(?=b)){1}?c)', 'aac', [(1, 3)]),
      ('(?:(?i:(?=b))){1}?', 'aac', [(0, 0)]),
      ('(?:(?i)(?=b)){1}?', 'aac', [(0, 0)]),
      ('(?i:(?=b)){1}?', 'aac', [(0, 0)]),
      ('(?i:(?=b))?', 'aac', [(0, 0)]),
      ('(?:(?i:(?=b)))?', 'aac', [(0, 0)]),
      ('(?i:^|a){1}?', 'aac', [(0, 0)]),
      ('((?=b)){1}?', 'aac', [(0, 0), null]),
      ('(?>(?=b)){1}?', 'aac', [(0, 0)]),
      ('(?~|(?:^){1}|a)', 'aac', [(1, 2)]),
    ]),
  );

  test('a class with only bytes that are no characters is empty', () {
    final GroupNode(:body) = readOniguruma(r'[\x80-\xff]').root as GroupNode;
    expect('${(body as SetNode).set}', '');
  });

  test(
    'bytes that begin no character',
    () => expectMatches(const [
      (r'[\x80-\xff]', 'é', null),
      (r'[\x80-\xff]', 'a', null),
      (r'[a\x80-\xff]+', 'aé', [(0, 1)]),
      (r'[a-\xff]+', '`az~é', [(1, 4)]),
      (r'[^\x80-\xff]+', 'éaé', [(1, 2)]),
      (r'[^é\x80-\xff]+', 'éa日', [(1, 3)]),
      (r'(?i)[^a\x80-\xff]+', 'éAb', [(2, 3)]),
      (r'[\x80a]+', 'aa', [(0, 2)]),
      (r'[^\x80a]+', 'aéb', [(1, 3)]),
      (r'[\x80-\x{e9}]+', 'éa', [(0, 1)]),
      (r'[^\x80-\xbf]+', 'éa', [(0, 2)]),
      (r'[^\xfe-\xff]+', 'éa', [(0, 2)]),
      (r'a\xfe|b', 'ab', [(1, 2)]),
    ]),
  );

  test(
    'repeats',
    () => expectMatches(const [
      ('a*', 'aab', [(0, 2)]),
      ('a*', 'b', [(0, 0)]),
      ('a+', 'baab', [(1, 3)]),
      ('a?', 'aa', [(0, 1)]),
      ('a{2}', 'aaa', [(0, 2)]),
      ('a{2}', 'a', null),
      ('a{2,}', 'aaa', [(0, 3)]),
      ('a{2,}', 'a', null),
      ('a{,2}', 'aaa', [(0, 2)]),
      ('a{1,2}', 'aaa', [(0, 2)]),
      ('a{2,1}a', 'aa', null),
      ('a{2,1}a', 'aaa', [(0, 3)]),
      ('a{3,1}?', 'aaa', [(0, 3)]),
      ('a*?b', 'aab', [(0, 3)]),
      ('a+?', 'aa', [(0, 1)]),
      ('a??', 'a', [(0, 0)]),
      ('a{1,2}?', 'aa', [(0, 1)]),
      ('a{2}?', 'aaa', [(0, 2)]),
      ('a{2}?', 'a', [(0, 0)]),
      ('a{2}+', 'aaaaa', [(0, 4)]),
      ('a{1,2}+a', 'aa', [(0, 2)]),
      ('a*+a', 'aa', null),
      ('a++b', 'aab', [(0, 3)]),
      ('a?+a', 'a', null),
      ('ab*', 'abb', [(0, 3)]),
      ('ab{2}c', 'abbc', [(0, 4)]),
      ('😀{2}', '😀😀', [(0, 4)]),
      ('(?:a?)?b', 'ab', [(0, 2)]),
      ('(?:a?)*b', 'aab', [(0, 3)]),
      ('(?:a?)+b', 'aab', [(0, 3)]),
      ('(?:a?)+b', 'b', [(0, 1)]),
      ('(?:a?)??b', 'ab', [(0, 2)]),
      ('(?:a?)*?b', 'aab', [(0, 3)]),
      ('(?:a*)?b', 'aab', [(0, 3)]),
      ('(?:a*)+b', 'aab', [(0, 3)]),
      ('(?:a*)??b', 'aab', [(0, 3)]),
      ('(?:a+)?b', 'aab', [(0, 3)]),
      ('(?:a+)*b', 'aab', [(0, 3)]),
      ('(?:a+)??b', 'aab', [(0, 3)]),
      ('(?:a+)*?b', 'aab', [(0, 3)]),
      ('(?:a??)?b', 'ab', [(0, 2)]),
      ('(?:a??)*', 'aa', [(0, 0)]),
      ('(?:a??)+', 'aa', [(0, 0)]),
      ('(?:a??)*?b', 'ab', [(0, 2)]),
      ('(?:a*?)?', 'aa', [(0, 0)]),
      ('(?:a*?)*', 'aa', [(0, 0)]),
      ('(?:a+?)?', 'aa', [(0, 1)]),
      ('(?:a+?)*', 'aa', [(0, 2)]),
      ('(?:a+?)+?', 'aa', [(0, 1)]),
      ('(?:a+?)??b', 'aab', [(0, 3)]),
      ('(?:a{2}){3}', 'aaaaaaa', [(0, 6)]),
      ('(?:a+){2}', 'aaa', [(0, 3)]),
      ('(?:a+){2}', 'a', null),
      ('(?:a+){0,3}b', 'aab', [(0, 3)]),
      ('(?:a*){2,3}b', 'aab', [(0, 3)]),
      ('(?:ab){2,3}', 'abababab', [(0, 6)]),
      ('(?:ab){2,3}', 'ab', null),
      ('(?:a{1}){1}', 'aa', [(0, 1)]),
    ]),
  );

  test(
    'groups and references',
    () => expectMatches(const [
      ('(a)(b)?', 'ab', [(0, 2), (0, 1), (1, 2)]),
      ('(a)(b)?', 'a', [(0, 1), (0, 1), null]),
      ('(?<x>a)(b)', 'ab', [(0, 2), (0, 1), (1, 2)]),
      ('(?\'x\'a)b', 'ab', [(0, 2), (0, 1)]),
      ('(?:a|b)c', 'bc', [(0, 2)]),
      (r'(a|b)\1', 'abb', [(1, 3), (1, 2)]),
      (r'(a|b)\1', 'ab', null),
      (r'(?<x>a|b)\k<x>', 'abb', [(1, 3), (1, 2)]),
      ('(?<x>a|b)\\k\'x\'', 'abb', [(1, 3), (1, 2)]),
      (r'(a)(b)\k<-1>', 'abab', null),
      (r'(a)(b)\k<-1>', 'abb', [(0, 3), (0, 1), (1, 2)]),
      (r'(a)(b)\k<2>', 'abb', [(0, 3), (0, 1), (1, 2)]),
      (r'(?i)(a)\1', 'aA', [(0, 2), (0, 1)]),
      (r'(?<x>a)|(?<x>b)\k<x>', 'bb', [(0, 2), null, (0, 1)]),
      (r'(?<x>a)|(?<x>b)\k<x>', 'a', [(0, 1), (0, 1), null]),
      (r'(a)|b\1', 'b', null),
      (r'(a)|b\1', 'ba', [(1, 2), (1, 2)]),
      (
        r'(a)(b)(c)(d)(e)(f)(g)(h)(i)(j)\10',
        'abcdefghijj',
        [
          (0, 11),
          (0, 1),
          (1, 2),
          (2, 3),
          (3, 4),
          (4, 5),
          (5, 6),
          (6, 7),
          (7, 8),
          (8, 9),
          (9, 10),
        ],
      ),
      (r'(a|b)\g<1>', 'ab', [(0, 2), (1, 2)]),
      (r'(?<x>a|b)\g<x>', 'ab', [(0, 2), (1, 2)]),
      (r'(a)(b)\g<-2>', 'aba', [(0, 3), (2, 3), (1, 2)]),
      (r'\g<+1>(a|b)', 'ab', [(0, 2), (1, 2)]),
      (r'\((?:[^()]|\g<0>)*\)', 'a(b(c)d)e', [(1, 8)]),
      ('(?<a-b>x)', 'x', [(0, 1), (0, 1)]),
      ('(a)?(?(1)b|c)', 'ab', [(0, 2), (0, 1)]),
      ('(a)?(?(1)b|c)', 'c', [(0, 1), null]),
      ('(a)?(?(1)b|c)', 'b', null),
      ('(?<x>a)?(?(<x>)b|c)', 'ab', [(0, 2), (0, 1)]),
      ('(?<x>a)?(?(<x>)b|c)', 'c', [(0, 1), null]),
      ('(a)?(?(1)b)', 'ab', [(0, 2), (0, 1)]),
      ('(a)?(?(1)b)', 'x', [(0, 0), null]),
      ('(?(a)b|c)', 'ab', [(0, 2)]),
      ('(?(a)b|c)', 'c', [(0, 1)]),
      ('(?(a)b|c)', 'b', null),
      ('(?(a)b)', 'ab', [(0, 2)]),
      ('(?(a)b)', 'b', [(0, 0)]),
      ('(?(a)|b)c', 'ac', [(0, 2)]),
      ('(?(a)|b)c', 'bc', [(0, 2)]),
      ('(?(a)|b)c', 'c', null),
      ('(a)(?(1)b|c|d)', 'ab', [(0, 2), (0, 1)]),
      ('(a)(?(1)b|c|d)', 'ad', null),
      ('(a)?(?(-1)b|c)', 'ab', [(0, 2), (0, 1)]),
      ('(a)?(?(-1)b|c)', 'c', [(0, 1), null]),
      ('(?<x>a)?(?(\'x\')b|c)', 'c', [(0, 1), null]),
      (r'(b|a\1)+', 'bab', [(0, 1), (0, 1)]),
      ('(b|a(?(1)b|c))+', 'bac', [(0, 3), (1, 3)]),
      ('(?>a+)b', 'aab', [(0, 3)]),
      ('(?>a|ab)c', 'abc', null),
      ('(?>a|ab)c', 'ac', [(0, 2)]),
      ('a(?=b)', 'ab', [(0, 1)]),
      ('a(?=b)', 'ac', null),
      ('a(?!b)', 'ab', null),
      ('a(?!b)', 'ac', [(0, 1)]),
      ('(?<=a)b', 'ab', [(1, 2)]),
      ('(?<=a)b', 'b', null),
      ('(?<!a)b', 'ab', null),
      ('(?<!a)b', 'b', [(0, 1)]),
      ('(?~ab)', 'xxabab', [(0, 2)]),
      ('(?~|ab)[a-c]+', 'bcab', [(0, 2)]),
      (r'(?~|ab)\O*(?~|)\O*', 'xxabyy', [(0, 6)]),
      ('(?~|ab|[a-x]*)', 'xxab', [(0, 2)]),
    ]),
  );

  test(
    'assertions',
    () => expectMatches(const [
      ('^b', 'a\nb', [(2, 3)]),
      ('^b', 'ab', null),
      ('^b', 'b', [(0, 1)]),
      ('^', '', [(0, 0)]),
      (r'a$', 'a\nb', [(0, 1)]),
      (r'a$', 'ab', null),
      (r'a$', 'ba', [(1, 2)]),
      (r'\Ab', 'a\nb', null),
      (r'\Ab', 'ba', [(0, 1)]),
      (r'a\z', 'a\n', null),
      (r'a\z', 'ba', [(1, 2)]),
      (r'a\Z', 'a\n', [(0, 1)]),
      (r'a\Z', 'a\n\n', null),
      (r'a\Z', 'ba', [(1, 2)]),
      (r'a\Z', 'a\nb', null),
      (r'\bb', 'ab b', [(3, 4)]),
      (r'\Bb', 'b ab', [(3, 4)]),
      (r'a\Kb', 'ab', [(1, 2)]),
      (r'\Ga', 'ba', null),
      (r'\Ga', 'ab', [(0, 1)]),
    ]),
  );

  const invalid = [
    '(',
    '(a',
    ')',
    'a)',
    '[',
    '[]',
    '[a',
    '[]a',
    '[^]',
    '[b-a]',
    r'[a-\d]',
    r'[\d-a]',
    '[[:foo:]]',
    '[[:alpha]',
    r'\',
    '*',
    '+a',
    '?',
    '{2}',
    'a|*',
    '(?',
    '(?a)',
    '(?)',
    '(?i',
    '(?-',
    '(?i-',
    '(?<',
    '(?<>a)',
    '(?<1>a)',
    '(?<-a>b)',
    '(?<a',
    '(?\'a>b)',
    '(?(1)a)',
    '(?(',
    '(?(a',
    '(?(1)',
    '(a)(?(2)b)',
    '(?(<x>)a)',
    '(?(a))',
    r'\1',
    r'(a)\2',
    r'\k<x>',
    r'\k<a!>(?<a>b)',
    r'\k<>',
    r'\k<1',
    r'\k<0>',
    r'\k<-0>(a)',
    r'(a)\k<-2>',
    r'\g<x>',
    r'\g<2>(a)',
    r'\g<>',
    r'\g<!>',
    r'(?<a>b)(?<a>c)\g<a>',
    r'(a\g<1>)',
    r'(\g<1>|a)',
    r'\g<0>a',
    r'(?<a>\g<b>)(?<b>\g<a>)',
    '^*',
    '(?:^)*',
    '(?<!(?!a))',
    r'\b+',
    '(?=a)*',
    '(?<=a)?',
    r'\K*',
    '(?:a|^)*',
    'a{100001}',
    'a{99999999999}',
    r'\x{200000}',
    r'[\x{200000}]',
    r'\u12',
    r'\x{41 42',
    r'\x{41-42}',
    r'\x{41,42}',
    r'\x{123456789}',
    r'\8',
    r'\x81',
    r'\xE3\x81',
    r'\xE3\x41\x41',
    r'\C',
    r'\Ca',
    r'\c',
    r'\C-',
    r'\M',
    r'\Ma',
    r'\M-',
    r'\c\',
    r'\p{foo}',
    r'\p{',
    r'\P{^',
    r'[\x{41-}]',
    '(?#a',
    '(?<=a(?=b))',
    '(?<!(a))',
    '(?<!(?<x>a))',
    r'(?<=a\z)',
    r'(?<=a\Z)',
    '(?<=(?!a))',
    '(?<=(?~|a))',
    '(?~',
    '(?~|',
    '(?~|a',
    '(?y{x})',
    '(?>a',
    '(?<=a',
    '(?<!a',
    r'[a-\p{L}]',
  ];

  test('what is not valid', () {
    for (final pattern in invalid) {
      expect(
        () => readOniguruma(pattern),
        throwsFormatException,
        reason: pattern,
      );
    }
  });

  test('what is valid', () {
    for (final pattern in const [
      '',
      '|',
      'a||b',
      '()',
      '(?:)',
      '(?i)',
      '(?i:)',
      r'[a-\x{62 63}]',
      '(?:(?i:^))*',
      '(?i:^)*',
      '(?~(?:^)*)',
      r'(?<a>b)\k<a>',
      '(?<a!>b)',
      r'(a\g<1>?b)',
      r'(?<a>a|b\g<a>c)',
      '[a-c&&]',
      '[[a]]',
      '(?<=(a))',
      '(?<=a|bc)',
      '(?<=a+)',
      '(?<!(?:a))',
      '(?<=(?<=a))',
      '(?<=^)',
      r'\p{Uppercase_Letter}',
      r'[\x{41-42}]',
      r'\Q',
      'a{100000}',
      r'(?<=\b)',
      '(?~|)',
      'a**',
      'a{2}{3}',
      r'\xE3\x81\x82*',
      r'(?:\k<1>|(a))',
      r'(?i)[\w&&ß]',
      r'[\]]',
      '(?<ab>)',
      '(?<日>a)',
    ]) {
      expect(() => readOniguruma(pattern), returnsNormally, reason: pattern);
    }
  });

  test('says what no grammar needs and it does not support', () {
    for (final pattern in const [
      ...[r'\X', r'\y', r'\Y', '(?C)a', '(?I)a', '(?L)a', '(*FAIL)', '(?{a})'],
      ...[r'(a)\k<1+0>', r'(?<a>b)\k<a-1>', '(?(*FAIL)a)', '(?(?{a})b)'],
    ]) {
      expect(
        () => readOniguruma(pattern),
        throwsA(
          isFormatException.having(
            (error) => error.message,
            'message',
            endsWith('not supported'),
          ),
        ),
        reason: pattern,
      );
    }
  });

  test('the error has the expression', () {
    expect(
      () => readOniguruma('a('),
      throwsA(isFormatException.having((e) => e.source, 'source', 'a(')),
    );
  });

  test('groups within each other', () {
    String nested(int depth) => '${'(?:' * depth}a${')' * depth}';
    expect(match(nested(249), 'ba'), 'a');
    expect(() => readOniguruma(nested(250)), throwsFormatException);
    expect(
      () => readOniguruma('${'[' * 250}a${']' * 250}'),
      throwsFormatException,
    );
  });

  test('names of groups', () {
    final tree = readOniguruma('(?<a>x)(y)(?<b>z)(?<a>w)');
    expect(tree.names, {
      'a': [1, 4],
      'b': [3],
    });
    expect(tree.groups, hasLength(5));
  });

  test('comments, and white space with the option x', () {
    for (final (pattern, text) in const [
      ('(?#)a', 'a'),
      (r'(?#\))a', 'a'),
      ('(?x)a b', 'ab'),
      ('(?x)a\tb', 'ab'),
      ('(?x)a\nb', 'ab'),
      ('(?x)a\rb', 'ab'),
      ('(?x)a\fb', 'ab'),
      ('(?x)a\vb', 'a\vb'),
      ('(?x)a\x0eb', 'a\x0eb'),
    ]) {
      expect(match(pattern, text), text, reason: pattern);
    }
  });

  test('line breaks', () {
    const breaks = '\n\v\f\r\x85\u2028\u2029';
    for (final unit in breaks.codeUnits) {
      expect(match(r'\R', String.fromCharCode(unit)), hasLength(1));
    }
    expect(match(r'\R', '\x09\x0e\x84\x86\u2027\u202a'), isNull);
  });

  test('the ends of Unicode and of ASCII', () {
    expect(match(r'\x{10ffff}', '\u{10ffff}'), '\u{10ffff}');
    expect(match(r'\x{110000}', '\u{10ffff}'), isNull);
    expect(match(r'[^\x80-\xff]', '\x00'), '\x00');
    expect(match(r'[^\x80-\xff]', '\x80'), isNull);
    expect(match('(?P)[[:cntrl:]]', '\x00'), '\x00');
    expect(match('(?P)[[:cntrl:]]', '\x85'), isNull);
  });

  test('characters by their bytes', () {
    for (final (bytes, text) in const [
      (r'\x7f', '\x7f'),
      (r'\xc2\x80', '\x80'),
      (r'\xdf\xbf', '\u07ff'),
      (r'\xe0\xa0\x80', '\u0800'),
      (r'\xef\xbf\xbd', '\ufffd'),
      (r'\xf0\x90\x80\x80', '\u{10000}'),
      (r'\xf3\xa0\x84\x80', '\u{e0100}'),
      (r'\xf4\x8f\xbf\xbf', '\u{10ffff}'),
      (r'\177', '\x7f'),
      (r'\303\251', 'é'),
    ]) {
      expect(match(bytes, text), text, reason: bytes);
      expect(match('[$bytes]', text), text, reason: '[$bytes]');
    }
    expect(match(r'[\7]', '\x07'), '\x07');
    expect(match(r'\xg', '\x00g'), '\x00g');
    for (final pattern in const [
      ...[r'\xc0', r'[\xc0]', r'\xc1\x80', r'\xf5\x80\x80\x80', r'\xc2\xc0'],
      ...[r'\x80', r'\xbf', r'\xc2', r'\xc2a', r'\xe2\x80'],
    ]) {
      expect(
        () => readOniguruma(pattern),
        throwsFormatException,
        reason: pattern,
      );
    }
    for (final pattern in const [r'[\x80]', r'[\xbf]', r'[\xfe]', r'\xff']) {
      expect(match(pattern, '\x80\xbf\xfeÿ'), isNull, reason: pattern);
    }
  });

  test('characters by their numbers', () {
    for (final (pattern, text) in const [
      (r'\x3:', '\x03:'),
      (r'\x4@', '\x04@'),
      (r'\x4A', 'J'),
      (r'\x4a', 'J'),
      (r'\x4F', 'O'),
      (r'\x4f', 'O'),
      (r'\x4G', '\x04G'),
      (r'\x4g', '\x04g'),
      (r'\x4`', '\x04`'),
      (r'\u', 'u'),
      (r'\u004a1', 'J1'),
      (r'\o{17}', '\x0f'),
      (r'\x{00000041}', 'A'),
      (r'\o{00000000101}', 'A'),
      ('\\x{41\n42}', 'AB'),
      (r'\x{41 42 }', 'AB'),
      (r'[\x{41-42 }]', 'B'),
      (r'\M-a', '\xe1'),
      (r'\M-b', '\xe2'),
    ]) {
      expect(match(pattern, text), text, reason: pattern);
    }
    for (final (pattern, message) in const [
      (r'\ua', 'invalid code point value'),
      (r'\o{19}', 'too long wide-char value'),
      (r'\o{1a}', 'invalid code point value'),
      (r'\x{000000041}', 'too long wide-char value'),
      (r'\o{000000000101}', 'too long wide-char value'),
      ('\\x{41\v42}', 'invalid code point value'),
      (r'\x{41 }', 'invalid code point value'),
      (r'\x{41g}', 'invalid code point value'),
      (r'\x{140000}', 'invalid code point value'),
      (r'[\x{200000}]', 'invalid code point value'),
    ]) {
      expect(() => readOniguruma(pattern), _fails(message), reason: pattern);
    }
    // They are valid, and no text has them.
    readOniguruma(r'\x{13ffff}');
    readOniguruma(r'[\x{1fffff}]');
  });

  test('classes', () {
    for (final (pattern, inside, outside) in [
      ('[!-&b]', '!#&b', "'a"),
      ('[!-&&!]', '!', '#&-'),
      ('[]a]', ']a', '['),
      ('[^a&&a]', 'bé', 'a'),
      ('[a-[b]]', 'b', 'a-'),
      (r'[\x00-\xff]', '\x00\x7f', '\x80ÿ'),
      (r'[\x{80}-\xff]', '\x80ÿ', '\x7fĀ'),
      (r'[^\x80-\xff\x{80}]', 'aé', '\x80'),
      (r'[^\x80-\xff&&a]', 'abé', ''),
      (r'[^\x80-\xfe]', 'a', 'é'),
      (r'[^\xbf-\xff]', 'a', 'é'),
      (r'[^\x80-\xbf]', 'aé', ''),
      (r'[^\xfe-\xff]', 'aé', ''),
      (r'[^a-\xff]', 'A', 'aé'),
      (r'[\x{10ffff}]', '\u{10ffff}', '\u{10fffe}'),
      (r'[a-\x{110000}]', 'a\u{10ffff}', 'A'),
      ('${'[' * 249}a${']' * 249}', 'a', 'b['),
    ]) {
      for (final rune in inside.runes) {
        final one = String.fromCharCode(rune);
        expect(match(pattern, one), one, reason: '$pattern in $one');
      }
      expect(match(pattern, outside), isNull, reason: '$pattern in $outside');
    }
  });

  test('what looks like the name of a set in a class', () {
    expect(match('[[:]]', ':'), ':');
    expect(match('[[:]:]]', ':]'), ':]');
    expect(match('[[:${'b' * 21}:]]', 'b]'), 'b]');
    for (final (pattern, message) in [
      ('[[:${'b' * 20}:]]', 'invalid POSIX bracket type'),
      ('[[:alpha', 'premature end of char-class'),
      ('[[:alpha:]', 'premature end of char-class'),
      ('[]', 'empty char-class'),
      ('[]a', 'empty char-class'),
    ]) {
      expect(() => readOniguruma(pattern), _fails(message), reason: pattern);
    }
  });

  test('numbers of groups', () {
    expect(match(r'(a)\k<00000000000000000000001>', 'aa'), 'aa');
    expect(match('${'()' * 9}\\10', '\x08'), '\x08');
    expect(match('${'()' * 10}\\10', '\x08'), '');
    expect(readOniguruma('()' * 32767).groups, hasLength(32768));
    expect(readOniguruma('a').groups.single.index, 0);
    for (final (pattern, message) in [
      ('()' * 32768, 'too many captures'),
      (r'\9', 'invalid backref number/name'),
      ('${'()' * 9}\\k<10>', 'invalid backref number/name'),
      (r'\k<2147483647>', 'invalid backref number/name'),
      (r'\k<2147483648>', 'too big number'),
      (r'(a)\g<1+1>', 'undefined name <1+1> reference'),
      ('(?(+1)a|b)', 'invalid backref number/name'),
      ('(?(a', 'end pattern in group'),
      ('(?(ab', 'end pattern with unmatched parenthesis'),
      (r'\p{', 'invalid character property name {}'),
    ]) {
      expect(() => readOniguruma(pattern), _fails(message));
    }
  });

  test('a look in the first group of a condition cannot be repeated', () {
    expect(
      () => readOniguruma('(?(a)(?=b)*b|c)'),
      _fails('target of repeat operator is invalid'),
    );
    expect(match('(?(a)(?:(?=b))*b|c)', 'ab'), 'ab');
  });

  group('a repeat', () {
    test('of a repeat is one, where that is the same', () {
      const kinds = ['?', '*', '+', '??', '*?', '+?'];
      const expected = {
        '?': ['x?', 'x*', 'x*', 'x??', 'x*?', 'x?+?'],
        '*': ['x*', 'x*', 'x*', 'x+??', 'x+??', 'x*'],
        '+': ['x*', 'x*', 'x+', 'x+??', 'x+??', 'x+'],
        '??': ['x??', 'x*?', 'x*?', 'x??', 'x*?', 'x*?'],
        '*?': ['x*?', 'x*?', 'x*?', 'x*?', 'x*?', 'x*?'],
        '+?': ['x+??', 'x*', 'x+', 'x*?', 'x*?', 'x+?'],
      };
      for (final inner in kinds) {
        expect(
          [for (final outer in kinds) _shapeOf('(?:x$inner)$outer')],
          expected[inner],
          reason: inner,
        );
      }
    });

    test('of a number of times', () {
      for (final (pattern, shape) in const [
        ('x*', 'x*'),
        ('(?:x{2}){3}', 'x{6}'),
        ('(?:x{2}){3,4}', 'x{2}{3,4}'),
        ('(?:x{2,3}){4}', 'x{2,3}{4}'),
        ('(?:x+){2,5}', 'x+{2}'),
        ('(?:x+){2,5}?', 'x+{2,5}?'),
        ('(?:x+){2,}', 'x+{2,}'),
        ('(?:x*){0,5}', 'x*?'),
        ('(?:x*){0}', 'x*{0}'),
        ('(?:x+){1,5}', 'x+{1}'),
        ('(?:x?){2,5}', 'x?{2,5}'),
        ('(?:x{1}){1}', 'x'),
      ]) {
        expect(_shapeOf(pattern), shape, reason: pattern);
      }
    });

    test('has so many times at most', () {
      readOniguruma('x{46340}{46340}');
      expect(
        () => readOniguruma('x{32768}{65536}'),
        _fails('too big number for repeat range'),
      );
    });

    test('has so many within each other at most', () {
      readOniguruma('x${'{1,2}' * 251}');
      expect(
        () => readOniguruma('x${'{1,2}' * 252}'),
        _fails('parse depth limit over'),
      );
    });
  });
}

Matcher _fails(String message) =>
    throwsA(isFormatException.having((e) => e.message, 'message', message));

/// How the repeats of [pattern] stand within each other, the inner ones first.
/// One that is lazy has a `?` more.
String _shapeOf(String pattern) {
  String shape(Node node) => switch (node) {
    TextNode(codePoints: [final one]) => String.fromCharCode(one),
    RepeatNode(:final body, :final min, :final max, :final isLazy) => [
      shape(body),
      switch ((min, max)) {
        (0, 1) => '?',
        (0, null) => '*',
        (1, null) => '+',
        (_, null) => '{$min,}',
        _ when min == max => '{$min}',
        _ => '{$min,$max}',
      },
      if (isLazy) '?',
    ].join(),
    _ => fail('Not a repeat: $node'),
  };
  return shape(readOniguruma(pattern).groups.first.body);
}
