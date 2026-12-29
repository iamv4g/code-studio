import 'package:test/test.dart';
import 'package:tonaco/src/regex/machine.dart';

import 'find.dart';

void main() {
  group('where the text is part of a larger one', () {
    test('its start', () {
      const inside = SearchOptions(isTextStart: false);
      expect(match(r'\Aa', 'ab'), 'a');
      expect(match(r'\Aa', 'ab', options: inside), isNull);
      expect(match('^a', 'ab', options: inside), 'a');
      expect(match(r'(?<!\A)a', 'ab', options: inside), 'a');
    });

    test('its end', () {
      const inside = SearchOptions(isTextEnd: false);
      expect(match(r'b\z', 'ab'), 'b');
      expect(match(r'b\z', 'ab', options: inside), isNull);
      expect(match(r'b\Z', 'ab', options: inside), isNull);
      expect(match(r'b\Z', 'ab\n', options: inside), isNull);
      expect(match(r'b$', 'ab', options: inside), 'b');
    });

    test('the start of the search', () {
      const elsewhere = SearchOptions(isSearchStart: false);
      expect(find(r'\Ga', 'aaa', start: 1), [(1, 2)]);
      expect(find(r'\Ga', 'baa'), isNull);
      expect(find(r'\Ga', 'aaa', start: 1, options: elsewhere), isNull);
    });
  });

  test('a search sees what stands before its start', () {
    expect(find('(?<=a)b', 'ab', start: 1), [(1, 2)]);
    expect(find(r'\bb', 'ab b', start: 1), [(3, 4)]);
    expect(find('^b', 'ab', start: 1), isNull);
    expect(find('^b', 'a\nb', start: 2), [(2, 3)]);
    expect(find('b', 'ab', start: 2), isNull);
    expect(find('', 'ab', start: 2), [(2, 2)]);
  });

  test('a character of two units is one', () {
    expect(find('.', '😀😀'), [(0, 2)]);
    expect(find(r'[^a]\z', '😀😀'), [(2, 4)]);
    expect(find('(?=.)(?<=.)', '😀😀'), [(2, 2)]);
    expect(find('(?:)(?<=.)', '😀a'), [(2, 2)]);
    expect(find(r'.*?\z', '😀a', start: 2), [(2, 3)]);
    expect(find('.{2}', '😀a😀'), [(0, 3)]);
    expect(find('.*(?=😀)', 'a😀😀'), [(0, 3)]);
    expect(find('(?~b)', '😀b'), [(0, 2)]);
    expect(find('(?<=^.)a', '😀a'), [(2, 3)]);
    // Where a search begins in the middle, there is only a half of it.
    expect(find('.', '😀', start: 1), [(1, 2)]);
  });

  test('characters at the edges of what one or two units hold', () {
    expectMatches([
      // The second half of this one is an odd number, and that of the next one
      // the first there is.
      (r'\x{1f601}', '😁', [(0, 2)]),
      (r'\W\W', '😁😁', [(0, 4)]),
      (r'[^\x{1f601}]', '😁', null),
      ('(?<=😁)a', '😁a', [(2, 3)]),
      (r'(?<=[\x{1f601}])a', '😁a', [(2, 3)]),
      ('(?<=^.b?)a', '😁a', [(2, 3)]),
      ('(?<=^.b?)a', '😁ba', [(3, 4)]),
      (r'\x{10000}a', '\u{10000}a', [(0, 3)]),
      (r'[\x{10000}]a', '\u{10000}a', [(0, 3)]),
      (r'(?i)\x{10000}a', '\u{10000}A', [(0, 3)]),
      (r'(?i)(\x{10000}a)\1', '\u{10000}a\u{10000}A', [(0, 6), (0, 3)]),
      ('(?~b)', '\u{10000}b', [(0, 2)]),
      (r'(?~[^\x{10000}])', '\u{10000}b', [(0, 2)]),
      ('((?~b))[^b]b', '\u{10000}b', [(0, 3), (0, 0)]),
      // The first characters that are not in ASCII, and in the text or not.
      ('[^a]', '\x80', [(0, 1)]),
      ('[^b]a', '\u{10000}a', [(0, 3)]),
      ('[^a]b', '\x80b', [(0, 2)]),
      (r'\w', '\x80', null),
      ('[^a]*', '\x80\x80', [(0, 2)]),
      ('[^a]*?b', '\x80b', [(0, 2)]),
      (r'(?<=\W)b', '\x80b', [(1, 2)]),
      (r'b(?=\W)', 'b\x80', [(0, 1)]),
      (r'b(?=\W)', 'b', null),
      (r'\bb\b', '\x80b\x80', [(1, 2)]),
      (r'(?:\W|b)c', '\x80c', [(0, 2)]),
      ('(?i)a\x80', 'A\x80', [(0, 2)]),
      ('\x00?a', '\x00a', [(0, 2)]),
      ('a', '\x00a', [(1, 2)]),
      ('[^a]b', '\x00b', [(0, 2)]),
      // The letters at both ends of the alphabet, and their neighbors.
      ('(?i)az', 'AZ', [(0, 2)]),
      (r'(?i)@\[', '@[', [(0, 2)]),
      (r'(?i)a\{', 'A[', null),
      ('(?i)a`', 'A@', null),
      ('(?i)ssa', 'ßa', [(0, 2)]),
      ('(?i)sa', 'ßa', null),
      ('(?i)s', 'ß', null),
    ]);
  });

  test('halves of characters', () {
    expect(find('.', '\ud83d'), [(0, 1)]);
    expect(find('.', '\ude00'), [(0, 1)]);
    expect(find('.a', '\ud83da'), [(0, 2)]);
    expect(find('.a', '\ud83d\ud83da'), [(1, 3)]);
    expect(find('(?<=.)a', '\ude00a'), [(1, 2)]);
    expect(find('(?<=^..)a', 'b\ude00a'), [(2, 3)]);
    expect(find('(?<=^..)a', '\ud83dba'), [(2, 3)]);
    expect(find('.', 'é\ude01'), [(0, 1)]);
    // What stands before a search that begins in the middle is a half, too.
    expect(find(r'(?<=\x{d83d})', '😀', start: 1), [(1, 1)]);
    expect(find(r'(?<=[\x{d83d}-\x{d83e}])', '😀', start: 1), [(1, 1)]);
  });

  test('nothing is read behind the text or behind the expression', () {
    // Stands behind the text in the list of the machine.
    expectMatches([
      (r'a\x{ffff}', 'a', null),
      (r'(?=a\x{ffff})a', 'a', null),
      (r'(?<=\x{ffff})', 'a', null),
      (r'.*(?<=\x{ffff})', 'a', null),
      (r'(?i)a\x{ffff}', 'a', null),
      (r'(a\x{ffff}?)\1', 'aa', [(0, 2), (0, 1)]),
    ]);
    // The numbers of the instructions behind.
    for (var unit = 0; unit < 64; unit++) {
      final text = 'abc${String.fromCharCode(unit)}';
      expect(find('abc', text), [(0, 3)], reason: '$unit');
      expect(find('(?=abc)[a]b', text), [(0, 2)], reason: '$unit');
      expect(find('(?<=abc)', text), [(3, 3)], reason: '$unit');
      expect(find('(?<=xabc)', text), isNull, reason: '$unit');
    }
    expect(find('(?<=abc)c', 'abcc'), [(3, 4)]);
    expect(find('(?<=abc).', 'xbcc'), isNull);
  });

  test('an expression that begins with any number of characters', () {
    expectMatches([
      ('.*x', 'ab\ncd', null),
      ('.*d', 'ab\ncd', [(3, 5)]),
      ('(?<=a).*', 'ba', null),
      (r'.*(?<=\n)', 'a\n', [(2, 2)]),
      (r'.*\z(?<=\n)', 'a\n', [(2, 2)]),
      (r'.*(?<=\n)', 'ab\nc', [(3, 3)]),
    ]);
    // The search does not begin at the start of a line.
    expect(find('.*b', 'ab', start: 1), [(1, 2)]);
  });

  test('a look behind of one length sees all of the text', () {
    expectMatches([
      (r'(?<=\b)a', 'a', [(0, 1)]),
      (r'(?<!\b)a', 'a', null),
      (r'(?<!\B)a', 'a', [(0, 1)]),
      (r'(?<=\b|bc)a', 'a', [(0, 1)]),
      // One of several lengths ends where it stands, as in Oniguruma.
      (r'(?<=\ba?)a', 'a', null),
      (r'(?<=\ba?)a', ' a', [(1, 2)]),
      (r'(?<!\ba?)a', 'a', [(0, 1)]),
    ]);
  });

  test('conditions with something else to do', () {
    expectMatches([
      ('(?(^)a|b)', 'cb', [(1, 2)]),
      (r'(?($)|b)', 'b', [(0, 1)]),
      (r'(?(\G)a|b)', 'cb', [(1, 2)]),
      (r'(?(\b)a|b)', 'ab', [(0, 1)]),
      (r'(?(\b)a|b)', 'xb', [(1, 2)]),
      (r'(?(\z)|b)', 'ab', [(1, 2)]),
      (r'(?(\Z)|b)', 'ab', [(1, 2)]),
      ('(?((?=ab))a|b)', 'cb', [(1, 2)]),
      ('(?((?=[ac]))a|b)', 'cb', [(1, 2)]),
      ('(?((?<=ab))c|b)', 'ab', [(1, 2)]),
      ('(?((?<=a))c|b)', 'bb', [(0, 1)]),
      ('(a)?(b)(?(1)c|d)', 'bd', [(0, 2), null, (0, 1)]),
      ('(a)?(b)(?(1)c|d)', 'abc', [(0, 3), (0, 1), (1, 2)]),
      // A group at the start of the text that has nothing.
      ('()(?(1)a|b)', 'a', [(0, 1), (0, 0)]),
      (r'(?<=\A|a)b', '\nb', null),
      (r'(?<=^|a)b', '\nb', [(1, 2)]),
      (r'(?<=^|a)b', 'ab', [(1, 2)]),
    ]);
  });

  test('a group that calls itself out of what makes no choices', () {
    expectMatches([
      // The call matches, but not what is behind it.
      (r'(?<a>(?>x(?:\g<a>y|w)|)w)', 'xww', [(0, 3), (0, 3)]),
      (r'(?<a>(?=(x(?:\g<a>y|w)|))x?w+)', 'xww', [(0, 3), (0, 3), (0, 2)]),
      (r'(?<a>(?!x(?:\g<a>y|w)z|q)x?w+)', 'xww', [(0, 3), (0, 3)]),
      (r'(?<a>(?<=x(?:\g<a>y|w)|^)x?w\z)', 'xww', [(2, 3), (2, 3)]),
      (r'(?<a>(?(x(?:\g<a>y|w))w|)w?)y?', 'xww', [(0, 3), (0, 3)]),
      (r'(?<a>(?!x(?:\g<a>y|w)w)x?w+)', 'xww', [(1, 3), (1, 3)]),
      (
        r'(x\g<1>|(?>[xw](x\g<1>y|x\g<1>w|(?=[xw]w)w)))',
        'wwxwww',
        [(1, 6), (1, 6), (2, 6)],
      ),
      (r'(?<a>(?>x(?:\g<a>|z)|)w)', 'xzw', [(0, 3), (0, 3)]),
      (r'(?<a>(?>x(?:\g<a>|z)|)w)', 'xzy', null),
      (r'(?<a>(?=(x(?:\g<a>|z)|))x?z?w)', 'xzw', [(0, 3), (0, 3), (0, 3)]),
      (r'(?<a>(?!x(?:\g<a>|z)y|q)x?z?w)', 'xzw', [(0, 3), (0, 3)]),
      (r'(?<a>(?<=x(?:\g<a>|z)|)w)', 'xzw', [(2, 3), (2, 3)]),
    ]);
  });

  test('more groups and registers than the list of choices has room for', () {
    final looks = '(?=a+)' * 300;
    expect(find('(${looks}a\\g<1>?b)', 'aabb')!.first, (0, 4));
    final loop = '(?:${'(a)?' * 200}b?)*c';
    expect(find('$loop\\1\\200', 'ab'), isNull);
    expect(find('$loop\\1?\\200?', 'abc')!.first, (0, 3));
    // Here nothing has made room before the loop keeps its groups.
    final many = [for (var i = 1; i <= 400; i++) '\\$i?'].join();
    expect(find('(?:${'(a)?' * 400}b?)*c$many', 'abc')!.first, (0, 3));
  });

  test('groups are what they were when a choice is taken back', () {
    expectMatches([
      (r'(?:(a\1?b?)c|ab)+', 'acab', [(0, 4), (0, 1)]),
      (r'(?:(a\g<1>?b)c|aabb)+', 'abcaabb', [(0, 7), (0, 2)]),
      (
        '(?:(?:(a))*x|(a)(?:(?>(b)?)c|aa))',
        'aaa',
        [(0, 3), null, (0, 1), null],
      ),
      ('(?:(?>(a)|b)c|a)', 'ab', [(0, 1), null]),
      ('(a)(?:(?>(?:(a)|b)*)c|ab)', 'aab', [(0, 3), (0, 1), null]),
      // The first way has left what the group was in the list of choices.
      (
        r'(a){0}(?:\g<1>*x|a\g<1>(?:(?>(b)?)c|a))',
        'aaa',
        [(0, 3), (1, 2), null],
      ),
    ]);
    // More groups than there is room for at first.
    final groups = '(a)' * 40;
    expect(find('(?:(?=$groups)b|$groups)', 'a' * 40), [
      (0, 40),
      for (var i = 0; i < 40; i++) null,
      for (var i = 0; i < 40; i++) (i, i + 1),
    ]);
  });

  test('a loop ends when its body has matched nothing new', () {
    expectMatches([
      (r'(?:(a)|b?)*\1', 'aba', [(0, 3), (0, 1)]),
      (r'(?:(a|)(b|))*c\1\2', 'abcab', [(0, 3), (2, 2), (2, 2)]),
      (r'(?:(a|)|b)*\1', 'aba', [(0, 1), (1, 1)]),
      (r'(?:(a?)|b)+?\1$', 'aba', [(0, 3), (3, 3)]),
      (r'(?:(?=(a|))a?|b(?=(c|)))*\1\2', 'abca', [(0, 3), (2, 2), (2, 3)]),
      (r'(?:(?=(\w?))(?:a|))*\1', 'aab', [(0, 3), (2, 3)]),
    ]);
  });

  test('a group in a repeat of a fixed count is taken back', () {
    expectMatches([
      (r'(?:(b|[^b]|)){2}b', 'bb', [(0, 2), (1, 1)]),
      (r'(?:(a|(?=a))){2}', 'a', [(0, 0), (0, 0)]),
      (r'(?:(?:(?(1)b)|\G)(b|c)){2}a', 'bbba', [(0, 4), (2, 3)]),
    ]);
  });

  test('a reference in the body of a loop, first in it or not', () {
    const matches = [(0, 2), (0, 1)];
    expectMatches([
      (r'(?:(x|\G)|b\1){2,}?a', 'xa', matches),
      (r'(?:\1b|(x|\G)){2,}?a', 'xa', null),
      (r'(?:(?:c|\1b)|(x|\G)){2,}?a', 'xa', matches),
      (r'(?:(?:\1b|c)|(x|\G)){2,}?a', 'xa', null),
      (r'(?:(x|\G)|b(?(1)c)){2,}?a', 'xa', matches),
      (r'(?:(?~|\1b)(x|\G)){2,}?a', 'xa', matches),
      (r'(?:(?~|e|(?:\1b)?)(x|\G)){2,}?a', 'xa', matches),
      (r'(?:(?=(?~\1b))(x|\G)){2,}?a', 'xa', matches),
      (r'(?:(?=(?~b))(x|\G)){2,}?a', 'xa', null),
      (r'\1c|(?:(x|\G)){2,}a', 'xa', matches),
      (r'c|(?:(x|\G)){2,}a', 'xa', null),
      // In the group itself.
      (r'(?:(x|\G|b\1)){2,}?a', 'xa', matches),
      (r'(?:(\1b|x|\G)){2,}?a', 'xa', null),
      (r'(?:(x|\G|b(?(1)c))){2,}?a', 'xa', matches),
      (r'(?:((?(1)c|d)|x|\G)){2,}?a', 'xa', null),
    ]);
  });

  test('what groups had, again', () {
    expectMatches([
      (r'(ab)\1', 'abab', [(0, 4), (0, 2)]),
      (r'(ab)\1', 'abac', null),
      (r'(ab)\1', 'aba', null),
      (r'()\1a', 'a', [(0, 1), (0, 0)]),
      (r'(a)?\1b', 'b', null),
      (r'(?<n>a)(?<n>b)\k<n>', 'aba', [(0, 3), (0, 1), (1, 2)]),
      (r'(?<n>a)(?<n>b)?\k<n>', 'aa', [(0, 2), (0, 1), null]),
      (
        '(?:(?<n>a)|(?<m>x)|(?<n>b))(?(<n>)c|d)',
        'bc',
        [(0, 2), null, null, (0, 1)],
      ),
      (r'(a.)\1', 'a\uffffa', null),
    ]);
  });

  test('one machine for texts and programs of any size', () {
    final machine = Machine();
    final word = programOf(r'(\w+) (\w+)');
    final long = programOf(
      '(a)(b)(c)(d)(e)(f)(g)(h)(i)(j)(k)(l)(m)(n)(o)(p)'
      '(q)(r)(s)(t)(u)(v)(w)(x)(y)(z)(1)(2)(3)(4)(5)(6)',
    );
    for (final size in [1, 255, 256, 257, 5000, 3]) {
      machine.setText('${'x' * size} y');
      expect(machine.length, size + 2);
      expect(machine.search(word, 0), MatchResult.matched);
      expect(machine.endOf(0), size + 2);
      expect(machine.endOf(1), size);
      expect(machine.startOf(2), size + 1);
      expect(machine.search(long, 0), MatchResult.failed);
    }
    machine.setText('abcdefghijklmnopqrstuvwxyz123456');
    expect(machine.search(long, 0), MatchResult.matched);
    expect(machine.startOf(32), 31);
    // The end of the text before is not seen.
    machine.setText('ab');
    expect(machine.search(programOf('abc'), 0), MatchResult.failed);
    expect(machine.search(programOf(r'b\b'), 0), MatchResult.matched);
  });

  test('a look at a text that ends with the line', () {
    expectMatches([
      ('(?=ab)a', 'ab', [(0, 1)]),
      ('(?=ab)a', 'a', null),
      ('(?!ab)a', 'ab', null),
      ('(?!ab)a', 'a', [(0, 1)]),
    ]);
  });

  test('what a limit hides', () {
    expectMatches([
      // Not that the line ends there.
      (r'(?~|\n)a$', 'a\nb', [(0, 1)]),
      (r'(?~|\n)a(?=$)', 'a\nb', [(0, 1)]),
      (r'(?~|\n)a(?=$|b)', 'a\nb', [(0, 1)]),
      (r'(?~|\n)a(?!$)', 'a\nb', null),
      (r'(?~|\n)a(?=\n)', 'a\nb', null),
      (r'(?~|b)a(?=$)', 'ab', null),
      // A look behind of several lengths ends where it stands, also for a group
      // that it calls.
      (r'((?!b)){0}(?<=xa*\g<1>)b', 'xab', [(2, 3), (2, 2)]),
      (r'((?!b)|cc){0}(?<=\g<1>)b', 'xab', [(2, 3), (2, 2)]),
      (r'((?!b)){0}(?<=aa?\g<1>)b', 'ab', [(1, 2), (1, 1)]),
      (r'((?=b)){0}(?<=aa?\g<1>)b', 'ab', null),
      // One of one length sees all of the text.
      (r'((?!b)){0}(?<=a\g<1>)b', 'ab', null),
      (r'((?=b)){0}(?<=a\g<1>)b', 'ab', [(1, 2), (1, 1)]),
      (r'((?!b)){0}(?<=(?:a|)\g<1>)b', 'ab', [(1, 2), (1, 1)]),
      (r'((?!b)){0}(?<=\g<1>a?)b', 'ab', [(1, 2), (1, 1)]),
    ]);
  });

  test('a group that has to match, and nothing else', () {
    expectMatches([
      (r'(a)?(?(1))c', 'c', null),
      (r'(a)?(?(1))c', 'ac', [(0, 2), (0, 1)]),
    ]);
  });

  test('any number of groups around a call in an atomic group', () {
    for (var count = 24; count <= 40; count++) {
      final text = '${'x' * count}aabb';
      expect(find('${'(x)' * count}(?>(a\\g<${count + 1}>?b))', text), [
        (0, count + 4),
        for (var i = 0; i < count; i++) (i, i + 1),
        (count, count + 4),
      ]);
      expect(find('(?>${'(x)' * count})a', text), [
        (0, count + 1),
        for (var i = 0; i < count; i++) (i, i + 1),
      ]);
    }
  });

  test('any number of groups', () {
    // With 30, as many as there is room for at first.
    for (var count = 28; count <= 32; count++) {
      expect(find('(a)' * count, 'a' * count), [
        (0, count),
        for (var i = 0; i < count; i++) (i, i + 1),
      ]);
    }
  });

  test('many choices, without the stack of Dart', () {
    final text = '${'ab' * 100000}c';
    expect(find('(?:a|b)*c', text), [(0, 200001)]);
    expect(find('(?:(a)|(b))*c', text)!.last, (199999, 200000));
    expect(find(r'(?:a|b|\g<1>x)*(c)', text)!.first, (0, 200001));
    expect(find('(?:(a)?b?)*c', text)!.first, (0, 200001));
  });

  test('no more than 20 calls within each other', () {
    expect(find(r'\A(a\g<1>?b)\z', '${'a' * 20}${'b' * 20}'), isNotNull);
    expect(find(r'\A(a\g<1>?b)\z', '${'a' * 21}${'b' * 21}'), isNull);
    const other = r'\A(a\g<1>?b|\g<2>)\z(x){0}';
    expect(find(other, '${'a' * 18}x${'b' * 18}'), isNotNull);
    expect(find(other, '${'a' * 19}x${'b' * 19}'), isNull);
    // Each of these groups calls the next one.
    for (final (count, isFound) in [(19, true), (20, false)]) {
      final groups = [
        for (var i = 2; i <= count; i++) '(?:(\\g<${i + 1}>)){0}',
      ];
      expect(
        find('(a\\g<1>?b|\\g<2>)${groups.join()}(?:(x)){0}', 'x') != null,
        isFound,
        reason: '$count',
      );
    }
    // What has ended does not count.
    expect(find(r'\A(?:(a\g<1>?b))*\z', 'aabb' * 100), isNotNull);
  });

  test('a machine without a text has an empty one', () {
    final machine = Machine();
    expect(machine.length, 0);
    expect(machine.search(programOf(r'(a)?(?:b|\z)'), 0), MatchResult.matched);
    expect(machine.startOf(0), 0);
    expect(machine.startOf(1), -1);
    expect(machine.search(programOf('(?:a|b)'), 0), MatchResult.failed);
    machine.setText('a');
    expect(machine.search(programOf(r'a\z'), 0), MatchResult.matched);
  });

  test('how much room the choices take', () {
    // Six numbers for each `a`.
    final program = programOf('(?:(a)|b)*');
    Machine run(int size, {int maxStack = Machine.defaultMaxStack}) {
      final machine = Machine(maxStack: maxStack)..setText('a' * size);
      final result = machine.search(program, 0);
      expect(
        result,
        machine.stepsLeft == 0 ? MatchResult.gaveUp : MatchResult.matched,
      );
      return machine;
    }

    expect(Machine.defaultMaxStack, 33554432);
    expect(run(1).room, 512);
    expect(run(340, maxStack: 2048).stepsLeft, greaterThan(0));
    expect(run(341, maxStack: 2048).stepsLeft, 0);
    // A long line does not keep its room for those behind it.
    for (final (size, room, kept) in [
      (8192, 65536, 65536),
      (16384, 131072, 512),
    ]) {
      final machine = run(size);
      expect(machine.room, room);
      machine.setText('a');
      expect(machine.room, kept);
      expect(machine.search(program, 0), MatchResult.matched);
    }
  });

  test('how much room the calls take', () {
    // Each call keeps what the registers were, and nothing gives that back.
    final program = programOf(r'(?:(?=(?:\g<1>)*)a)*c(a|b\g<1>)');
    final machine = Machine()..setText('a' * 500);
    expect(machine.matchAt(program, 0, 0), MatchResult.failed);
    expect(machine.room, greaterThan(1 << 19));
    machine.setText('b');
    // The choices have fewer than what is kept.
    expect(machine.room, 16384);
    final small = Machine(maxStack: 1 << 16)..setText('a' * 500);
    expect(small.matchAt(program, 0, 0), MatchResult.gaveUp);
    expect(small.stepsLeft, 0);
    expect(small.room, lessThan(1 << 18));
  });

  group('steps', () {
    test('do not depend on what was matched before', () {
      final program = programOf(r'(b|[ab]\g<1>?)*(?~|b)\G');
      int left(Machine machine) {
        machine
          ..setText('aab')
          ..stepsLeft = 10000
          ..search(program, 0);
        return machine.stepsLeft;
      }

      final used = Machine()
        ..setText('aac')
        ..search(program, 0);
      expect(left(used), left(Machine()));
    });

    (MatchResult, int) run(String pattern, String text, int steps) {
      final machine = Machine()
        ..setText(text)
        ..stepsLeft = steps;
      final result = machine.search(programOf(pattern), 0);
      return (result, machine.stepsLeft);
    }

    /// How many steps it takes to find out about [pattern].
    int stepsOf(String pattern, String text) =>
        100000000 - run(pattern, text, 100000000).$2;

    // One for each way that fails and each character on it, and those that an
    // instruction looks at.
    const counted = [
      ('abc', 'xabxabc', (4, 7), 4),
      ('a+b', 'aaac', null, 9),
      ('a+b|a+', 'aab', (0, 3), 3),
      (r'\w+\w;', 'abc', null, 15),
      ('.*x', 'ab\ncd', null, 6),
      ('a*?c', 'aab', null, 5),
      ('a{2}?;', 'aaa', null, 8),
      ('(?>ab|a)c', 'abab', null, 6),
      ('(?>(a)|b)*+c', 'abab', null, 46),
      ('(?=(a)|b)[ab]c', 'abab', null, 24),
      (r'(?=ab\Z)a', 'ab', (0, 1), 3),
      (r'(?=ab\Z)', 'ab', (0, 0), 2),
      ('(?>()|b)', 'a', (0, 0), 2),
      (r'(?=\w\w\b)ab?;', 'ab;', (0, 3), 5),
      ('(?!ab|ac)a', 'abacad', (4, 5), 3),
      ('(?!a+b)a', 'aaab', null, 15),
      ('(?<=a{2})b', 'ababaab', (6, 7), 13),
      ('(?<=a|bcd|..)x', 'abcx', (3, 4), 5),
      ('(?<=ab?)c', 'ababc', (4, 5), 6),
      ('(?<=a+)c', 'aabaac', (5, 6), 3),
      (r'(?<=\b)a', 'ba', null, 3),
      ('(?<!ab?)c', 'abcac', null, 11),
      (r'(a+)\1b', 'aaaa', null, 71),
      (r'(?i)(ab)\1;', 'abAB', null, 16),
      ('(?:ab|a){2,3}c', 'aabab', null, 25),
      (r'(a\g<1>?b);', 'aabb', null, 38),
      (r'(|a\g<1>b)\g<1>', 'b', (0, 0), 4),
      (r'a*?\b;', 'aab', null, 5),
      ('(?>(?:(a)?b?)*)c', 'ab', null, 24),
      ('(?<=a.?)c', 'xxxxc', null, 6),
      (r'(?:(a?))*;\1', 'a', null, 41),
      (r'(?:(|a))*;\1', 'a', null, 37),
      (r'(?:(a?)(b?))*;\1\2', 'ab', null, 272),
      (r'(?:(|x)a?)*;\1', 'a', null, 29),
      ('(?~ab)c', 'cabc', (0, 1), 10),
      ('(?~|b)a*c', 'aabc', (3, 4), 19),
      (r'a\Kb;', 'ab', null, 3),
      ('(?((?:a|b)c)a|b)', 'bab', (0, 1), 3),
    ];

    test('are counted', () {
      for (final (pattern, text, match, steps) in counted) {
        expect(stepsOf(pattern, text), steps, reason: pattern);
        expect(find(pattern, text)?.first, match, reason: pattern);
      }
    });

    test('with less than it needs, a search gives up or has overdrawn', () {
      for (final (pattern, text, match, needed) in counted) {
        final result = match == null ? MatchResult.failed : MatchResult.matched;
        for (var steps = 0; steps <= needed; steps++) {
          final (found, left) = run(pattern, text, steps);
          final reason = '$pattern with $steps';
          if (steps < needed && found == MatchResult.gaveUp) {
            expect(left, 0, reason: reason);
          } else {
            expect((found, left), (result, steps - needed), reason: reason);
          }
        }
      }
    });

    test('an expression that takes too long gives up', () {
      final text = '${'a' * 40}b';
      expect(run('(?:a|aa)*c', text, 100000), (MatchResult.gaveUp, 0));
      expect(run('(?:a+b?)+c', text, 100000), (MatchResult.gaveUp, 0));
      final machine = Machine()..setText(text);
      expect(Machine.defaultSteps, 50000000);
      expect(machine.stepsLeft, Machine.defaultSteps);
      // The next search has its own.
      machine.stepsLeft = 10;
      expect(machine.search(programOf('b'), 0), MatchResult.matched);
    });

    test('gives up exactly when none is left', () {
      const pattern = '(?:ab|a)(?:bc|b)e';
      const text = 'abbabdabbc';
      final steps = stepsOf(pattern, text);
      expect(steps, greaterThan(3));
      expect(run(pattern, text, steps), (MatchResult.failed, 0));
      expect(run(pattern, text, steps - 1), (MatchResult.gaveUp, 0));
    });

    test('what looks at many characters takes many steps', () {
      final text = 'a' * 1000;
      for (final pattern in [
        ...['a*', 'a*+', 'a*?b', 'a*b', '(?<=a{900})', '(a*)b'],
        ...[r'\A(a{500})\1b', '(?~|b)a*'],
      ]) {
        expect(stepsOf(pattern, text), greaterThan(490), reason: pattern);
      }
      expect(stepsOf('a', text), 1);
      expect(stepsOf('b', text), lessThan(1001));
    });

    // Each of these goes over the rest of the line from each position.
    test('the steps grow as the work does', () {
      for (final pattern in [
        ...[r'\w+;', r'\w*+;', r'\w*?;', r'(?:\w\w)*;', r'(?:(a)|(b))*;'],
        ...['(?:ab)*;', '(?:ab)*?;', '(?:a|b){3,};', '(?=(?:ab)*(;)?)a;'],
        ...['(?>(?:ab)*);', '(?~;)x;', '(?<=;(?:ab)*)b', '(?!(?:ab)*;)a;'],
        ...[r'(?:\g<1>)*;(ab){0}', '(?:(?=(a))ab)*;', '(?((?:ab)*c)x|a);'],
        '(?i)(?:ab)*;',
      ]) {
        final [once, twice] = [
          for (final size in [500, 1000]) stepsOf(pattern, 'ab' * size),
        ];
        expect(once, greaterThan(100000), reason: pattern);
        expect(twice / once, closeTo(4, 0.2), reason: pattern);
      }
    });

    test('what goes back without a choice', () {
      final text = '${'ac' * 20000}x';
      const absent = '(?:(?~|(?:[ab]c)+x)(?~|)ac)*';
      expect(run(absent, text, 1000000), (MatchResult.gaveUp, 0));
    });

    test('what many groups were before', () {
      final groups = '(?:(?=(?:${'(' * 20}a${')' * 20})*)a)*';
      expect(run(groups, 'a' * 2000, 1000000), (MatchResult.gaveUp, 0));
      expect(run(groups, 'a' * 100, 1000000).$1, MatchResult.matched);
    });

    test('calls that double each time', () {
      final groups = [
        for (var i = 1; i < 15; i++) '(\\g<${i + 1}>\\g<${i + 1}>)',
      ].join('|');
      expect(run('$groups|(x?)', 'a', 10000), (MatchResult.gaveUp, 0));
    });
  });

  test('refuses groups that call each other without an end in sight', () {
    final groups = [
      for (var i = 1; i < 40; i++) '(\\g<${i + 1}>\\g<${i + 1}>)',
    ];
    expect(
      () => programOf('${groups.join('|')}|(x?)'),
      throwsA(isFormatException),
    );
  });
}
