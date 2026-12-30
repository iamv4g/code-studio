import 'dart:typed_data';

import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/packed_grammar.dart';
import 'package:dextmate/src/registry.dart';
import 'package:test/test.dart';

String _grammar(String patterns, {String more = ''}) =>
    '{"patterns": [$patterns]$more}';

/// What [grammar] finds in [line], without the scope of the file.
String _tokens(Grammar grammar, String line) => [
  for (final token in grammar.tokenizeLine(line, null).tokens)
    '${token.start} ${token.scope.names.skip(1).join(' ')}',
].join(', ');

void main() {
  late Map<String, String> files;
  late List<String> read;
  late List<String> invalid;

  GrammarRegistry registry({Map<String, List<String>> injections = const {}}) =>
      GrammarRegistry(
        read: (scopeName) async {
          read.add(scopeName);
          return files[scopeName];
        },
        injectionsOf: (scopeName) => injections[scopeName] ?? const [],
        onInvalid: (error) => invalid.add(error.message),
      );

  setUp(() {
    files = {};
    read = [];
    invalid = [];
  });

  test('loads a grammar with all that it can include', () async {
    files = {
      'a': _grammar(
        r'{"include" : "b#x"}, {"include": "$self"}, {"include":"#y"}, '
        r'{"include": "$base"}, {"include": "\u0063"}, {"include": ""}',
        more:
            r', "repository": {"y": {"match": "(y)", "captures": '
            r'{"1": {"patterns": [{"include": "d"}]}}}}',
      ),
      'b': _grammar(
        '{"include": "a"}, {"include": "e"}',
        more: ', "repository": {"x": {"match": "x", "name": "x"}}',
      ),
      'c': _grammar('{"match": "c", "name": "c"}'),
      'd': _grammar('{"match": "y", "name": "d"}'),
    };
    final grammar = await registry().load('a');
    expect(_tokens(grammar!, 'xyc'), '0 x, 1 d, 2 c');
    expect(read, ['a', 'b', 'c', 'd', 'e']);
  });

  test('gives null for one that is not there', () async {
    expect(await registry().load('a'), isNull);
    final other = GrammarRegistry(read: (_) async => _grammar(''));
    expect(await other.load('a'), isNotNull);
  });

  test('gives the same grammar again, and reads each file once', () async {
    files = {'a': _grammar('{"include": "b"}'), 'b': _grammar('')};
    final grammars = registry();
    final (first, second) = await (grammars.load('a'), grammars.load('b')).wait;
    expect(await grammars.load('a'), same(first));
    expect(await grammars.load('b'), same(second));
    expect(read, unorderedEquals(['a', 'b']));
  });

  test('adds the grammars that are injected into that of the file', () async {
    files = {
      'a': _grammar('{"include": "b"}', more: ', "scopeName": "a"'),
      'b': _grammar('{"match": "b", "name": "b"}'),
      'i': _grammar('{"include": "c"}', more: ', "injectionSelector": "a"'),
      'c': _grammar('{"match": "c", "name": "c"}'),
      'j': _grammar(
        '{"match": "b", "name": "j"}',
        more: ', "injectionSelector": "L:a"',
      ),
    };
    final grammars = registry(
      injections: {
        'a': ['i'],
        'b': ['j'],
      },
    );
    expect(_tokens((await grammars.load('a'))!, 'cb'), '0 c, 1 b');
    expect(read, ['a', 'i', 'b', 'c']);
  });

  test('loads a property list', () async {
    files = {
      'a': '''
<?xml version="1.0"?><plist><dict><key>patterns</key><array>
  <dict><key>match</key><string>x</string><key>name</key><string>x</string></dict>
  <dict><key>include</key>
    <string>b&#35;y</string></dict>
  <dict><key>include</key><string>\$self</string></dict>
</array></dict></plist>''',
      'b': _grammar(
        '',
        more: ', "repository": {"y": {"match": "y", "name": "y"}}',
      ),
      'c': _grammar('{"include": "a"}'),
    };
    final grammars = registry();
    for (final name in ['a', 'c']) {
      expect(_tokens((await grammars.load(name))!, 'xy'), '0 x, 1 y');
    }
    expect(read, ['a', 'b', 'c']);
  });

  test('says when a text is no grammar', () async {
    files = {
      'a': '["scopeName"]',
      'b': _grammar('{"include": "a"}'),
      'c': '',
      'd': '<plist><array/></plist>',
      'e': '{,}',
      'f': '<plist>',
    };
    final grammars = registry();
    for (final (name, message) in [
      ('a', 'is neither JSON nor a property list'),
      ('c', 'is neither JSON nor a property list'),
      ('d', 'is not one'),
      ('e', 'is not valid: '),
      ('f', 'is not valid: '),
    ]) {
      await expectLater(
        grammars.load(name),
        throwsA(
          isFormatException.having(
            (error) => error.message,
            'message',
            startsWith('The grammar $name $message'),
          ),
        ),
      );
    }
    expect(invalid, isEmpty);
    expect(await grammars.load('b'), isNotNull);
    expect(invalid, ['The grammar a is neither JSON nor a property list']);
    expect(read, ['a', 'c', 'd', 'e', 'f', 'b', 'a']);
    // Each can be read again when it is corrected.
    for (final name in files.keys.toList()) {
      files[name] = '\ufeff${_grammar('{"match": "x", "name": "x"}')}';
      if (name == 'b') continue;
      expect(_tokens((await grammars.load(name))!, 'x'), '0 x');
    }
  });

  test('finds what is included however it is written', () async {
    const names = ['b', 'c', 'd', 'e', r'$f'];
    files = {
      'a': '''
<plist><dict><key>patterns</key><array>
  <!-- <dict><key>include</key><string>&#x110000;</string></dict> -->
  <dict><key>include</key><!-- the
    <other> --> <!----> <string>b</string></dict>
  <dict><key >include</key ><string >c</string ></dict>
  <dict>< key>include</name><string>d#</string></dict>
  <dict><key>include</key><string>e</name></dict>
  <dict><key>include</key><string>\$f</string></dict>
</array></dict></plist>''',
      'x': _grammar(
        r'{"include" : "b"}, {"include":"c"}, {"include"'
        '\n:\t'
        r'"\u0064"}, {"name": "\"", "include": "e#"}, {"include": "$f"}',
      ),
      for (final name in names)
        name: _grammar('{"match": "${name[name.length - 1]}", "name": "n"}'),
    };
    for (final name in ['a', 'x']) {
      final grammar = (await registry().load(name))!;
      expect(_tokens(grammar, 'bcdef'), '0 n, 1 n, 2 n, 3 n, 4 n');
    }
    expect(invalid, isEmpty);
  });

  test('passes on an error of the reading, and reads again', () async {
    var isBroken = true;
    final grammars = GrammarRegistry(
      read: (_) => isBroken ? throw StateError('no disk') : .value('{}'),
    );
    await expectLater(grammars.load('a'), throwsStateError);
    isBroken = false;
    expect(await grammars.load('a'), isNotNull);
  });

  test('goes on without an included grammar that is broken', () async {
    files = {
      'a': _grammar('{"match": "x", "name": "x"}, {"include": "b"}'),
      'b': '{"patterns": [',
    };
    final grammars = registry();
    await expectLater(grammars.load('b'), throwsFormatException);
    final grammar = (await grammars.load('a'))!;
    expect(invalid, isEmpty);
    expect(_tokens(grammar, 'yx'), '0 , 1 x');
    expect(_tokens(grammar, 'yx'), '0 , 1 x');
    expect(invalid, [contains('The grammar b is not valid')]);
    // The next one that includes it has it when it is corrected.
    files['b'] = _grammar('{"match": "y", "name": "y"}');
    files['c'] = files['a']!;
    expect(_tokens((await grammars.load('c'))!, 'yx'), '0 y, 1 x');
  });

  test('goes on when only the name of a grammar is not valid', () async {
    files = {
      'a': _grammar('{"match": "x", "name": "x"}, {"include": "b"}'),
      'b': _grammar(r'{"include": "c\q"}'),
    };
    final grammar = (await registry().load('a'))!;
    expect(_tokens(grammar, 'yx'), '0 , 1 x');
    expect(invalid, [contains('The grammar b is not valid')]);
  });

  group('with packs', () {
    late Map<String, Uint8List> packs;
    late List<String> unusable;

    GrammarRegistry packed({
      Map<String, List<String>> injections = const {},
      Future<Uint8List?> Function(String scopeName)? readPacked,
    }) => GrammarRegistry(
      read: (scopeName) async {
        read.add(scopeName);
        return files[scopeName];
      },
      readPacked: readPacked ?? (scopeName) async => packs[scopeName],
      onUnusablePack: (scopeName, _) => unusable.add(scopeName),
      injectionsOf: (scopeName) => injections[scopeName] ?? const [],
      onInvalid: (error) => invalid.add(error.message),
    );

    setUp(() {
      unusable = [];
      files = {
        'a': _grammar(
          '{"include": "b#x"}, {"include": "c"}, {"include": "gone"}, '
          '{"include": "b#gone"}, {"match": "a", "name": "a"}',
          more: ', "scopeName": "a"',
        ),
        'b': _grammar(
          '',
          more: ', "repository": {"x": {"match": "b", "name": "b"}}',
        ),
        'c': _grammar('{"match": "c", "name": "c"}'),
        'i': _grammar(
          '{"match": "i", "name": "i"}',
          more: ', "injectionSelector": "a"',
        ),
      };
      packs = {
        for (final MapEntry(:key, :value) in files.entries)
          key: packGrammar(value),
      };
    });

    test('reads no text of a grammar that has one', () async {
      final grammars = packed(
        injections: {
          'a': ['i'],
        },
      );
      final grammar = (await grammars.load('a'))!;
      expect(_tokens(grammar, 'abci'), '0 a, 1 b, 2 c, 3 i');
      expect(read, ['gone']);
      expect(await grammars.load('a'), same(grammar));
      expect([...unusable, ...invalid], isEmpty);
    });

    test('goes on with the text for those that cannot be used', () async {
      packs['a']![40] ^= 1;
      Uint32List.sublistView(packs['b']!)[1]++;
      packs['c'] = Uint8List.fromList(const [1, 2, 3]);
      final grammar = (await packed().load('a'))!;
      expect(_tokens(grammar, 'abc'), '0 a, 1 b, 2 c');
      expect(read, ['a', 'b', 'c', 'gone']);
      expect(unusable, ['a', 'b', 'c']);
      expect(invalid, isEmpty);
    });

    test('goes on with the text when there is none', () async {
      packs = {'b': packs['b']!};
      final grammar = (await packed().load('a'))!;
      expect(_tokens(grammar, 'abc'), '0 a, 1 b, 2 c');
      expect(read, ['a', 'c', 'gone']);
      expect(unusable, isEmpty);
    });

    test('goes on with the text when the reading has an error', () async {
      final grammars = packed(readPacked: (_) => throw StateError('no disk'));
      expect(_tokens((await grammars.load('a'))!, 'abc'), '0 a, 1 b, 2 c');
      expect(unusable, ['a', 'b', 'c', 'gone']);
    });

    test('a pack and a text share their expressions', () async {
      files['d'] = _grammar('{"match": "a", "name": "d"}, {"include": "a"}');
      final grammar = (await packed().load('d'))!;
      expect(_tokens(grammar, 'abc'), '0 d, 1 b, 2 c');
      expect(read, ['d', 'gone']);
    });
  });
}
