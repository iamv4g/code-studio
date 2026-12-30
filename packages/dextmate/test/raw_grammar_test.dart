import 'package:dextmate/src/raw_grammar.dart';
import 'package:test/test.dart';

void main() {
  group('RawGrammar', () {
    test('has the rule that \$self means', () {
      const grammar = RawGrammar({
        'scopeName': 'source.a',
        'name': 'A',
        'patterns': [
          {'match': 'x'},
        ],
      });
      expect(grammar.self.name, 'source.a');
      expect(grammar.self.patterns!.single.match, 'x');
      expect(const RawGrammar({}).self.json, isEmpty);
    });

    test('takes what has a wrong type for nothing', () {
      const grammar = RawGrammar({
        'scopeName': 1,
        'injectionSelector': '',
        'repository': ['a'],
        'injections': {
          'a': 'b',
          'L:c': {'match': 'd'},
        },
      });
      expect(grammar.scopeName, isNull);
      expect(grammar.injectionSelector, isNull);
      expect(grammar.repository.json, isEmpty);
      final (selector, rule) = grammar.injections.single;
      expect((selector, rule.match), ('L:c', 'd'));
      expect(const RawGrammar({}).injections, isEmpty);
      expect(const RawGrammar({}).repository['a'], isNull);
    });
  });

  test('has the names that rules hide', () {
    const grammar = RawGrammar({
      'repository': {
        'a': {
          'repository': {'b': <String, Object?>{}},
          'patterns': [
            {
              'repository': {'c': 1},
            },
          ],
        },
      },
    });
    expect(grammar.hiddenNames, {'b', 'c'});
    expect(const RawGrammar({}).hiddenNames, isEmpty);
  });

  test('an inner repository hides names', () {
    const outer = RawRepository({
      'a': {'match': '1'},
      'b': {'match': '2'},
      'c': 3,
    });
    final inner = outer.within(
      const RawRepository({
        'b': {'match': '4'},
      }),
    );
    expect((inner['a']!.match, inner['b']!.match), ('1', '4'));
    expect((outer['b']!.match, outer['c'], outer['d']), ('2', null, null));
  });

  group('RawRule', () {
    test('an empty expression counts only for begin', () {
      const rule = RawRule({
        'match': '',
        'begin': '',
        'end': '',
        'while': '',
        'name': '',
      });
      expect(rule.match, isNull);
      expect(rule.begin, '');
      expect(rule.end, '');
      expect(rule.whileSource, isNull);
      expect(rule.name, isNull);
      expect(const RawRule({}).end, '');
      expect(const RawRule({'begin': 1}).begin, isNull);
    });

    test('applyEndPatternLast can be a number', () {
      bool applies(Object? value) =>
          RawRule({'applyEndPatternLast': value}).appliesEndPatternLast;
      expect([true, 1, '1'].map(applies), everyElement(isTrue));
      expect([null, false, 0, ''].map(applies), everyElement(isFalse));
    });

    List<(int, String?)> captures(List<RawCapture> captures) => [
      for (final (:group, :rule) in captures) (group, rule.name),
    ];

    test('captures are in the order of their groups', () {
      const rule = RawRule({
        'captures': {
          '10': {'name': 'ten'},
          '2': {'name': 'two'},
          'comment': 'nothing',
          'end': {'name': 'end'},
          '0': 'wrong',
          ' +3x': {'name': 'three'},
          '99999999999999999999999': {'name': 'too much'},
        },
      });
      final result = captures(rule.captures);
      expect(result.take(4), [
        (0, null),
        (2, 'two'),
        (3, 'three'),
        (10, 'ten'),
      ]);
    });

    test('captures can be a list', () {
      const rule = RawRule({
        'captures': [
          {'name': 'a'},
          {'name': 'b'},
        ],
      });
      expect(captures(rule.captures), [(0, 'a'), (1, 'b')]);
      expect(const RawRule({'captures': 'a'}).captures, isEmpty);
      expect(const RawRule({}).captures, isEmpty);
    });

    test('a block without captures of its own has the common ones', () {
      const common = {
        'captures': {
          '1': {'name': 'c'},
        },
      };
      const own = {
        ...common,
        'beginCaptures': {
          '1': {'name': 'b'},
        },
        'endCaptures': {
          '1': {'name': 'e'},
        },
        'whileCaptures': {
          '1': {'name': 'w'},
        },
      };
      String names(Map<String, Object?> json) {
        final rule = RawRule(json);
        return [
          rule.beginCaptures,
          rule.endCaptures,
          rule.whileCaptures,
        ].map((captures) => captures.single.rule.name).join();
      }

      expect(names(common), 'ccc');
      expect(names(own), 'bew');
      const wrong = {'beginCaptures': false, 'endCaptures': 'x'};
      expect(names({...common, ...wrong, 'whileCaptures': null}), 'ccc');
      expect(
        const RawRule({...common, 'endCaptures': {}}).endCaptures,
        isEmpty,
      );

      String all(Map<String, Object?> json) =>
          RawRule({...own, ...json}).allCaptures.map((c) => c.rule.name).join();
      expect(all({'match': 'a', 'begin': 'b'}), 'c');
      expect(all({'begin': 'b'}), 'be');
      expect(all({'begin': 'b', 'while': 'c'}), 'bw');
      expect(all({}), '');
    });

    test('patterns can be missing, which is not the same as empty', () {
      expect(const RawRule({}).patterns, isNull);
      expect(const RawRule({}).hasPatterns, isFalse);
      expect(const RawRule({'patterns': []}).patterns, isEmpty);
      expect(const RawRule({'patterns': []}).hasPatterns, isTrue);
      expect(
        const RawRule({
          'patterns': [
            1,
            {'match': 'a'},
          ],
        }).patterns,
        hasLength(1),
      );
    });

    test('an include alone is a pattern of the rule', () {
      List<String?> own(Map<String, Object?> json) => [
        for (final pattern in RawRule(json).ownPatterns)
          pattern.include ?? pattern.match,
      ];
      const patterns = {
        'patterns': [
          {'match': 'm'},
        ],
      };
      expect(own({'include': '#a'}), ['#a']);
      expect(own({'include': '#a', ...patterns}), ['m']);
      expect(own({'include': '#a', 'begin': 'b'}), isEmpty);
      expect(own({'begin': 'b', ...patterns}), ['m']);
      expect(own({'match': 'b', ...patterns}), isEmpty);
      expect(own({}), isEmpty);
    });

    test('has the rules that only its includes can name', () {
      expect(const RawRule({'repository': 1}).repository, isNull);
      expect(
        const RawRule({
          'repository': {
            'a': {'match': 'm'},
          },
        }).repository!['a']!.match,
        'm',
      );
    });
  });
}
