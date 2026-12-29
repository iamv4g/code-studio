import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar/line_state.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:test/test.dart';

import '../grammar_repository.dart';

typedef _Json = Map<String, Object?>;

Grammar _grammarOf(List<_Json> patterns, [_Json more = const {}]) {
  final grammar = RawGrammar({'scopeName': 's', 'patterns': patterns, ...more});
  return Grammar(grammar, GrammarRepository([grammar]));
}

/// The tokens of [line], each as its text and the scopes within the file's.
String _of(TokenizedLine result, String line) => [
  for (final (index, token) in result.tokens.indexed)
    [
      line.substring(
        token.start,
        index + 1 < result.tokens.length
            ? result.tokens[index + 1].start
            : line.length,
      ),
      ...token.scope.names.skip(1),
    ].join(':'),
].join('|');

List<String> _lines(Grammar grammar, List<String> lines) {
  final result = <String>[];
  LineState? state;
  for (final line in lines) {
    final found = grammar.tokenizeLine(line, state);
    expect(found.isGivenUp, isFalse);
    result.add(_of(found, line));
    state = found.state;
  }
  return result;
}

String _line(List<_Json> patterns, String line, [_Json more = const {}]) =>
    _lines(_grammarOf(patterns, more), [line]).single;

void main() {
  test('a line without a match is one token', () {
    expect(_line([], 'ab'), 'ab');
    expect(_line([], ''), '');
    expect(
      _line([
        {'match': r'\n', 'name': 'n'},
      ], 'a'),
      'a',
    );
    expect(
      _line([
        {'match': r'\n', 'name': 'n'},
      ], ''),
      '',
    );
    expect(
      _line([
        {'match': r'a\n', 'name': 'n'},
      ], 'ba'),
      'b|a:n',
    );
  });

  test('a grammar without a name is unknown', () {
    final grammar = Grammar(
      const RawGrammar({'patterns': []}),
      GrammarRepository(const []),
    );
    expect(grammar.tokenizeLine('', null).tokens.single.scope.names, [
      'unknown',
    ]);
  });

  test(r'\A and \G match only where they should', () {
    final grammar = _grammarOf([
      {'match': r'\Aa', 'name': 'first'},
      {
        'begin': r'\(',
        'end': r'\)',
        'name': 'p',
        'patterns': [
          {'match': r'\Gb', 'name': 'g'},
        ],
      },
      {
        'begin': r'<\n',
        'end': '>',
        'patterns': [
          {'match': r'\Gb', 'name': 'g'},
        ],
      },
    ]);
    expect(_lines(grammar, ['aa(bb)', 'a<', 'b>']), [
      'a:first|a|(:p|b:p:g|b:p|):p',
      'a|<',
      'b:g|>',
    ]);
  });

  test(r'after a block, \G is where it was before', () {
    final pattern = {
      'begin': 'a',
      'end': 'z',
      'patterns': [
        {'begin': r'\Gb', 'end': r'(?<=b)', 'name': 'b'},
        {'match': r'\Gc', 'name': 'c'},
      ],
    };
    expect(_line([pattern], 'abc'), 'a|b:b|c');
  });

  group('captures', () {
    test('stand within each other', () {
      final pattern = {
        'match': '((a)b)(c)d',
        'name': 'n',
        'captures': {
          '1': {'name': 'one'},
          '2': {'name': 'two'},
          '3': {'name': 'three'},
        },
      };
      expect(
        _line([pattern], 'xabcdx'),
        'x|a:n:one:two|b:n:one|c:n:three|d:n|x',
      );
    });

    test('without a name still end a token', () {
      final pattern = {
        'match': 'a(b)c',
        'captures': {'1': <String, Object?>{}},
      };
      expect(_line([pattern], 'abc'), 'a|bc');
    });

    test('of groups that are not there are left out', () {
      final pattern = {
        'match': '(a)?(b)(?=x(c))',
        'captures': {
          '1': {'name': 'one'},
          '2': {'name': 'two'},
          '3': {'name': 'behind'},
          '4': {'name': 'none'},
        },
      };
      expect(_line([pattern], 'bxc'), 'b:two|xc');
      pattern['captures'] = {
        '4': {'name': 'none'},
      };
      expect(_line([pattern], 'bxc'), 'b|xc');
    });

    test('count right behind the match, but not further on', () {
      final pattern = {
        'match': 'a(?=(b))',
        'name': 'n',
        'captures': {
          '1': {'name': 'next'},
        },
      };
      expect(_line([pattern], 'abc'), 'a:n|b:n:next|c');
    });

    test('can have patterns, which see nothing behind them', () {
      final pattern = {
        'match': '(ab)(b)',
        'name': 'n',
        'captures': {
          '1': {
            'name': 'one',
            'contentName': 'content',
            'patterns': [
              {'match': r'a(?=bb)', 'name': 'too far'},
              {'match': r'\Aa', 'name': 'first'},
              {'match': r'b$', 'name': 'last'},
              {'match': r'b\n', 'name': 'too far'},
            ],
          },
        },
      };
      expect(_lines(_grammarOf([pattern]), ['abb', 'abb']), [
        'a:n:one:content:first|b:n:one:content:last|b:n',
        'a:n:one:content|b:n:one:content:last|b:n',
      ]);
      // Only what stands at the start of the line is first.
      expect(
        _line([pattern], 'xabb'),
        'x|a:n:one:content|b:n:one:content:last|b:n',
      );
    });

    test('with patterns do not have the names around them', () {
      final pattern = {
        'match': '((a)b)',
        'captures': {
          '1': {'name': 'one'},
          '2': {
            'name': 'two',
            'patterns': [
              {'match': 'x'},
            ],
          },
        },
      };
      expect(_line([pattern], 'ab'), 'a:two|b:one');
    });

    test('a block in one ends with it', () {
      final grammar = _grammarOf([
        {
          'match': '(ab)c',
          'captures': {
            '1': {
              'patterns': [
                {'begin': 'a', 'end': 'x', 'name': 'block'},
              ],
            },
          },
        },
      ]);
      expect(_lines(grammar, ['abc', 'c']), ['a:block|b:block|c', 'c']);
    });

    test('leave out a block that has only missing patterns, in each order', () {
      // Upstream gives `x:B|a:B:A` for the first order and `xa` for the second,
      // so that the scenario `textmateLines` does not make such a block.
      const a = {'include': '#A'};
      const b = {'include': '#B'};
      const names = {
        'repository': {
          'A': {
            'begin': 'a',
            'end': 'b',
            'name': 'A',
            'captures': {
              '0': {
                'patterns': [b],
              },
            },
            'patterns': [
              {'include': '#missing'},
            ],
          },
          'B': {
            'begin': 'x',
            'end': 'c',
            'name': 'B',
            'patterns': [a],
          },
        },
      };
      expect(_line([a, b], 'xa', names), 'xa');
      expect(_line([b, a], 'xa', names), 'xa');
    });

    test('the search goes on in the whole line', () {
      final word = {'match': r'\w+$', 'name': 'word'};
      final pattern = {
        'match': '(a+) ',
        'captures': {
          '1': {
            'patterns': [word],
          },
        },
      };
      expect(_line([pattern, word], 'aa bbb'), 'aa:word| |bbb:word');
    });
  });

  group('a rule that does not advance', () {
    test('ends the line when it began here', () {
      final block = {'begin': '(?=a)', 'end': '(?=a)', 'name': 'n'};
      final grammar = _grammarOf([block]);
      expect(_lines(grammar, ['xab', 'a']), ['x|ab:n', 'a:n']);
      final content = {...block, 'contentName': 'c'};
      expect(_line([content], 'ab'), 'ab:n');
    });

    test('ends the line when it began here twice', () {
      for (final end in ['end', 'while']) {
        final block = {
          'begin': '(?=a)',
          end: 'x',
          'name': 'n',
          'patterns': [
            {'include': r'$self'},
          ],
        };
        expect(_line([block], 'ab'), 'ab:n');
      }
    });

    test('ends a group with a block that ends where it begins', () {
      expect(
        _line([
          {
            'match': '(a)(bb)',
            'captures': {
              '2': {
                'begin': 'x',
                'end': '(?=b)',
                'name': 'n',
                'patterns': [
                  {'match': 'b', 'name': 'b'},
                ],
              },
            },
          },
        ], 'abb'),
        'a|bb:n',
      );
    });

    test('counts also where the end of a block has the block again', () {
      expect(
        _line([
          {
            'begin': '(?=a)',
            'end': 'a',
            'name': 'n',
            'endCaptures': {
              '0': {
                'name': 'e',
                'patterns': [
                  {'include': r'$self'},
                ],
              },
            },
          },
        ], 'ab'),
        'a:n:e|b',
      );
    });

    test('ends the line when it is one expression', () {
      final empty = {'match': '(?=b)', 'name': 'n'};
      expect(_lines(_grammarOf([empty]), ['ab', 'ab']), ['a|b', 'a|b']);
      final block = {
        'begin': 'a',
        'end': 'x',
        'name': 'n',
        'patterns': [empty],
      };
      // It ends the block, too.
      expect(_lines(_grammarOf([block]), ['abb', 'c']), ['a:n|bb', 'c']);
    });

    test('can end if it began elsewhere', () {
      final block = {'begin': 'a', 'end': '(?=b)|^', 'name': 'n'};
      final grammar = _grammarOf([
        block,
        {'match': 'b', 'name': 'b'},
      ]);
      expect(_lines(grammar, ['acb', 'a', 'b']), ['a:n|c:n|b:b', 'a:n', 'b:b']);
    });
  });

  group('while', () {
    test('the outermost rule that does not go on ends all in it', () {
      Map<String, Object?> quote(String sign, List<_Json> patterns) => {
        'begin': '^$sign|\\G$sign',
        'while': '(?:^|\\G)($sign)',
        'name': 'q$sign',
        'contentName': 'in',
        'whileCaptures': {
          '1': {'name': 'sign'},
        },
        'patterns': patterns,
      };
      final grammar = _grammarOf([
        quote('>', [
          quote('!', const []),
          {'match': r'\Gx', 'name': 'x'},
        ]),
      ]);
      expect(_lines(grammar, ['>!a', '>!a', '>x', '>!b', '!a']), [
        '>:q>|!:q>:in:q!|a:q>:in:q!:in',
        '>:q>:in:sign|!:q>:in:q!:in:sign|a:q>:in:q!:in',
        '>:q>:in:sign|x:q>:in:x',
        '>:q>:in:sign|!:q>:in:q!|b:q>:in:q!:in',
        '!a',
      ]);
    });

    test('can have something of the start in it', () {
      final grammar = _grammarOf([
        {'begin': r'^(\W)', 'while': r'^\1', 'name': 'n'},
      ]);
      expect(_lines(grammar, ['*a', '*b', '+c', '*']), [
        '*:n|a:n',
        '*:n|b:n',
        '+:n|c:n',
        '*:n',
      ]);
      final other = _grammarOf([
        {'begin': r'^x(\W)', 'while': r'^\1', 'name': 'n'},
      ]);
      expect(_lines(other, ['x*', '*b', '+']), ['x*:n', '*:n|b:n', '+']);
    });
  });

  test('an end can have something of the start in it', () {
    final grammar = _grammarOf([
      {
        'begin': r'"(\W*)"',
        'end': r'(\1)!',
        'name': 'n',
        'endCaptures': {
          '1': {'name': 'e'},
        },
      },
    ]);
    expect(_lines(grammar, ['"*"a!', '**!']), ['"*":n|a!:n', '*:n|*:n:e|!:n']);
  });

  test('a grammar can ask for the start of the file and of the search', () {
    // A search has a start only within a rule that began there.
    expect(
      _line([
        {'match': r'\Ga', 'name': 'n'},
      ], 'a'),
      'a',
    );
    expect(
      _line([
        {'match': 'a', 'name': 'a'},
        {'match': r'(?<=\Aa)b', 'name': 'b'},
      ], 'ab'),
      'a:a|b',
    );
    // What is empty does not leave the start.
    expect(
      _line([
        {
          'begin': '(?=a)',
          'end': 'b',
          'patterns': [
            {'match': r'\Aa', 'name': 'first'},
          ],
        },
      ], 'aa'),
      'a:first|a',
    );
    final grammar = _grammarOf([
      {
        'begin': r'x\n',
        'end': 'z',
        'name': 'n',
        'patterns': [
          {'match': r'\Ay', 'name': 'file'},
          {'match': r'\Gy', 'name': 'search'},
        ],
      },
    ]);
    expect(_lines(grammar, ['x', 'yy']), ['x:n', 'y:n:search|y:n']);
  });

  group('injections', () {
    List<_Json> block() => [
      {
        'begin': r'\(',
        'end': r'\)',
        'name': 'p',
        'patterns': [
          {'match': 'ab', 'name': 'own'},
        ],
      },
    ];
    String injected(Map<String, String> sources, String line) => _line(
      block(),
      line,
      {
        'injections': {
          for (final MapEntry(key: selector, value: source) in sources.entries)
            selector: {
              'patterns': [
                {'match': source, 'name': source},
              ],
            },
        },
      },
    );

    test('are only where the scopes match', () {
      expect(injected({'p': 'x'}, 'x(x)'), 'x|(:p|x:p:x|):p');
      expect(injected({'x, p': 'x'}, 'x(x)'), 'x|(:p|x:p:x|):p');
    });

    test('win when they come first, or with L:', () {
      expect(injected({'p': 'a'}, '(ab)'), '(:p|ab:p:own|):p');
      expect(injected({'L:p': 'a'}, '(ab)'), '(:p|a:p:a|b:p|):p');
      expect(injected({'L:p': 'b'}, '(ab)'), '(:p|ab:p:own|):p');
      expect(injected({'R:p': '.a'}, '(xab)'), '(:p|xa:p:.a|b:p|):p');
      expect(injected({'p': 'x'}, '(xb)'), '(:p|x:p:x|b:p|):p');
      expect(injected({'p': 'a'}, '(xab)'), '(:p|x:p|ab:p:own|):p');
      expect(injected({'L:p': 'a'}, '(xab)'), '(:p|x:p|a:p:a|b:p|):p');
    });

    test('the first of them wins, those with L: before all', () {
      expect(injected({'p': 'x', 's': 'x.'}, '(xy)'), '(:p|x:p:x|y:p|):p');
      expect(injected({'p': 'x', 'L:s': 'x.'}, '(xy)'), '(:p|xy:p:x.|):p');
      expect(injected({'R:p': 'x', 's': 'x.'}, '(xy)'), '(:p|xy:p:x.|):p');
      expect(injected({'p': 'x', 's': 'x.'}, '(-xy)'), '(:p|-:p|x:p:x|y:p|):p');
      // One further on does not count, whatever its sign.
      expect(injected({'L:p': 'y', 's': 'x'}, '(xy)'), '(:p|x:p:x|y:p:y|):p');
      // The L: is that of the one that is found.
      expect(injected({'L:p': 'b', 's': 'a'}, '(ab)'), '(:p|ab:p:own|):p');
    });

    test('that are blocks do not throw', () {
      // Upstream does: it takes their end for that of the rule at work.
      final grammar = _grammarOf(block(), {
        'injections': {
          's': {'begin': 'b', 'end': 'e'},
        },
      });
      expect(_lines(grammar, ['xe(e)', 'e']), ['x|e|(:p|e:p|)', 'e']);
      final empty = _grammarOf(block(), {
        'injections': {
          's': {'begin': 'b', 'end': '(?=e)'},
        },
      });
      expect(_lines(empty, ['xe(', '(e(']), ['x|e(', '(:p|e(']);
    });
  });

  group('too much work', () {
    test('keeps what was found, and the next line begins as this one', () {
      final grammar = _grammarOf([
        {'begin': 'b', 'end': 'e', 'name': 'n'},
        {'match': 'a', 'name': 'a'},
        {'match': '(?:x+x+)+y', 'name': 'x'},
      ]);
      final line = 'ab${'x' * 5}ey${'x' * 40}';
      final before = grammar.tokenizeLine('a', null).state;
      final result = grammar.tokenizeLine(line, before, steps: 1000);
      expect(result.isGivenUp, isTrue);
      expect(_of(result, line), 'a:a|b:n|xxxxx:n|ey${'x' * 40}:n');
      expect(result.state, same(before));
      expect(grammar.tokenizeLine('a', result.state).isGivenUp, isFalse);

      final first = grammar.tokenizeLine('y${'x' * 40}', null, steps: 1000);
      expect(_of(first, 'yx'), 'yx');
      expect(first.state.equals(before), isTrue);
    });

    test('is a group that has its own rule in it', () {
      final grammar = _grammarOf([
        {
          'match': '(a+)',
          'name': 'n',
          'captures': {
            '1': {
              'patterns': [
                {'include': r'$self'},
              ],
            },
          },
        },
      ]);
      final result = grammar.tokenizeLine('xaab', null);
      expect(result.isGivenUp, isTrue);
      expect(grammar.tokenizeLine('b', result.state).isGivenUp, isFalse);
    });

    test('is not a group within many others', () {
      final grammar = _grammarOf([
        {
          'match': r'\((.*)\)',
          'captures': {
            '1': {
              'patterns': [
                {'include': r'$self'},
              ],
            },
          },
        },
        {'match': 'a', 'name': 'a'},
      ]);
      final line = '${'(' * 199}a${')' * 199}';
      final result = grammar.tokenizeLine(line, null);
      expect(result.isGivenUp, isFalse);
      expect(result.tokens.any((token) => token.scope.name == 'a'), isTrue);
      expect(grammar.tokenizeLine('($line)', null).isGivenUp, isFalse);
      expect(grammar.tokenizeLine('(($line))', null).isGivenUp, isTrue);
    });

    test('is a scope for each of very many injections', () {
      Grammar grammar() => _grammarOf(
        [
          {
            'begin': r'\(',
            'end': r'\)',
            'name': 'p',
            'patterns': [
              {'include': r'$self'},
            ],
          },
        ],
        {
          'injections': {
            'q': {'patterns': <Object?>[]},
          },
        },
      );
      expect(grammar().tokenizeLine('(' * 1000, null).isGivenUp, isFalse);
      expect(grammar().tokenizeLine('(' * 20000, null).isGivenUp, isTrue);
      // Two steps for each name of the 1000 scopes, which have 500500.
      final result = grammar().tokenizeLine('(' * 1000, null, steps: 900000);
      expect(result.isGivenUp, isTrue);
    });

    test('is a long name or a long end for each of many', () {
      bool isGivenUp(_Json pattern) =>
          _grammarOf([pattern]).tokenizeLine('a' * 3000, null).isGivenUp;

      expect(isGivenUp({'match': 'a(?=(.*))', 'name': r'$1'}), isFalse);
      expect(isGivenUp({'match': 'a(?=(.*))', 'name': r'$1' * 40}), isTrue);
      final short = _grammarOf([
        {'match': 'a(x)?', 'name': r'$1' * 40},
      ]);
      TokenizedLine found(int steps) =>
          short.tokenizeLine('a' * 1000, null, steps: steps);
      expect(found(120000).isGivenUp, isTrue);
      expect(found(300000).isGivenUp, isFalse);
      _Json block(String end) => {
        'begin': 'a(?=(.*))',
        'end': end,
        'patterns': [
          {'include': r'$self'},
        ],
      };
      expect(isGivenUp(block('b')), isFalse);
      expect(isGivenUp(block(r'b\1')), isTrue);
    });
  });

  test('a group for each character does not make a line long', () {
    // The run of characters is not looked for again after each.
    final grammar = _grammarOf([
      {
        'match': r'\w',
        'captures': {
          '0': {
            'patterns': [
              {'match': 'b', 'name': 'b'},
            ],
          },
        },
      },
    ]);
    final line = '${'a' * 20000}b';
    final result = grammar.tokenizeLine(line, null, steps: 4000000);
    expect(result.isGivenUp, isFalse);
    expect(result.tokens.last.scope.name, 'b');
  });
}
