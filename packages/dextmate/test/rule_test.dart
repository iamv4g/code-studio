import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/regex/machine.dart';
import 'package:dextmate/src/regex/scanner.dart';
import 'package:dextmate/src/rule.dart';
import 'package:test/test.dart';

/// Grammars by their scopes. The first one is that of the file.
class _Repository(final Map<String, Map<String, Object?>> grammars)
    implements IGrammarRepository {
  final List<String> injected = [];
  final Set<String> read = {};

  @override
  bool has(String scopeName) => grammars.containsKey(scopeName);

  @override
  RawGrammar? lookup(String scopeName) {
    read.add(scopeName);
    final json = grammars[scopeName];
    return json == null ? null : RawGrammar({'scopeName': scopeName, ...json});
  }

  @override
  List<String> injections(String scopeName) =>
      scopeName == grammars.keys.first ? injected : const [];
}

Map<String, Object?> _include(String name) => {'include': name};
Map<String, Object?> _match(String source) => {'match': source};
Map<String, Object?> _patterns(List<Object?> patterns) => {
  'patterns': patterns,
};

RuleFactory _factoryOf(_Repository repository) => RuleFactory(
  repository,
  ExpressionCache(),
  repository.lookup(repository.grammars.keys.first)!,
);

Rule _rootOf(Map<String, Object?> grammar, [Map<String, Object?>? other]) =>
    _factoryOf(
      _Repository({
        'a': grammar,
        if (other != null) 'b': other.cast<String, Object?>(),
      }),
    ).root;

/// What [rule] looks for. The end of a rule is in brackets.
String _of(Rule rule, [String? end]) => _sources(rule.compile(end));

String _sources(CompiledRule rule) => [
  for (final RulePattern(:source, :rule) in rule.patterns)
    rule == null ? '[${source.text}]' : source.text,
].join(' ');

/// The rule that the expression [source] begins.
Rule _begun(Rule rule, String source) => rule
    .compile()
    .patterns
    .firstWhere((pattern) => pattern.source.text == source)
    .rule!;

void main() {
  group('RegExpSource', () {
    test(r'\z is not the end of a line', () {
      const end = r'$(?!\n)(?<!\n)';
      expect(RegExpSource(r'a\z').text, 'a$end');
      expect(RegExpSource(r'\z|b\z').text, '$end|b$end');
      expect(RegExpSource(r'\\z\Z\\\z').text, r'\\z\Z\\' + end);
      expect(RegExpSource('\\\n\\z').text, '\\\n$end');
      expect(RegExpSource(r'\Az').text, r'\Az');
    });

    test('has what groups have matched', () {
      ScanMatch find(String pattern, String text) {
        final rule = _rootOf(_patterns([_match(pattern)]));
        final line = ScannedLine()..start(text);
        return rule.compile().find(line, 0, const SearchOptions())!.match;
      }

      final match = find(r'(a.)(x)?', 'a*');
      final source = RegExpSource(r'\1|\2|\3|\0|\99999999999999999999999');
      expect(source.hasBackReferences, isTrue);
      expect(source.resolveBackReferences('a*', match), r'a\*|||a\*|');
      expect(RegExpSource(r'\w\k<a>').hasBackReferences, isFalse);
      expect(RegExpSource(r'\0').hasBackReferences, isTrue);
      expect(RegExpSource(r'\9').hasBackReferences, isTrue);
      // What stands beside the digits.
      expect(RegExpSource(r'\/\:').hasBackReferences, isFalse);
    });
  });

  test('an expression that is not valid is left out', () {
    final rule = _rootOf(_patterns([_match('a('), _match('b')]));
    expect(_of(rule), 'b');
    final line = ScannedLine()..start('ab');
    final found = rule.compile().find(line, 0, const SearchOptions())!;
    expect((found.match.index, found.rule), (0, _begun(rule, 'b')));
    expect(rule.compile().find(line, 2, const SearchOptions()), isNull);
  });

  test('the same source is one expression', () {
    final cache = ExpressionCache();
    expect(cache.of('a'), same(cache.of('a')));
    expect(cache.of('('), isNull);
  });

  group('patterns', () {
    test('includes stand for what they name', () {
      final root = _rootOf(
        {
          ..._patterns([
            _match('1'),
            _include('#two'),
            _include('b'),
            _include('b#five'),
          ]),
          'repository': {
            'two': _patterns([_match('2'), _include('#three')]),
            'three': _include('#four'),
            'four': _match('3'),
          },
        },
        {
          ..._patterns([_match('4')]),
          'repository': {'five': _match('5')},
        },
      );
      expect(_of(root), '1 2 3 4 5');
      expect(root.name.source, 'a');
    });

    test('a grammar can include itself', () {
      final root = _rootOf(
        _patterns([
          _include(r'$self'),
          {
            'begin': '1',
            'end': '2',
            ..._patterns([_include(r'$self')]),
          },
          _include(r'$base'),
          _include('b'),
        ]),
        _patterns([
          _match('3'),
          _include('b'),
          {
            'begin': '4',
            'end': '5',
            ..._patterns([_include(r'$base')]),
          },
          {
            'begin': '6',
            'end': '7',
            ..._patterns([_include(r'$self')]),
          },
        ]),
      );
      expect(_of(root), '1 3 4 6');
      expect(_of(_begun(root, '1')), '[2] 1 3 4 6');
      expect(_of(_begun(root, '4')), '[5] 1 3 4 6');
      expect(_of(_begun(root, '6')), '[7] 3 4 6');
      expect(_begun(_begun(root, '1'), '1'), same(_begun(root, '1')));
      expect(_begun(_begun(root, '6'), '6'), same(_begun(root, '6')));
    });

    test('the same rule counts once, and the same source of two twice', () {
      final root = _rootOf({
        ..._patterns([
          _include('#x'),
          _match('1'),
          _include('#x'),
          _include('#y'),
        ]),
        'repository': {
          'x': _match('1'),
          'y': _patterns([_include('#x'), _match('2')]),
        },
      });
      expect(_of(root), '1 1 2');
    });

    test('a rule is left out when all of its patterns are missing', () {
      Map<String, Object?> block(String begin, List<Object?> patterns) => {
        'begin': begin,
        'end': 'e',
        ..._patterns(patterns),
      };
      final root = _rootOf({
        ..._patterns([
          block('1', [_include('#no')]),
          block('2', [_include('#no'), _match('x')]),
          block('3', []),
          block('4', [_include('#gone')]),
          block('5', [_include('#loop')]),
          block('6', [_include('c')]),
          block('7', [_include('b')]),
          block('8', [_include('b#no')]),
          block('9', [_include('c#no')]),
          {
            'begin': 'w',
            'while': 'x',
            ..._patterns([_include('#no')]),
          },
          _match('m'),
        ]),
        'repository': {
          'gone': _patterns([_include('#no'), _include('b#no')]),
          'loop': _patterns([_include('#loop')]),
        },
      }, _patterns([_include('#no')]));
      // Upstream leaves out 7 too, because it reads all grammars.
      expect(_of(root), '2 3 5 7 m');
    });

    test('another grammar is read only when a line reaches it', () {
      final repository = _Repository({
        'a': _patterns([
          {
            'begin': '1',
            'end': '2',
            ..._patterns([_include('b')]),
          },
        ]),
        'b': _patterns([_match('3')]),
      });
      final root = _factoryOf(repository).root;
      expect(_of(root), '1');
      expect(repository.read, {'a'});
      expect(_of(_begun(root, '1')), '[2] 3');
      expect(repository.read, {'a', 'b'});
    });
  });

  group('a block', () {
    BeginEndRule block(Map<String, Object?> more) => _begun(
      _rootOf(
        _patterns([
          {
            'begin': 'b',
            'end': 'e',
            ..._patterns([_match('m')]),
            ...more,
          },
        ]),
      ),
      'b',
    ) as BeginEndRule;

    test('looks for its end first, or last', () {
      expect(_of(block({})), '[e] m');
      expect(_of(block({'applyEndPatternLast': 1})), 'm [e]');
      expect(_of(block({'end': null})), '[] m');
      final rule = block({});
      expect(rule.compile('x'), same(rule.compile()));
    });

    test('has an end with something of its start', () {
      final rule = block({'end': r'\1'});
      expect(rule.endHasBackReferences, isTrue);
      expect(block({}).endHasBackReferences, isFalse);
      expect(_of(rule, 'x'), '[x] m');
      expect(rule.compile('x'), same(rule.compile('x')));
      // An injection has none. In upstream this throws.
      expect(_of(rule), 'm');
    });

    test('keeps the last ends', () {
      final rule = block({'end': r'\1'});
      final first = rule.compile('0');
      final second = rule.compile('1');
      for (var i = 2; i < 32; i++) {
        rule.compile('$i');
      }
      expect(rule.compile('0'), same(first));
      rule.compile('32');
      expect(rule.compile('0'), same(first));
      expect(rule.compile('1'), isNot(same(second)));
    });

    test('has names and captures', () {
      final rule = block({
        'name': 'n',
        'contentName': 'c',
        'beginCaptures': {
          '1': {
            'name': 'x',
            'contentName': 'y',
            ..._patterns([_match('p')]),
          },
          '2': {'name': 'z', 'match': 'q'},
        },
        'endCaptures': {
          '0': {..._patterns([]), 'match': 'r'},
        },
      });
      expect((rule.name.source, rule.contentName.source), ('n', 'c'));
      final [first, second] = rule.beginCaptures;
      expect((first.group, first.name.source), (1, 'x'));
      expect(first.contentName.source, 'y');
      expect(_of(first.rule!), 'p');
      expect((second.group, second.rule), (2, null));
      expect(_of(rule.endCaptures.single.rule!), 'r');
    });

    test('can go on as long as lines match', () {
      BeginWhileRule rule(String source) => _begun(
        _rootOf(
          _patterns([
            {
              'begin': 'b',
              'while': source,
              'end': 'e',
              ..._patterns([_match('m')]),
              'whileCaptures': {
                '1': {'name': 'w'},
              },
            },
          ]),
        ),
        'b',
      ) as BeginWhileRule;
      final plain = rule('w');
      expect(_of(plain), 'm');
      expect(_sources(plain.compileWhile()), '[w]');
      expect(plain.compileWhile('x'), same(plain.compileWhile()));
      expect(plain.beginCaptures, isEmpty);
      expect(plain.whileCaptures.single.name.source, 'w');
      expect(plain.whileHasBackReferences, isFalse);

      final other = rule(r'\1');
      expect(other.whileHasBackReferences, isTrue);
      expect(_sources(other.compileWhile('x')), '[x]');
      expect(other.compileWhile('x'), same(other.compileWhile('x')));
      expect(_of(other, 'x'), 'm');
    });
  });

  group('injections', () {
    test('come from the grammar and from others', () {
      final repository = _Repository({
        'a': {
          ..._patterns([_match('1')]),
          'injections': {'x': _match('2'), 'L:y': _patterns([])},
        },
        'b': {
          'injectionSelector': 'z',
          ..._patterns([
            {
              'begin': '3',
              'end': '4',
              ..._patterns([_include(r'$base'), _include('b')]),
            },
          ]),
        },
        'c': _patterns([]),
      })..injected.addAll(['b', 'c', 'd']);
      final factory = _factoryOf(repository);
      expect(factory.injections.map((i) => i.$1), ['x', 'L:y', 'z']);
      expect(_of(factory.injections.first.$2), '2');
      final injected = factory.injections.last.$2;
      expect(_of(injected), '3');
      // It is its own base, and including itself makes no second one.
      expect(_of(_begun(injected, '3')), '[4] 3');
      expect(_begun(_begun(injected, '3'), '3'), same(_begun(injected, '3')));
    });

    test('have grammars of their own', () {
      final factory = _factoryOf(
        _Repository({
          'a': _patterns([_match('1'), _include('c'), _include('a')]),
          'b': {
            'injectionSelector': 'z',
            ..._patterns([_match('2'), _include('c')]),
          },
          'c': _patterns([
            {
              'begin': 'x',
              'end': 'y',
              ..._patterns([_include(r'$base')]),
            },
          ]),
        })..injected.add('b'),
      );
      final injected = factory.injections.single.$2;
      expect(_of(_begun(injected, 'x')), '[y] 2 x');
      // The grammar of the file is there twice when it includes itself.
      expect(_of(factory.root), '1 x 1');
    });

    test('a grammar without a name has none', () {
      final factory = RuleFactory(
        _Repository({'a': _patterns([])})..injected.add('a'),
        ExpressionCache(),
        const RawGrammar({}),
      );
      expect(factory.injections, isEmpty);
      expect(_of(factory.root), '');
    });
  });

  // Upstream makes each rule once, with the names of the place that it comes to
  // first.
  group('a repository within a rule', () {
    Map<String, Object?> block(String begin, String include) => {
      'begin': begin,
      'end': 'e',
      ..._patterns([_include(include)]),
    };
    final hiding = {
      ..._patterns([block('1', '#shared'), block('2', '#x')]),
      'repository': {'x': _match('inner')},
    };
    final repository = {
      'x': _match('outer'),
      'shared': block('s', '#x'),
      'hiding': hiding,
    };

    test('hides names for what stands in it', () {
      final root = _rootOf({
        ..._patterns([_include('#hiding'), block('3', '#x')]),
        'repository': repository,
      });
      expect(_of(_begun(root, '2')), '[e] inner');
      expect(_of(_begun(root, '3')), '[e] outer');
    });

    test('hides them for a rule that is reached through it first', () {
      final root = _rootOf({
        ..._patterns([_include('#hiding'), _include('#shared')]),
        'repository': repository,
      });
      // The first line may come to the other place first.
      expect(_of(_begun(root, 's')), '[e] inner');
      expect(_begun(_begun(root, '1'), 's'), same(_begun(root, 's')));
    });

    test('does not hide them for a rule that comes first', () {
      final root = _rootOf({
        ..._patterns([_include('#shared'), _include('#hiding')]),
        'repository': repository,
      });
      expect(_of(_begun(_begun(root, '1'), 's')), '[e] outer');
    });

    test('counts captures before patterns', () {
      final root = _rootOf({
        ..._patterns([
          {
            'begin': 'b',
            'beginCaptures': {'1': hiding},
            'end': 'e',
            ..._patterns([_include('#shared')]),
          },
        ]),
        'repository': repository,
      });
      expect(_of(_begun(_begun(root, 'b'), 's')), '[e] inner');
    });

    test('counts only for a rule that stands for its patterns', () {
      final root = _rootOf({
        ..._patterns([
          {
            ...block('b', '#x'),
            'repository': {'x': _match('inner')},
          },
        ]),
        'repository': repository,
      });
      expect(_of(_begun(root, 'b')), '[e] outer');
    });

    test('counts in the order of all grammars', () {
      Rule rootWith(List<Object?> patterns) => _rootOf(_patterns(patterns), {
        ..._patterns([_include('#hiding'), _include('#shared')]),
        'repository': repository,
      });
      final first = rootWith([_include('b#shared'), _include('b')]);
      expect(_of(_begun(first, 's')), '[e] outer');
      final last = rootWith([_include('b'), _include('b#shared')]);
      expect(_of(_begun(last, 's')), '[e] inner');
    });

    test('counts captures and injections in their order', () {
      final root = _rootOf({
        ..._patterns([
          {
            'match': 'm',
            'captures': {
              '1': _patterns([_include('#shared')]),
              '2': {'include': '#none', ...hiding},
            },
          },
        ]),
        'repository': repository,
      });
      final captures = (_begun(root, 'm') as MatchRule).captures;
      expect(_of(_begun(captures.last.rule!, '2')), '[e] inner');
      expect(_of(_begun(captures.first.rule!, 's')), '[e] outer');

      for (final (first, second, result) in [
        (hiding, _include('#shared'), 'inner'),
        (_include('#shared'), hiding, 'outer'),
      ]) {
        final factory = _factoryOf(
          _Repository({
            'a': {
              ..._patterns([_match('m')]),
              'injections': {
                'i': _patterns([first]),
                'j': _patterns([second]),
              },
              'repository': repository,
            },
          }),
        );
        final rule = factory.injections[first == hiding ? 1 : 0].$2;
        expect(_of(_begun(rule, 's')), '[e] $result');
      }
    });

    test(r'goes on through $self', () {
      final root = _rootOf(_patterns([_include('b')]), {
        ..._patterns([_include('#hiding'), block('4', '#x')]),
        'repository': {
          ...repository,
          'hiding': {
            ...hiding,
            ..._patterns([block('5', r'$self'), _include(r'$self')]),
          },
        },
      });
      // The block stands in what `$self` means, which was at work before.
      expect(_of(_begun(root, '4')), '[e] outer');
    });

    test('names of the outer grammar do not go into another one', () {
      final root = _rootOf(
        {
          ..._patterns([
            {
              ..._patterns([_include('b#y')]),
              'repository': {'x': _match('inner')},
            },
          ]),
        },
        {
          ..._patterns([]),
          'repository': {
            'x': _match('own'),
            'y': block('b', '#x'),
            'z': {
              ..._patterns([]),
              'repository': {'x': _match('other')},
            },
          },
        },
      );
      expect(_of(_begun(root, 'b')), '[e] own');
    });

    test('counts injections last', () {
      final root = _factoryOf(
        _Repository({
          'a': {
            ..._patterns([_include('#shared')]),
            'injections': {'i': hiding, 'j': block('4', '#only')},
            'repository': repository,
          },
        }),
      );
      expect(_of(_begun(root.root, 's')), '[e] outer');
      expect(_of(_begun(root.injections.first.$2, '2')), '[e] inner');
    });
  });
}
