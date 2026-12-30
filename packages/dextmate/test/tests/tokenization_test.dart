// Upstream: upstream_packages/vscode-textmate/src/tests/tokenization.test.ts
import 'dart:convert';

import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar/line_state.dart';
import 'package:dextmate/src/grammar/state_difference.dart';
import 'package:dextmate/src/grammar_source.dart';
import 'package:dextmate/src/packed_grammar.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/rule.dart';
import 'package:test/test.dart';

import '../grammar_repository.dart';
import '../read_upstream.dart'
    if (dart.library.js_interop) '../read_upstream_web.dart';

// The names stand in the files of upstream too. They are written here because a
// browser reads the files only while a test runs.
const _kFirstMate = [
  'TEST #3',
  'TEST #4',
  'TEST #5',
  'TEST #6',
  'TEST #7',
  'TEST #8',
  'TEST #9',
  'TEST #10',
  'TEST #11',
  'TEST #12',
  'TEST #13',
  'TEST #14',
  'TEST #15',
  'TEST #16',
  'TEST #17',
  'TEST #18',
  'TEST #19',
  'TEST #20',
  'TEST #21',
  'TEST #22',
  'TEST #23',
  'TEST #24',
  'TEST #25',
  'TEST #26',
  'TEST #27',
  'TEST #28',
  'TEST #29',
  'TEST #30',
  'TEST #31',
  'TEST #32',
  'TEST #33',
  'TEST #34',
  'TEST #35',
  'TEST #36',
  'TEST #37',
  'TEST #38',
  'TEST #39',
  'TEST #42',
  'TEST #44',
  'TEST #45',
  'TEST #46',
  'TEST #47',
  'TEST #48',
  'TEST #49',
  'TEST #50',
  'TEST #51',
  'TEST #53',
  'TEST #54',
  'TEST #55',
  'TEST #56',
  'TEST #57',
  'TEST #58',
  'TEST #61',
  'TEST #62',
  'TEST #63',
  'TEST #64',
  'TEST #65',
  'TEST #66',
  'TEST #67',
  'TEST #68',
  'TEST #71',
  'TEST #72',
  'TEST #73',
  'TEST #74',
];

const _kSuite1 = [
  'Groovy',
  'Nested repositories in Markdown',
  'asp',
  'asp2',
  'Injections in PHP',
  'Jade',
  'Perl',
  'Ruby',
  'Issue #8',
  'Issue #12',
  'Issue #17',
  'Issue #10',
  'Issue #46',
  'Issue #22',
  'Issue #82',
  'Issue #66',
  'Issue #105',
  'Issue #119',
  'Issue #145',
  'Issue #147',
  'Issue #251 empty `end` match immediately',
  'Issue #239 Wrong backreference escaping',
];

const _kWhile = [
  'While should match begin and stop on next line if while condition fails',
  'While should match multiple lines while condition holds',
  'While condition can match anywhere in line',
  'Begin of while should consume entire rest of line.',
  'Nested whiles should match using only inner most while on a mached line',
  'Nested whiles should check line for outer most while to inner most while',
  'Nested whiles should move line ahead before checking other conditions',
  'Nested whiles should check line for outer most while to inner most while',
  'Should Correctly handle anchor in while rule',
];

typedef _Json = Map<String, Object?>;

void main() {
  _suite('first-mate', 'tests.json', _kFirstMate);
  _suite('suite1', 'tests.json', _kSuite1);
  _suite('suite1', 'whileTests.json', _kWhile);
}

void _suite(String directory, String file, List<String> names) {
  final path = 'vscode-textmate/test-cases/$directory';
  late final List<_Json> cases;
  final expressions = ExpressionCache();
  final grammars = <String, RawGrammar>{};
  final packed = <String, RawGrammar>{};

  group('$directory/$file', () {
    setUpAll(() async {
      final files = await readUpstream(['$path/$file']);
      cases = (jsonDecode(files.values.single) as List<Object?>).cast();
      final paths = {
        for (final test in cases)
          for (final name in _listOf(test['grammars'])) '$path/$name',
      };
      final contents = await readUpstream(paths.toList());
      for (final MapEntry(:key, :value) in contents.entries) {
        final name = key.substring(path.length + 1);
        grammars[name] = GrammarText(value).grammar;
        packed[name] = PackedGrammar(packGrammar(value), expressions).grammar;
      }
    });

    test('has the same tests', () {
      expect(cases.map((test) => test['desc']), names);
    });

    for (final (index, name) in names.indexed) {
      test(name, () {
        _run(cases[index], grammars, ExpressionCache());
        _run(cases[index], packed, expressions);
      });
    }
  });
}

List<String> _listOf(Object? value) =>
    (value as List<Object?>? ?? const []).cast();

void _run(
  _Json test,
  Map<String, RawGrammar> grammars,
  ExpressionCache expressions,
) {
  final own = [for (final name in _listOf(test['grammars'])) grammars[name]!];
  final scopeName =
      test['grammarScopeName'] ?? grammars[test['grammarPath']]!.scopeName;
  final grammar = Grammar(
    own.lastWhere((grammar) => grammar.scopeName == scopeName),
    GrammarRepository(
      own,
      injected: {'$scopeName': _listOf(test['grammarInjections'])},
    ),
    expressions,
  );

  LineState? state;
  for (final expected in (test['lines']! as List<Object?>).cast<_Json>()) {
    final line = expected['line']! as String;
    final tokens = (expected['tokens']! as List<Object?>).cast<_Json>();
    final result = grammar.tokenizeLine(line, state);
    expect(result.isGivenUp, isFalse);
    expect(
      [
        for (final (index, token) in result.tokens.indexed)
          {
            'value': line.substring(
              token.start,
              index + 1 < result.tokens.length
                  ? result.tokens[index + 1].start
                  : line.length,
            ),
            'scopes': token.scope.names,
          },
      ],
      [
        for (final token in tokens)
          if (line.isEmpty || token['value'] != '') token,
      ],
      reason: 'Tokenizing line $line',
    );
    if (state == null) {
      state = result.state;
    } else {
      state = StateDifference.between(state, result.state).applyTo(state);
      expect(state.equals(result.state), isTrue);
    }
  }
}
