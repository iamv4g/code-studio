// Upstream: upstream_packages/vscode-oniguruma/src/test/index.test.ts
import 'package:dextmate/src/regex/expression.dart';
import 'package:dextmate/src/regex/machine.dart';
import 'package:dextmate/src/regex/scanner.dart';
import 'package:test/test.dart';

Scanner _scannerOf(List<String> patterns) =>
    Scanner([for (final pattern in patterns) Expression(pattern)]);

/// Which expression [scanner] finds at or behind [start], and where.
List<Object>? _find(
  Scanner scanner,
  Object text,
  int start, [
  SearchOptions options = const SearchOptions(),
]) {
  final line = text is ScannedLine
      ? text
      : (ScannedLine()..start(text as String));
  return switch (scanner.find(line, start, options)) {
    null => null,
    final match => [
      match.index,
      for (var group = 0; group < match.groupCount; group++)
        (match.startOf(group), match.endOf(group)),
    ],
  };
}

/// An expression for whose match in many `a` the steps double with each of them.
/// It needs a [letter], which the text has to have.
String _hard(String letter) => '(?:a|aa|aaa)*[$letter](?<=a.)';

void main() {
  group('index.test.ts of vscode-oniguruma', () {
    test('simple1', () {
      final scanner = _scannerOf(['ell', 'wo']);
      final line = ScannedLine()..start('Hello world!');
      expect(_find(scanner, line, 0), [0, (1, 4)]);
      expect(_find(scanner, line, 2), [1, (6, 8)]);
    });

    test('simple2', () {
      final scanner = _scannerOf(['a', 'b', 'c']);
      expect(_find(scanner, 'x', 0), isNull);
      expect(_find(scanner, 'xxaxxbxxc', 0), [0, (2, 3)]);
      expect(_find(scanner, 'xxaxxbxxc', 4), [1, (5, 6)]);
      expect(_find(scanner, 'xxaxxbxxc', 7), [2, (8, 9)]);
      expect(_find(scanner, 'xxaxxbxxc', 9), isNull);
    });

    test('unicode1', () {
      expect(_find(_scannerOf(['1', '2']), 'ab…cde21', 5), [1, (6, 7)]);
      expect(_find(_scannerOf(['"']), '{"…": 1}', 1), [0, (1, 2)]);
    });

    test('unicode2', () {
      final scanner = _scannerOf(['Y', 'X']);
      expect(_find(scanner, 'a💻bYX', 0), [0, (4, 5)]);
      expect(_find(scanner, 'a💻bYX', 1), [0, (4, 5)]);
      expect(_find(scanner, 'a💻bYX', 3), [0, (4, 5)]);
      expect(_find(scanner, 'a💻bYX', 4), [0, (4, 5)]);
      expect(_find(scanner, 'a💻bYX', 5), [1, (5, 6)]);
    });

    test('unicode3', () {
      final scanner = _scannerOf(['Возврат']);
      expect(_find(scanner, 'Возврат long_var_name;', 0), [0, (0, 7)]);
    });

    test('unicode4', () {
      final scanner = _scannerOf(['X']);
      for (final half in ['\ud83c', '\udfff']) {
        expect(_find(scanner, 'X${half}X', 0), [0, (0, 1)]);
        expect(_find(scanner, 'X${half}X', 1), [0, (2, 3)]);
        expect(_find(scanner, 'X${half}X', 2), [0, (2, 3)]);
      }
      // These are valid, the first and the last of the pairs.
      expect(_find(scanner, 'X\ud800\udc00X', 2), [0, (3, 4)]);
      expect(_find(scanner, 'X\udbff\udfffX', 2), [0, (3, 4)]);
    });

    test('out of bounds', () {
      final scanner = _scannerOf(['X']);
      expect(_find(scanner, 'X💻X', -1000), [0, (0, 1)]);
      expect(_find(scanner, 'X💻X', 1000), isNull);
    });

    test(r'regex with \G', () {
      final scanner = _scannerOf([r'\G-and']);
      final line = ScannedLine()..start('first-and-second');
      expect(_find(scanner, line, 0), isNull);
      expect(_find(scanner, line, 5), [0, (5, 9)]);
    });

    test('kkos/oniguruma#192', () {
      final scanner = _scannerOf([
        '(?x)\n'
            r'  (?<!\+\+|--)(?<=[({\[,?=>:*]|&&|\|\||\?|\*\/|^await|[^\._$[:alnum:]]await|^return|[^\._$[:alnum:]]return|^default|[^\._$[:alnum:]]default|^yield|[^\._$[:alnum:]]yield|^)\s*'
            '\n'
            r'  (?!<\s*[_$[:alpha:]][_$[:alnum:]]*((\s+extends\s+[^=>])|,)) # look ahead is not type parameter of arrow'
            '\n'
            r'  (?=(<)\s*(?:([_$[:alpha:]][-_$[:alnum:].]*)(?<!\.|-)(:))?((?:[a-z][a-z0-9]*|([_$[:alpha:]][-_$[:alnum:].]*))(?<!\.|-))(?=((<\s*)|(\s+))(?!\?)|\/?>))',
      ]);
      expect(_find(scanner, '    while (i < len && f(array[i]))', 0), isNull);
    });

    test('FindOption.NotBeginPosition', () {
      final scanner = _scannerOf([r'\G-and']);
      final line = ScannedLine()..start('first-and-second');
      expect(_find(scanner, line, 5), [0, (5, 9)]);
      const options = SearchOptions(isSearchStart: false);
      expect(_find(scanner, line, 5, options), isNull);
    });

    test('FindOption.NotBeginString', () {
      final scanner = _scannerOf([r'\Afirst']);
      final line = ScannedLine()..start('first-and-first');
      expect(_find(scanner, line, 10), isNull);
      expect(_find(scanner, line, 0), [0, (0, 5)]);
      const options = SearchOptions(isTextStart: false);
      expect(_find(scanner, line, 0, options), isNull);
    });

    test('FindOption.NotEndString', () {
      final scanner = _scannerOf([r'first\z']);
      final line = ScannedLine()..start('first-and-first');
      expect(_find(scanner, line, 10), [0, (10, 15)]);
      const options = SearchOptions(isTextEnd: false);
      expect(_find(scanner, line, 10, options), isNull);
    });
  });

  test('of several at the same place, the first one', () {
    expect(_find(_scannerOf(['ab', 'a', 'abc']), 'xabc', 0), [0, (1, 3)]);
    expect(_find(_scannerOf(['b', 'abc', 'a']), 'xabc', 0), [1, (1, 4)]);
  });

  test('a look behind at the end, also of a long line', () {
    for (final length in [3, 1100]) {
      final text = 'x' * length + 'a';
      final end = [0, (length + 1, length + 1)];
      expect(_find(_scannerOf([r'(?<=a)\z']), text, 0), end);
      expect(_find(_scannerOf([r'(?<=xa|b)\Z']), text, 0), end);
      expect(_find(_scannerOf([r'(?<!a)\z']), text, 0), isNull);
    }
  });

  test('one without a match at the end of the line', () {
    expect(_find(_scannerOf(['b', r'$']), 'aa', 0), [1, (2, 2)]);
    expect(_find(_scannerOf(['b', '']), 'aa', 2), [1, (2, 2)]);
    expect(_find(_scannerOf(['b']), '', 0), isNull);
  });

  test('groups that have no match', () {
    final match = _scannerOf(['(a)|(b)']).find(ScannedLine()..start('b'), 0)!;
    expect(match.groupCount, 3);
    expect((match.start, match.end), (0, 1));
    expect((match.startOf(1), match.endOf(1)), (-1, -1));
    expect((match.startOf(2), match.endOf(2)), (0, 1));
  });

  group('a match behind the start is kept', () {
    test('until a search begins behind it', () {
      final scanner = _scannerOf(['b', r'\Gc']);
      final line = ScannedLine()..start('acccbcb');
      expect(_find(scanner, line, 0), [0, (4, 5)]);
      expect(_find(scanner, line, 1), [1, (1, 2)]);
      expect(_find(scanner, line, 2), [1, (2, 3)]);
      expect(_find(scanner, line, 4), [0, (4, 5)]);
      expect(_find(scanner, line, 5), [1, (5, 6)]);
      expect(_find(scanner, line, 0), [0, (4, 5)]);
    });

    test('where it was tried counts, not where it starts', () {
      final scanner = _scannerOf([r'ab\Kc', 'c']);
      final line = ScannedLine()..start('xabc');
      expect(_find(scanner, line, 0), [0, (3, 4)]);
      expect(_find(scanner, line, 2), [1, (3, 4)]);
    });

    test('but one that is at the start of the next search', () {
      final scanner = _scannerOf([r'(?!\G)b']);
      final line = ScannedLine()..start('aab');
      expect(_find(scanner, line, 0), [0, (2, 3)]);
      expect(_find(scanner, line, 2), isNull);
    });

    test('for one line', () {
      final scanner = _scannerOf(['b']);
      final line = ScannedLine()..start('aab');
      expect(_find(scanner, line, 0), [0, (2, 3)]);
      line.start('aba');
      expect(_find(scanner, line, 0), [0, (1, 2)]);
      expect(_find(scanner, ScannedLine()..start('aaaab'), 0), [0, (4, 5)]);
    });

    test('also that there is none', () {
      final scanner = _scannerOf(['b', 'aa']);
      final line = ScannedLine()..start('aac');
      expect(_find(scanner, line, 1), isNull);
      expect(_find(scanner, line, 2), isNull);
      expect(_find(scanner, line, 0), [1, (0, 2)]);
    });

    test('for what the text is part of', () {
      final scanner = _scannerOf([r'b\z', r'b\n?$']);
      final line = ScannedLine()..start('ab');
      expect(_find(scanner, line, 0), [0, (1, 2)]);
      const open = SearchOptions(isTextEnd: false);
      expect(_find(scanner, line, 0, open), [1, (1, 2)]);
      expect(_find(scanner, line, 0), [0, (1, 2)]);
    });

    test('for whether the text begins there', () {
      final scanner = _scannerOf([r'(?<=\Aa)b', 'c']);
      final line = ScannedLine()..start('abc');
      const inside = SearchOptions(isTextStart: false);
      expect(_find(scanner, line, 0, inside), [1, (2, 3)]);
      expect(_find(scanner, line, 0), [0, (1, 2)]);
    });

    test('but not when it depends on the start', () {
      final scanner = _scannerOf([r'(?<=\Ga)b', 'c']);
      final line = ScannedLine()..start('aabc');
      expect(_find(scanner, line, 0), [1, (3, 4)]);
      expect(_find(scanner, line, 1), [0, (2, 3)]);
    });
  });

  test('one that begins with .* is tried where a line begins', () {
    final scanner = _scannerOf([r'.*(?<=^|b)c']);
    final line = ScannedLine()..start('xc\nabc');
    expect(_find(scanner, line, 1), [0, (3, 6)]);
    expect(_find(scanner, line, 4), [0, (4, 6)]);
  });

  test('the character before the second place', () {
    expect(_find(_scannerOf([r'(?<=\w)a']), 'ba', 0), [0, (1, 2)]);
    expect(_find(_scannerOf([r'(?<=\n)a', '^c']), 'bac', 0), isNull);
  });

  test('the start and the end of a word are not within it', () {
    expect(_find(_scannerOf([r'\bb']), 'a -b', 0), [0, (3, 4)]);
    expect(_find(_scannerOf([r'\b-']), 'a b-', 1), [0, (3, 4)]);
  });

  test('a pair is not divided, but where the search begins', () {
    expect(_find(_scannerOf(['[^a]']), 'a😀b', 0), [0, (1, 3)]);
    expect(_find(_scannerOf(['[^a]']), 'a😀b', 2), [0, (2, 3)]);
    expect(_find(_scannerOf(['b|(?=.b)']), 'a😀b', 0), [0, (1, 1)]);
    expect(_find(_scannerOf(['[^X]']), 'X\udfffX', 0), [0, (1, 2)]);
  });

  group('what stands behind a run', () {
    test('of blanks', () {
      expect(_find(_scannerOf([' a']), 'x  a', 0), [0, (2, 4)]);
      expect(_find(_scannerOf([r'\s+a', r'\s+b']), 'x \t b', 0), [1, (1, 5)]);
    });

    test('of several words', () {
      final scanner = _scannerOf([r'\w+\(', r'\w+=']);
      expect(_find(scanner, 'foo bar(', 0), [0, (4, 8)]);
      expect(_find(scanner, 'foo bar=', 0), [1, (4, 8)]);
      final line = ScannedLine()..start('foo(bar=');
      expect(_find(scanner, line, 5), [1, (5, 8)]);
      expect(_find(scanner, line, 1), [0, (1, 4)]);
      expect(_find(scanner, line, 4), [1, (4, 8)]);
    });

    test('is another in the next line', () {
      final scanner = _scannerOf([r'\w+\(', r'\w+=']);
      final line = ScannedLine()..start('foo(');
      expect(_find(scanner, line, 0), [0, (0, 4)]);
      line.start('foobar=');
      expect(_find(scanner, line, 0), [1, (0, 7)]);
    });

    test('at the end of the line, or a character that is not in ASCII', () {
      final scanner = _scannerOf([r'\w+é', r'\w+$']);
      expect(_find(scanner, 'fooé', 0), [0, (0, 4)]);
      expect(_find(scanner, 'foo', 0), [1, (0, 3)]);
    });

    test('with a look at what the run has', () {
      expect(_find(_scannerOf([r'(?!\()\w+\(']), 'foo(', 0), [0, (0, 4)]);
      expect(_find(_scannerOf([r'(?!o)\w+\(']), 'oofo(', 0), [0, (2, 5)]);
    });
  });

  test('what an absent function hides does not count', () {
    // The text ends before the `b`, so that there is none.
    final scanner = _scannerOf([r'(?~|b)(?!b)\O*']);
    expect(_find(scanner, 'bxb', 0), [0, (0, 0)]);
  });

  test('a match has the text of its groups', () {
    final line = ScannedLine()..start('xabc');
    final match = _scannerOf([r'(a)(b)?(x)?(?<=^(x)ab)']).find(line, 1)!;
    expect(
      [for (var i = 0; i < 5; i++) match.textOf(i, line.text)],
      [
        ...['ab', 'a', 'b', '', 'x'],
      ],
    );
  });

  group('a part of a line', () {
    test('ends where the line is cut, and only while it is', () {
      final line = ScannedLine()..start('foo bar');
      final scanner = _scannerOf([r'\w+$', 'bar']);
      expect(_find(scanner, line, 0), [0, (4, 7)]);
      line.cutAt(3, () {
        expect(_find(scanner, line, 0), [0, (0, 3)]);
        expect(_find(scanner, line, 1), [0, (1, 3)]);
        line.cutAt(1, () => expect(_find(scanner, line, 0), [0, (0, 1)]));
        expect(_find(scanner, line, 1), [0, (1, 3)]);
        expect(_find(scanner, line, 4), isNull);
      });
      expect(_find(scanner, line, 1), [0, (4, 7)]);
      expect(_find(_scannerOf([r'o\sb']), line, 0), [0, (2, 5)]);
    });

    test('has matches of its own', () {
      final line = ScannedLine()..start(' foo');
      final scanner = _scannerOf([r'\w+']);
      expect(_find(scanner, line, 0), [0, (1, 4)]);
      line.cutAt(3, () => expect(_find(scanner, line, 0), [0, (1, 3)]));
      expect(_find(scanner, line, 0), [0, (1, 4)]);
    });

    test('ends also after an error', () {
      final line = ScannedLine()..start('ab');
      expect(() => line.cutAt(1, () => throw StateError('')), throwsStateError);
      expect(_find(_scannerOf([r'b$']), line, 0), [0, (1, 2)]);
    });

    test('what is behind a word is not that of the line', () {
      final line = ScannedLine()..start('foo(');
      final scanner = _scannerOf([r'\w+(?=\()', r'o$']);
      expect(_find(scanner, line, 0), [0, (0, 3)]);
      line.cutAt(3, () => expect(_find(scanner, line, 0), [1, (2, 3)]));
      expect(_find(scanner, line, 1), [0, (1, 3)]);
    });

    test('has the steps of the line and costs some', () {
      final line = ScannedLine()..start('ab', steps: 1000);
      line.cutAt(1, () {});
      expect(line.stepsLeft, 1000 - ScannedLine.stepsOfCut);
      expect(line.stepsLeft, lessThan(1000));
      line.spend(2);
      expect(line.stepsLeft, 998 - ScannedLine.stepsOfCut);
      line.cutAt(1, line.giveUp);
      expect(line.isGivenUp, isTrue);
      expect(_find(_scannerOf(['a']), line, 0), isNull);
      line.start('ab');
      expect(_find(_scannerOf(['a']), line, 0), [0, (0, 1)]);
    });
  });

  group('the steps', () {
    final head = 'bcdefgh ';
    final text = '$head${'a' * 60}x';

    test('one expression that needs too many is left out', () {
      final scanner = _scannerOf([_hard('b'), 'x']);
      final line = ScannedLine()..start(text);
      expect(_find(scanner, line, head.length), [1, (68, 69)]);
      expect(line.isGivenUp, isFalse);
      // The word, the places on the way, and the `x`.
      const others = 61 + 60 + 1;
      expect(line.stepsLeft, Machine.defaultSteps - 10000000 - others);
      // It is tried again in the next line.
      line.start('b ab');
      expect(_find(scanner, line, 1), [0, (2, 4)]);
    });

    test('it stays out, also with another line between', () {
      final scanner = _scannerOf([_hard('b'), 'x']);
      final line = ScannedLine()..start(text);
      final other = ScannedLine();
      for (var at = head.length; at < head.length + 8; at++) {
        expect(_find(scanner, line, at), [1, (68, 69)]);
        other.start('b ab');
        expect(_find(scanner, other, 1), [0, (2, 4)]);
      }
      expect(line.isGivenUp, isFalse);
    });

    test('exactly', () {
      // A search makes one for each place that it passes, and one for each
      // character of a run whose end it does not know yet. The rest is what the
      // machine makes.
      for (final (pattern, text, searches) in [
        ('b', 'aaaa', [(0, 4 + 5), (0, 1), (1, 1)]),
        ('b', 'aaab', [(0, 4 + 3 + 1), (0, 1), (1, 1), (3, 1)]),
        ('b', '----b', [(0, 1 + 4 + 1), (1, 1), (4, 1)]),
        ('b', '----', [(0, 5), (0, 1), (1, 1)]),
        // Only at the start of a word is it tried.
        (r'\bb', 'abbb', [(0, 4 + 5)]),
        (r'\bb', 'bbbé', [(1, 2 + 4)]),
        // Such a one is looked for again each time. What is known of the word is
        // not, from whichever side it is found.
        (r'[a-z](?<=\Gq)', 'aaaaa', [(4, 1 + 2), (2, 2 + 4), (0, 2 + 6)]),
        (r'[a-z](?<=\Gq)', 'aaaaa', [(0, 5 + 6), (2, 4), (4, 2)]),
        (r'[a-z](?<=\Gq)', 'aa  aa', [(0, 6 + 7), (0, 6 + 7), (5, 2)]),
        // It is tried in the word with the right character behind it only.
        (r'\w+=', 'aaa bb=', [(0, 6 + 4 + 3)]),
        ('[^a]b', 'a😀b', [(0, 1 + 1 + 3)]),
      ]) {
        final scanner = _scannerOf([pattern]);
        final line = ScannedLine()..start(text, steps: 1000);
        var left = 1000;
        for (final (start, steps) in searches) {
          _find(scanner, line, start);
          expect(left - line.stepsLeft, steps, reason: '$pattern, $start');
          left = line.stepsLeft;
        }
      }
    });

    test('the last one', () {
      final line = ScannedLine();
      expect(line.isGivenUp, isTrue, reason: 'It has no text yet');
      for (final (steps, isGivenUp) in [(9, true), (10, false)]) {
        line.start('aaaa', steps: steps);
        expect(_find(_scannerOf(['b']), line, 0), isNull);
        expect(line.isGivenUp, isGivenUp);
      }
    });

    test('a match that is kept goes when its expression has given up', () {
      final scanner = _scannerOf([
        r'\G(?:a|aa|aaa)*[bc](?<=a.)|x',
        'y|x',
        'nothing',
      ]);
      final line = ScannedLine()..start('bcd ${'a' * 60}x');
      expect(_find(scanner, line, 0), [0, (64, 65)]);
      expect(_find(scanner, line, 3), [0, (64, 65)]);
      expect(_find(scanner, line, 4), [1, (64, 65)]);
      expect(_find(scanner, line, 5), [1, (64, 65)]);
    });

    test('a line has so many', () {
      final scanner = _scannerOf([
        for (final letter in 'bcdefgh'.split('')) _hard(letter),
        'x',
      ]);
      final line = ScannedLine()..start(text);
      expect(_find(scanner, line, head.length), isNull);
      expect(line.isGivenUp, isTrue);
      expect(_find(scanner, line, 68), isNull);
      line.start(text);
      expect(line.isGivenUp, isFalse);
      expect(_find(scanner, line, 68), [7, (68, 69)]);
    });

    test('a long word or many blanks take few for each match', () {
      for (final (pattern, letter) in [('[a-z]', 'a'), (r'\s', ' ')]) {
        final scanner = _scannerOf([pattern]);
        final line = ScannedLine()..start(letter * 1000, steps: 5000);
        for (var at = 0; at < 1000; at++) {
          expect(_find(scanner, line, at), [0, (at, at + 1)]);
        }
        line.start(letter * 1000, steps: 5000);
        for (var at = 999; at >= 0; at--) {
          expect(_find(scanner, line, at), [0, (at, at + 1)]);
        }
      }
    });

    test('the way to a match counts', () {
      final scanner = _scannerOf([r'(?<=\Gq)b|b']);
      final line = ScannedLine()..start('${'- ' * 50}b', steps: 700);
      final found = [
        for (var at = 0; at < 10; at++) _find(scanner, line, at)?[1],
      ];
      // Each search passes about 100 places and finds the ends of 50 runs.
      expect(found.take(3), everyElement((100, 101)));
      expect(found.last, isNull);
      expect(line.isGivenUp, isTrue);
    });

    test('the way to the end of the line counts, and to that of a word', () {
      final line = ScannedLine()..start('- ' * 50, steps: 700);
      final scanner = _scannerOf([r'(?<=\Gq)b|b']);
      expect(_find(scanner, line, 0), isNull);
      expect(line.isGivenUp, isFalse);
      for (var at = 1; at < 10; at++) {
        expect(_find(scanner, line, at), isNull);
      }
      expect(line.isGivenUp, isTrue);

      line.start('a' * 1000, steps: 900);
      expect(_find(_scannerOf(['[a-z]']), line, 0), [0, (0, 1)]);
      expect(line.isGivenUp, isTrue);
    });

    test('the caller says how many', () {
      final scanner = _scannerOf(['x']);
      final line = ScannedLine()..start('a' * 100, steps: 250);
      final found = [for (var i = 0; i < 4; i++) _find(scanner, line, i)];
      expect(found, everyElement(isNull));
      expect(line.isGivenUp, isFalse, reason: 'What is known costs little');
      line.start('ab' * 100, steps: 150);
      expect(_find(_scannerOf(['[ab]c']), line, 0), isNull);
      line.start('${'ab' * 100}c', steps: 150);
      expect(_find(_scannerOf(['[ab]*+(?=d)|c']), line, 0), isNull);
      expect(line.isGivenUp, isTrue);
    });
  });

  test('letters with the same expressions share what is behind a word', () {
    final line = ScannedLine()..start('abcdef ghijkl mnopq fo');
    final scanner = _scannerOf([r'[a-z]+\(', 'fo+', r'\d']);
    expect(scanner.find(line, 0)!.index, 1);
    // One for the start of the line. Where a word begins and within a word one for `f`
    // and one for all other letters. The blanks, where nothing can match, have another.
    expect(scanner.listsBehindRuns, 6);
  });

  test('a letter and a blank with the same expressions share nothing', () {
    // What stands behind the word or the blanks is another thing for each. In both
    // lines it is a `(`, first behind blanks and then behind a word.
    final scanner = _scannerOf([r'a\(|\s=']);
    expect(scanner.find(ScannedLine()..start('b ('), 0), isNull);
    expect(scanner.find(ScannedLine()..start('b a('), 0)!.start, 2);
  });

  test('where nothing can begin there is only one list', () {
    final scanner = _scannerOf([r'\d']);
    expect(scanner.find(ScannedLine()..start('ab cd ef'), 0), isNull);
    expect(scanner.listsBehindRuns, 1);
  });
}
