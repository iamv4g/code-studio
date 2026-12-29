import 'package:test/test.dart';

import 'find.dart';
import 'listing.dart';

// A program that is longer than it has to be matches the same. That the compiler
// takes the short ways is therefore seen in the programs only.
void main() {
  _expectPrograms('texts and repeats of one set', const {
    '(?i)12': '''
1 text "12"
2 accept''',
    r'(?i)(a)\1ß': '''
1 save start 1
2 textIgnoringCase "a"
3 save end 1
4 backreference 1 [1]
5 textIgnoringCase "ss"
6 accept''',
    'a*b': '''
1 runPossessive [a] 0 -1
2 char b
3 accept''',
    'a*[ab]': '''
1 run [a] 0 -1 [a-b]
2 runBack [a-b]
3 set [a-b]
4 accept''',
    '[ab]{2,3}?c': '''
1 set [a-b]
2 set [a-b]
3 forkByNext @5 @4 [c] [a-b]
4 set [a-b]
5 char c
6 accept''',
    '[ab]{2,}?c': '''
1 runLazy [a-b] 2 [c]
2 runLazyMore [a-b] [c]
3 char c
4 accept''',
  });

  _expectPrograms('repeats', const {
    '(?:ab)+c': '''
1 text "ab"
2 forkByNext @1 @3 [a] [c]
3 char c
4 accept''',
    '(?:ab){1,3}?c': '''
1 text "ab"
2 forkByNext @6 @3 [c] [a]
3 text "ab"
4 forkByNext @6 @5 [c] [a]
5 text "ab"
6 char c
7 accept''',
    '(?:a?){2,}b': '''
1 countStart r0
2 countLoop r0 2 -1 @9 0
3 countMore r0
4 emptyStart r1 []
5 run [a] 0 1 *
6 runBack *
7 emptyEnd r1 @9 []
8 jump @2
9 char b
10 accept
2 registers''',
    '(?:a?){2}b': '''
1 countStart r0
2 countLoop r0 2 2 @9 0
3 countMore r0
4 emptyStart r1 []
5 run [a] 0 1 *
6 runBack *
7 emptyEnd r1 @9 []
8 jump @2
9 char b
10 accept
2 registers''',
    '(?:ab|c){70,}': '''
1 countStart r0
2 countLoop r0 70 -1 @9 0
3 countMore r0
4 forkByNext @5 @7 [a] [c]
5 text "ab"
6 jump @8
7 char c
8 jump @2
9 accept
1 registers''',
    r'(?:(a)?(b)?)*\1': '''
1 forkByNext @2 @13 * *
2 emptyStart r0 [1]
3 forkByNext @4 @7 [a] *
4 save start 1
5 char a
6 save end 1
7 forkByNext @8 @11 [b] *
8 save start 2
9 char b
10 save end 2
11 emptyEnd r0 @13 [1]
12 forkByNext @2 @13 * *
13 backreference 0 [1]
14 accept
3 registers''',
    '(?:(a)?(?(1)b|))*': '''
1 forkByNext @2 @12 * *
2 emptyStart r0 [1]
3 forkByNext @4 @7 [a] *
4 save start 1
5 char a
6 save end 1
7 groupCheck 1 @10 [1]
8 char b
9 jump @10
10 emptyEnd r0 @12 [1]
11 forkByNext @2 @12 * *
12 accept
3 registers''',
    '(?:a?|bc)+': '''
1 emptyStart r0 []
2 forkByNext @3 @6 * [b]
3 run [a] 0 1 *
4 runBack *
5 jump @7
6 text "bc"
7 emptyEnd r0 @9 []
8 forkByNext @1 @9 * *
9 accept
1 registers''',
    '(?:ab){61,}?': '''
1 countStart r0
2 countLoop r0 61 -1 @6 1
3 countMore r0
4 text "ab"
5 jump @2
6 accept
1 registers''',
  });

  _expectPrograms('alternatives', const {
    'ab|c': '''
1 forkByNext @2 @4 [a] [c]
2 text "ab"
3 jump @5
4 char c
5 accept''',
    'ab|ac|[ad]e|': '''
1 dispatch [] @0 [00-` b-c e-7f other end] @9 [a] @12 [d] @10
2 text "ab"
3 jump @13
4 text "ac"
5 jump @13
6 set [a d]
7 char e
8 jump @13
9 jump @13
10 fork @6 @9
11 fork @4 @10
12 fork @2 @11
13 accept''',
    'ab|cd|ef': '''
1 dispatch [00-` b d f-7f other end] @0 [a] @2 [c] @4 [e] @6
2 text "ab"
3 jump @7
4 text "cd"
5 jump @7
6 text "ef"
7 accept''',
    r'^|ab|\b|$': '''
1 dispatch [] @0 [00-` b-7f other end] @10 [a] @11
2 lineStart 1 @0
3 jump @12
4 text "ab"
5 jump @12
6 wordBoundary 0 @8 [0-9 A-Z _ a-z]+
7 lineEnd 1 @0
8 jump @12
9 fork @4 @6
10 fork @2 @6
11 fork @2 @9
12 accept''',
  });

  _expectPrograms('groups that are called', const {
    r'(a){0}(?:\g<1>|(?!b))': '''
1 forkByNext @2 @6 [a] [00-a c-7f other end]
2 save start 1
3 char a
4 save end 1
5 jump @7
6 next 0 @0 [b] 0
7 accept''',
    r'(a)\g<1>': '''
1 save start 1
2 char a
3 save end 1
4 save start 1
5 char a
6 save end 1
7 accept''',
    r'(a\g<1>?)': '''
1 call @3
2 accept
3 save r0
4 char a
5 forkByNext @6 @7 [a] *
6 call @3
7 closeGroup start 1 r0
8 ret
1 registers''',
    r'(a|b\g<1>\g<2>)(c)': '''
1 call @6
2 save start 2
3 char c
4 save end 2
5 accept
6 save r0
7 forkByNext @8 @10 [a] [b]
8 char a
9 jump @16
10 char b
11 call @6
12 checkCalls 1
13 save start 2
14 char c
15 save end 2
16 closeGroup start 1 r0
17 ret
1 registers''',
    r'(a\g<2>)(b)\g<1>': '''
1 save start 1
2 char a
3 save start 2
4 char b
5 save end 2
6 save end 1
7 save start 2
8 char b
9 save end 2
10 save start 1
11 char a
12 save start 2
13 char b
14 save end 2
15 save end 1
16 accept''',
  });

  _expectPrograms('atomic groups', const {
    '(?>ab)': '''
1 text "ab"
2 accept''',
    '(?>a(b))c': '''
1 char a
2 save start 1
3 char b
4 save end 1
5 char c
6 accept''',
    '(?>(?:ab|c))': '''
1 mark r0
2 forkByNext @3 @5 [a] [c]
3 text "ab"
4 jump @6
5 char c
6 cut r0 0
7 accept
1 registers''',
    '(?>(ab|c))': '''
1 mark r0
2 save start 1
3 forkByNext @4 @6 [a] [c]
4 text "ab"
5 jump @7
6 char c
7 save end 1
8 cut r0 1
9 accept
1 registers''',
    '(?>[ab]{2,3})': '''
1 runPossessive [a-b] 2 3
2 accept''',
    '(?>(?=a)b)': '''
1 next 1 @0 [a] 0
2 char b
3 accept''',
    r'(?>\Ka*b*)c': '''
1 mark r0
2 keep
3 run [a] 0 -1 *
4 runBack *
5 run [b] 0 -1 *
6 runBack *
7 cut r0 1
8 char c
9 accept
1 registers''',
    '(?>a*)': '''
1 runPossessive [a] 0 -1
2 accept''',
  });

  _expectPrograms('conditions', const {
    '(?=a|bc|d)': '''
1 next 0 @3 [a d] 0
2 textNext 1 @0 "bc"
3 accept''',
    '(?!a|bc|d)': '''
1 next 0 @0 [a d] 0
2 textNext 0 @0 "bc"
3 accept''',
    '(?(a+)b|c)': '''
1 mark r0
2 fork @3 @8
3 run [a] 1 -1 *
4 runBack *
5 cut r0 0
6 char b
7 jump @10
8 unmark
9 char c
10 accept
1 registers''',
    '(?(^)b|c)': '''
1 lineStart 1 @4
2 char b
3 jump @5
4 char c
5 accept''',
    r'\B(?~|)': '''
1 wordBoundary 0 @0 [0-9 A-Z _ a-z]+
2 limitRestore -1
3 accept''',
    r'(?W:\B0)': '''
1 wordBoundary 0 @0 [0-9 A-Z _ a-z]
2 char 0
3 accept''',
  });

  _expectPrograms('looks ahead', const {
    '(?=a+)': '''
1 save r1
2 mark r0
3 run [a] 1 -1 *
4 runBack *
5 cutAndReturn r0
6 accept
2 registers''',
    '(?!a+)': '''
1 mark r0
2 forkByNext @3 @6 [a] *
3 run [a] 1 -1 *
4 runBack *
5 failToMark r0
6 unmark
7 accept
1 registers''',
  });

  _expectPrograms('looks behind', const {
    '(?<!a+)b': '''
1 previous 1 @11 [a] 0
2 mark r0
3 behindStart r0 1 -1 @10
4 jump @6
5 behindMore r0 -1 @10
6 run [a] 1 -1 *
7 runBack *
8 behindEnd r0
9 failToMark r0
10 unmark
11 char b
12 accept
4 registers''',
    '(?i)(?<=ab)': '''
1 previous 1 @0 [B b] 0
2 mark r0
3 behindStart r0 2 2 -
4 jump @6
5 behindMore r0 2 -
6 set [A a]
7 set [B b]
8 behindEnd r0
9 behindLeave r0
10 cut r0 0
11 accept
4 registers''',
    r'(?<=ab|c\w|de)(f)': '''
1 previous 1 @0 [0-9 A-Z _ a-z]+ 0
2 mark r0
3 textPrevious 1 @5 "ab"
4 jump @18
5 previous 1 @17 [0-9 A-Z _ a-z]+ 0
6 fork @7 @17
7 mark r1
8 behindStart r1 2 2 -
9 jump @11
10 behindMore r1 2 -
11 char c
12 set [0-9 A-Z _ a-z]+
13 behindEnd r1
14 behindLeave r1
15 cut r1 0
16 jump @18
17 textPrevious 1 @0 "de"
18 cut r0 0
19 save start 1
20 char f
21 save end 1
22 accept
5 registers''',
    r'(?<!ab|c\w|d)e': '''
1 textPrevious 0 @0 "ab"
2 previous 1 @12 [0-9 A-Z _ a-z]+ 0
3 mark r0
4 behindStart r0 2 2 @11
5 jump @7
6 behindMore r0 2 @11
7 char c
8 set [0-9 A-Z _ a-z]+
9 behindEnd r0
10 failToMark r0
11 unmark
12 previous 0 @0 [d] 0
13 char e
14 accept
4 registers''',
    '(?<=a|(b))': '''
1 previous 1 @0 [a-b] 0
2 mark r0
3 previous 1 @5 [a] 0
4 jump @15
5 mark r1
6 behindStart r1 1 1 -
7 jump @9
8 behindMore r1 1 -
9 save start 1
10 char b
11 save end 1
12 behindEnd r1
13 behindLeave r1
14 cut r1 1
15 cut r0 1
16 accept
5 registers''',
    r'(?<=(a)|b\1)c': '''
1 mark r0
2 previous 1 @15 [a] 0
3 fork @4 @15
4 mark r1
5 behindStart r1 1 1 -
6 jump @8
7 behindMore r1 1 -
8 save start 1
9 char a
10 save end 1
11 behindEnd r1
12 behindLeave r1
13 cut r1 1
14 jump @24
15 mark r5
16 behindStart r5 2 2 -
17 jump @19
18 behindMore r5 2 -
19 char b
20 backreference 0 [1]
21 behindEnd r5
22 behindLeave r5
23 cut r5 0
24 cut r0 1
25 char c
26 accept
9 registers''',
    r'(?<=\g<1>b)c(a)': '''
1 previous 1 @0 [b] 0
2 mark r0
3 behindStart r0 2 2 -
4 jump @6
5 behindMore r0 2 -
6 save start 1
7 char a
8 save end 1
9 char b
10 behindEnd r0
11 behindLeave r0
12 cut r0 1
13 char c
14 save start 1
15 char a
16 save end 1
17 accept
4 registers''',
    r'(?<=a\b|b+(?<=b))': '''
1 previous 1 @0 [a-b] 0
2 mark r0
3 behindStart r0 1 -1 -
4 jump @6
5 behindMore r0 -1 -
6 forkByNext @7 @10 [a] [b]
7 char a
8 wordBoundary 1 @0 [0-9 A-Z _ a-z]+
9 jump @13
10 run [b] 1 -1 *
11 runBack *
12 previous 1 @0 [b] 0
13 behindEnd r0
14 behindLeave r0
15 cut r0 0
16 accept
4 registers''',
    '(?<=[ab]c|^)': '''
1 previous 1 @0 [c] 1
2 mark r0
3 previous 1 @15 [c] 0
4 fork @5 @15
5 mark r1
6 behindStart r1 2 2 -
7 jump @9
8 behindMore r1 2 -
9 set [a-b]
10 char c
11 behindEnd r1
12 behindLeave r1
13 cut r1 0
14 jump @16
15 previous 1 @0 [] 1
16 cut r0 0
17 accept
5 registers''',
    '(?<=ab*|c)': '''
1 mark r0
2 behindStart r0 1 -1 -
3 jump @5
4 behindMore r0 -1 -
5 forkByNext @6 @10 [a] [c]
6 char a
7 run [b] 0 -1 *
8 runBack *
9 jump @11
10 char c
11 behindEnd r0
12 behindLeave r0
13 cut r0 0
14 accept
4 registers''',
    '(?<=ba+)c': '''
1 previous 1 @0 [a] 0
2 mark r0
3 behindStart r0 2 -1 -
4 jump @6
5 behindMore r0 -1 -
6 char b
7 run [a] 1 -1 *
8 runBack *
9 behindEnd r0
10 behindLeave r0
11 cut r0 0
12 char c
13 accept
4 registers''',
    r'(?i)(k)(?<=\1k)': '''
1 save start 1
2 textIgnoringCase "k"
3 save end 1
4 mark r0
5 behindStart r0 2 6 -
6 jump @8
7 behindMore r0 6 -
8 backreference 1 [1]
9 textIgnoringCase "k"
10 behindEnd r0
11 behindLeave r0
12 cut r0 0
13 accept
4 registers''',
    r'(?i)(?<=(k)k)\g<1>': '''
1 mark r0
2 behindStart r0 2 6 -
3 jump @5
4 behindMore r0 6 -
5 save start 1
6 textIgnoringCase "k"
7 save end 1
8 textIgnoringCase "k"
9 behindEnd r0
10 behindLeave r0
11 cut r0 1
12 save start 1
13 textIgnoringCase "k"
14 save end 1
15 accept
4 registers''',
  });

  _expectPrograms('absent functions', const {
    '(?~a)': '''
1 limitSave r0
2 mark r1
3 absentStart r1
4 jump @6
5 absentMore r1 @8
6 char a
7 absentFound r1 @8
8 run [00-7f]+ 0 -1 *
9 runBack *
10 limitRestore r0
11 accept
4 registers''',
  });

  group('what is copied and what is not', () {
    bool isCopied(String pattern) {
      final listing = listingOf(programOf(pattern));
      return !listing.contains('call @') && !listing.contains('countLoop');
    }

    /// About how many instructions [part] has for the compiler, which copies a
    /// called group of up to 60. The group has one, and each point one more.
    int sizeOf(String part, [String groups = '']) {
      for (var points = 0; points < 60; points++) {
        final dots = '.' * points;
        if (!isCopied('($part$dots)\\g<1>$groups')) return 60 - points;
      }
      throw StateError('Nothing is too much');
    }

    test('the size of a part', () {
      for (final (part, size) in [
        ('ab', 1),
        ('[ab]{5}', 2),
        ('(?:ab)?', 3),
        ('(?:ab){4}', 6),
        ('(?:ab)+', 4),
        ('(?:ab){3,}', 6),
        ('(?:ab|c)', 8),
        ('(?:a|c)', 3),
        ('(?>ab)', 2),
      ]) {
        expect(sizeOf(part), size, reason: part);
      }
      expect(sizeOf(r'\g<2>', '(ab.)'), 3);
    });

    test('repeats of a text', () {
      expect(isCopied('(?:ab){60}'), isTrue);
      expect(isCopied('(?:ab){61}'), isFalse);
      expect(isCopied('(?:ab){1,60}'), isTrue);
      expect(isCopied('(?:ab){1,61}'), isFalse);
      expect(isCopied('(?:ab){60,}'), isTrue);
      expect(isCopied('(?:ab){61,}'), isFalse);
    });

    test('repeats of a call that is no copy', () {
      // Such a call is one instruction, in a sequence of three.
      for (final (times, isLoop) in [(20, false), (21, true)]) {
        final listing = listingOf(programOf('(a\\g<1>?b)(?:\\g<1>x){$times}'));
        expect(listing.contains('countLoop'), isLoop, reason: '$times');
      }
    });
  });
}

void _expectPrograms(String name, Map<String, String> programs) {
  test(name, () {
    programs.forEach((pattern, listing) {
      expect(listingOf(programOf(pattern)), listing, reason: pattern);
    });
  });
}
