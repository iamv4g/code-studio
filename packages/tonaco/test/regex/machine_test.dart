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

  test('halves of characters', () {
    expect(find('.', '\ud83d'), [(0, 1)]);
    expect(find('.', '\ude00'), [(0, 1)]);
    expect(find('.a', '\ud83da'), [(0, 2)]);
    expect(find('.a', '\ud83d\ud83da'), [(1, 3)]);
    expect(find('(?<=.)a', '\ude00a'), [(1, 2)]);
    expect(find('(?<=^..)a', 'b\ude00a'), [(2, 3)]);
    expect(find('(?<=^..)a', '\ud83dba'), [(2, 3)]);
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
    // What has ended does not count.
    expect(find(r'\A(?:(a\g<1>?b))*\z', 'aabb' * 100), isNotNull);
  });

  group('steps', () {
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
