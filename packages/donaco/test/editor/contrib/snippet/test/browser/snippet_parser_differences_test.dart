import 'package:donaco/src/editor/contrib/snippet/browser/snippet_parser.dart';
import 'package:test/test.dart';

/// What a snippet from outside must not do, and where VS Code loses something.
void main() {
  TextmateSnippet parse(String value) => SnippetParser().parse(value);

  String transform(
    String value,
    String pattern,
    String format, [
    String flags = '',
  ]) =>
      ((parse('\${foo/$pattern/$format/$flags}').children.single as Variable)
            ..resolve(_Always(value)))
          .text;

  /// Far more than it takes, also on a slow machine. One that is busy gets two more tries:
  /// what grows faster than the text takes too long each time.
  void expectSoon(void Function() body) {
    final times = <int>[];
    do {
      final watch = Stopwatch()..start();
      body();
      times.add(watch.elapsedMilliseconds);
    } while (times.last >= 3000 && times.length < 3);
    expect(times.last, lessThan(3000), reason: '$times');
  }

  /// How many tokens are read for [value], which hangs on no clock.
  int readsOf(String value) => (SnippetParser()..parse(value)).readCount;

  group('a snippet that is meant to take long', () {
    test('has placeholders in one another without an end', () {
      expectSoon(() {
        const count = 30000;
        expect(parse('\${1:' * count).text, '\${1:' * count);
        final closed = parse('${'\${1:' * count}x${'}' * count}');
        expect(closed.text, contains('x'));
        expect(closed.clone().text, closed.text);
        expect(parse('\${a:' * count).text, '\${a:' * count);
      });
    });

    test('lies in as many others as it may', () {
      String nested(int count) => '${'\${1:' * count}x${'}' * count}';
      expect(parse(nested(100)).text, 'x');
      expect(parse(nested(101)).text, '\${1:x}');
    });

    test('doubles with every placeholder', () {
      expectSoon(() {
        final value = [
          for (var i = 1; i < 60; i++) '\${$i:\$${i + 1}\$${i + 1}}',
          r'${60:x}',
        ].join();
        expect(parse(value).placeholders.length, greaterThan(60));
      });
    });

    test('needs many placeholders in one another', () {
      expectSoon(() {
        final all = [for (var i = 1; i < 14; i++) '\$$i'].join();
        parse([for (var i = 1; i < 14; i++) '\${$i:$all}'].join());
        parse([for (var i = 1; i < 5000; i++) '\${$i:\$${i + 1}}'].join());
      });
    });

    test('has a long text in many places', () {
      expectSoon(() {
        final snippet = parse('\${1:${'x' * 100000}}${'\$1' * 50000}');
        expect(snippet.placeholders, hasLength(50001));
        expect(
          snippet.text.length,
          inInclusiveRange(1 << 23, (1 << 24) + 100000),
        );
      });
    });

    test('has a variable with a long text many times', () {
      expectSoon(() {
        final snippet = parse(r'$a' * 100)..resolveVariables(_Long());
        expect(
          snippet.text.length,
          inInclusiveRange(1 << 24, (1 << 24) + 1000000),
        );
      });
    });

    test('has many small places', () {
      expectSoon(() {
        final snippet = parse('\${1:x}${'\$1' * 30000}');
        expect(snippet.text, 'x' * 30001);
        expect(snippet.placeholderPlaces.last, (
          placeholder: snippet.placeholders.last,
          start: 30000,
          end: 30001,
        ));
      });
    });

    test('begins many things that have no end', () {
      expectSoon(() {
        for (final start in [
          r'${1/',
          r'${1/a/',
          r'${1/a/${1:+',
          r'${1/a/${1:?b:',
          r'${1/a/${1:-c',
          r'${1|a',
          r'${1|a,',
          r'${a/b/c/',
          r'\${1/a/$',
        ]) {
          for (final end in ['', '}', '}/}']) {
            final value = '${start * 20000}$end';
            expect(
              readsOf(value),
              lessThan(10 * value.length),
              reason: '$start $end',
            );
          }
        }
      });
    });

    test('has as many flags as there can be', () {
      expect(parse(r'${1/a/b/dgimsuy}').children.single, isA<Placeholder>());
      expect(parse(r'${1/a/b/dgimsuyv}').children.first, isA<Text>());
    });

    test('ends before many that have no end', () {
      // None of them is read to the end of the text, to find that it has none.
      final text = 'a ' * 1000;
      final reads = readsOf(text);
      expect(readsOf('\${1/$text'), lessThan(1.1 * reads));
      expect(readsOf('\${1/a/b/$text}'), lessThan(1.1 * reads));
    });
  });

  test('a large number is none that throws', () {
    final snippet = parse('\$${'9' * 400}\${${'9' * 20}:x}\$1');
    expect(snippet.placeholders.map((placeholder) => placeholder.index), [
      9007199254740991,
      9007199254740991,
      1,
    ]);
    expect(snippet.text, 'xx');
    expect(transform('a', 'a', '\$${'9' * 400}b'), 'b');
  });

  test('what it writes as a snippet can be read again', () {
    for (final value in [
      r'${1/a\/b/c\/d/g}',
      r'${1/[\/]/$1/}',
      r'${1/\\\//\\\//gimsuy}',
      r'${a/b/${1:+\}\\}${2:?\$x:\}}${3:-\}}/}',
    ]) {
      final written = parse(value).toTextmateString();
      expect(parse(written).toTextmateString(), written);
      expect(parse(written).children.single, isNot(isA<Text>()));
    }
    expect(parse(r'${1/[\/]/$1/}').toTextmateString(), r'${1/[\/]/${1}/}');
  });

  test('a fragment is not joined with the text before it', () {
    final snippet = TextmateSnippet()..appendChild(Text('a'));
    final added = SnippetParser().parseFragment(r'b$1', snippet);
    expect(added.map((marker) => marker.text), ['b', '']);
    expect(snippet.children, hasLength(3));
  });

  test('a copy has its own parts', () {
    final snippet = parse(r'a${1:b${2|c,d|}${foo:e}}');
    final copy = snippet.clone();
    expect(copy.toTextmateString(), snippet.toTextmateString());
    copy.walk((marker) {
      expect(marker.snippet, same(copy));
      if (marker is Text) marker.value = 'x';
      return true;
    });
    expect(copy.text, 'xxcx');
    expect(snippet.text, 'abce');
    expect(snippet.clone().placeholders, isNot(snippet.placeholders));
  });

  test('a part says what it is', () {
    expect('${parse(r'$1').children.single}', r'Placeholder($1)');
  });

  group('the parts on their own', () {
    test('the last placeholder is the one with 0', () {
      final places = [...parse(r'$2$0$1$2').placeholders]
        ..sort(Placeholder.compareByIndex);
      expect([for (final place in places) place.index], [1, 2, 2, 0]);
      final [one, two, sameAsTwo, last] = places;
      expect(Placeholder.compareByIndex(two, sameAsTwo), 0);
      expect(Placeholder.compareByIndex(last, one), 1);
      expect(Placeholder.compareByIndex(one, last), -1);
    });

    test('a choice of nothing is empty', () {
      expect(Choice(const []).text, '');
      expect(Choice(const []).length, 0);
    });

    test('a variable says whether it has a text', () {
      final [variable as Variable, ..._] = parse(r'${a:b}c').children;
      expect(variable.resolve(const _Always(null)), isFalse);
      expect(variable.text, 'b');
      expect(variable.resolve(const _Always('d')), isTrue);
      expect(variable.text, 'd');
    });

    test('a variable begins on the first line', () {
      expect(Variable('a').isOnFirstLine, isTrue);
    });

    test('a marker of another snippet has no place', () {
      final other = parse('a').children.single;
      expect(parse('').offsetOf(other), -1);
      expect(parse('b').offsetOf(other), -1);
    });

    test('a variable knows how its line begins', () {
      final asked = <(String, String?, bool)>[];
      parse('\t\$1\$a b\$c\n  \$2 \$d\n\${3: }\$e').resolveVariables(
        _Asks((variable) {
          asked.add((
            variable.name,
            variable.indentation,
            variable.isOnFirstLine,
          ));
          return variable.name == 'a' ? 'x\ny' : '';
        }),
      );
      expect(asked, [
        ('a', '\t', true),
        ('c', '', false),
        ('d', '   ', false),
        ('e', ' ', false),
      ]);
    });

    test('one takes the place of another', () {
      final snippet = parse(r'a${1:b}c$2');
      snippet.children[1].replaceWith(parse('de').children.toList());
      expect(snippet.text, 'adec');
      expect([for (final place in snippet.placeholders) place.index], [2]);
    });
  });

  test('the clipboard is needed', () {
    expect(SnippetParser.guessNeedsClipboard(r'a $CLIPBOARD'), isTrue);
    expect(SnippetParser.guessNeedsClipboard(r'a ${CLIPBOARD:x}'), isTrue);
    expect(SnippetParser.guessNeedsClipboard('a CLIPBOARD'), isFalse);
  });
}

class const _Always(final String? _value) implements IVariableResolver {
  @override
  String? resolve(Variable variable) => _value;
}

class const _Asks(final String? Function(Variable variable) _ask)
    implements IVariableResolver {
  @override
  String? resolve(Variable variable) => _ask(variable);
}

class _Long() implements IVariableResolver {
  final String _text = 'x' * 1000000;

  @override
  String resolve(Variable variable) => _text;
}
