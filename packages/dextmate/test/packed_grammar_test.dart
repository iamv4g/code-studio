import 'dart:convert';
import 'dart:typed_data';

import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar_source.dart';
import 'package:dextmate/src/pack_version.dart';
import 'package:dextmate/src/packed_grammar.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/rule.dart';
import 'package:test/test.dart';

import 'grammar_repository.dart';

PackedGrammar _packed(String text, [ExpressionCache? expressions]) =>
    PackedGrammar(packGrammar(text), expressions ?? ExpressionCache());

RawGrammar _again(Map<String, Object?> json) =>
    _packed(jsonEncode(json)).grammar;

Matcher _refuses(String message) => throwsA(
  isFormatException.having((error) => error.message, 'message', message),
);

void main() {
  test('has the same JSON', () {
    final values = {
      'scopeName': 'a',
      'constants': [null, false, true],
      'numbers': [0, -1, 1.5, 1099511627776, 1e300],
      'texts': ['', 'a', 'é', 'ÿ', 'Ā', '日本 𝒳', '\ud800', 'a\udc00b', '"\\\n'],
      'empty': [<String, Object?>{}, <Object?>[]],
      'deep': [
        [
          {
            'a': [
              {'b': 'a'},
            ],
          },
        ],
      ],
      'long': [for (var i = 0; i < 300; i++) 'text $i'],
    };
    final json = _again(values).json;
    expect(json, values);
    expect(json['texts'], values['texts']);
    expect(json.keys, values.keys);
    expect(json['x'], isNull);
    // Rules are told apart by their objects.
    expect(json['deep'], same(json['deep']));
  });

  // Without an expression, so that a change of the compiler changes nothing here.
  test('is these bytes', () {
    final pack = packGrammar('{"scopeName": "ÿ"}');
    expect(pack.sublist(0, 4), 'dxtm'.codeUnits);
    expect(pack.sublist(8), [
      // The length, and the checksum.
      ...[48, 0, 0, 0, 39, 207, 46, 148],
      // No includes. Two parts: text 0 with text 1 as its value, and no hidden names.
      ...[0, 2, 2, 0, 0, 10],
      // Two texts of one byte for each character, and no tables, sets and expressions.
      ...[2, 10, 2, 0, ...'scopeName'.codeUnits, 0, 0xff],
      ...List.filled(11, 0),
    ]);
  });

  test('has nothing behind it that it does not need', () {
    int lengthOf(int letters) =>
        packGrammar('{"scopeName": "${'a' * letters}"}').length;
    expect(
      [
        for (final letters in [8, 9, 10]) lengthOf(letters),
      ],
      [48, 48, 64],
    );
  });

  test('has what it includes, and the names that are hidden', () {
    const text = r'''
{
  "patterns": [{"include": "b#x"}, {"include": "#y"}, {"include": "$self"}],
  "repository": {
    "y": {"patterns": [{"include": "c"}], "repository": {"z": {}, "\u00e9": {}}}
  }
}''';
    final grammar = _packed(text);
    expect(grammar.included, ['b', 'c']);
    expect(grammar.included, GrammarText(text).included);
    expect(grammar.grammar.hiddenNames, {'z', 'é'});
    expect(GrammarText(text).grammar.hiddenNames, {'z', 'é'});
    expect(_packed('{}').included, isEmpty);
    expect(_packed('{}').grammar.hiddenNames, isEmpty);
  });

  test('is made from a property list too', () {
    const text = '''
<plist><dict><key>patterns</key><array>
  <dict><key>include</key><string>b</string></dict>
</array></dict></plist>''';
    expect(_packed(text).included, ['b']);
    expect(_packed(text).grammar.json, GrammarText(text).grammar.json);
    expect(() => packGrammar('{'), throwsFormatException);
    expect(() => packGrammar('[]'), throwsFormatException);
  });

  test('says when rules are too deep in each other', () {
    const depth = 100000;
    final text = '${'{"patterns":[' * depth}${']}' * depth}';
    expect(
      () => packGrammar(text),
      _refuses('The grammar has too many rules in each other'),
    );
  });

  test('has the expressions of its rules', () {
    final text = jsonEncode({
      'patterns': [
        {'match': 'a', 'name': '('},
        {'match': '(', 'comment': 'c'},
        {'begin': r'(b)\z', 'end': r'\1'},
        {'begin': r'(d)\1', 'while': 'e'},
        {'name': 'match', 'match': 1},
      ],
    });
    final offered = <String, bool>{};
    final cache = _Offers((source, isValid) => offered[source] = isValid);
    final rules = _packed(text, cache).grammar.self.patterns!;
    // Only when a line needs the rule.
    expect(offered, isEmpty);
    for (final rule in rules) {
      rule.match;
    }
    expect(offered, {
      'a': true,
      '(': false,
      r'(b)$(?!\n)(?<!\n)': true,
      r'(d)\1': true,
      'e': true,
    });
  });

  test('colors as the text does', () {
    const text = r'''
{
  "patterns": [
    {"match": "(", "name": "never"},
    {"begin": "(a+)", "end": "\\1", "name": "block", "patterns": [{"match": "é", "name": "e"}]},
    {"match": "\\bfoo\\b", "name": "foo"},
    {"include": "b"}
  ]
}''';
    String tokens(RawGrammar grammar, ExpressionCache expressions) {
      final result = Grammar(
        grammar,
        GrammarRepository(const []),
        expressions,
      ).tokenizeLine('foo aa é a aa foo', null);
      return [
        for (final token in result.tokens)
          '${token.start} ${token.scope.names.skip(1).join(' ')}',
      ].join(', ');
    }

    final expressions = ExpressionCache();
    final expected = tokens(GrammarText(text).grammar, ExpressionCache());
    expect(
      expected,
      '0 foo, 3 , 4 block, 6 block, 7 block e, 8 block, 11 block, 13 , 14 foo',
    );
    expect(tokens(_packed(text, expressions).grammar, expressions), expected);
  });

  group('refuses', () {
    final pack = packGrammar('{"patterns": [{"match": "a", "name": "é"}]}');

    test('what is no pack', () {
      final cache = ExpressionCache();
      for (final (bytes, message) in [
        (<int>[], 'The pack is not whole'),
        (List.filled(16, 0), 'This is no pack'),
        (List.filled(32, 0), 'This is no pack'),
        (utf8.encode('{"patterns": []}' * 2), 'This is no pack'),
        (pack.sublist(0, 12), 'The pack is not whole'),
      ]) {
        expect(
          () => PackedGrammar(Uint8List.fromList(bytes), cache),
          _refuses(message),
        );
      }
    });

    test('one of another version', () {
      expect(
        Uint32List.sublistView(pack)[1],
        int.parse(kPackVersion, radix: 16),
      );
      final other = Uint8List.fromList(pack);
      Uint32List.sublistView(other)[1]++;
      expect(
        () => PackedGrammar(other, ExpressionCache()),
        _refuses('The pack is of another version'),
      );
    });

    test('one that is cut off or goes on', () {
      for (var length = 0; length < pack.length; length++) {
        expect(
          () => PackedGrammar(pack.sublist(0, length), ExpressionCache()),
          throwsFormatException,
        );
      }
      expect(
        () => PackedGrammar(
          Uint8List.fromList([...pack, ...Uint8List(16)]),
          ExpressionCache(),
        ),
        _refuses('The pack is not whole'),
      );
    });

    test('one in which something is changed', () {
      for (var at = 0; at < pack.length; at++) {
        for (final change in [1, 0x80, 0xff]) {
          final other = Uint8List.fromList(pack)..[at] ^= change;
          expect(
            () => PackedGrammar(other, ExpressionCache()),
            throwsFormatException,
          );
        }
      }
    });

    test('one with the highest bit of two numbers changed', () {
      for (final distance in [4, 8, 16, 32]) {
        final other = Uint8List.fromList(pack);
        for (final at in [19, 19 + distance]) {
          other[at] ^= 0x80;
        }
        expect(
          () => PackedGrammar(other, ExpressionCache()),
          _refuses('The pack is not whole'),
        );
      }
    });
  });

  test('can begin anywhere in a file', () {
    final pack = packGrammar('{"scopeName": "a"}');
    for (var before = 0; before < 8; before++) {
      final file = Uint8List(before + pack.length + 3)..setAll(before, pack);
      final part = Uint8List.sublistView(file, before, before + pack.length);
      expect(PackedGrammar(part, ExpressionCache()).grammar.scopeName, 'a');
    }
  });
}

/// Tells which expressions are offered.
class _Offers(final void Function(String source, bool isValid) _onOffer)
    extends ExpressionCache {
  @override
  void offer(String source, Object? Function() make) =>
      _onOffer(source, make() != null);
}
