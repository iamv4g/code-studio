import 'dart:math';

import 'package:donaco/src/editor/contrib/snippet/browser/snippet_parser.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_transform.dart';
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

  /// What one action of the user does takes far less, also on a slow machine.
  void expectSoon(void Function() body) {
    final watch = Stopwatch()..start();
    body();
    expect(watch.elapsedMilliseconds, lessThan(3000));
  }

  group('an expression that is meant to take long', () {
    test('has transforms that go a long way for nothing', () {
      for (final (value, pattern, flags) in [
        // The Kelvin sign is a `k` only with the flag u.
        ('\u212Ak${'a' * 45}!', r'([^a])\1|(a+)+b', 'i'),
        ('a' * 4000, '(?:a|z${'()' * 3000})*y', ''),
        ('a' * 800, '(?:z${'()' * 3000})?().*(?!a)y', ''),
        ('a' * 800, '(?=${'()' * 3000}a)a*(?!a)y', ''),
      ]) {
        expectSoon(() => expect(transform(value, pattern, 'x', flags), value));
      }
    });

    test('writes what costs much', () {
      void run(String value, String pattern, List<TransformPart> parts) =>
          expectSoon(() {
            TransformRunner().run(
              Transform.of(pattern, parts, flags: 'g')!,
              value,
            );
          });
      run('a' * 100000, 'a', List.filled(10000, const FormatString(1)));
      run('a' * 1000000, 'a|${'()' * 3000}', const [TransformText('x')]);
      run(
        'a' * 1000000,
        '.*',
        List.filled(9000, const FormatString(0, ifValue: '')),
      );
      for (final name in [
        ...['upcase', 'downcase', 'capitalize', 'pascalcase', 'camelcase'],
        ...['kebabcase', 'snakecase'],
      ]) {
        for (final value in [
          ...['${'A' * 100000}.', 'a${'_' * 100000}a', 'a${' ' * 100000}b'],
          ...['${'Aa' * 50000}.', 'a${'-' * 100000}.', '${'中' * 100000}a'],
        ]) {
          expectSoon(() => FormatString(0, shorthandName: name).resolve(value));
          run(
            value,
            '.*',
            List.filled(1000, FormatString(0, shorthandName: name)),
          );
        }
      }
    });

    test('has many transforms of a long text', () {
      final value = 'a' * 1000000;
      expectSoon(() {
        final runner = TransformRunner();
        for (var i = 0; i < 100; i++) {
          runner.run(
            Transform.of('x|y|z', const [FormatString(1, elseValue: 'e')])!,
            value,
          );
        }
      });
      expectSoon(() {
        final copies = List.filled(400, const FormatString(0));
        final runner = TransformRunner();
        expect(runner.run(Transform.of('a+', copies)!, value), value);
        // Together they do not get too long either.
        final double = Transform.of('a+', copies.sublist(0, 2))!;
        final results = [
          for (var i = 0; i < 20; i++) runner.run(double, value),
        ];
        expect(
          [for (final result in results) result.length],
          [for (var i = 0; i < 20; i++) i < 8 ? 2000000 : 1000000],
        );
      });
    });

    test('has an expression that takes for ever', () {
      final text = '${'a' * 50}!';
      for (final (value, pattern, format) in [
        (text, '(a+)+b', 'x'),
        (text, '(a+)+b', r'${1:else}'),
        ('a' * 100000, '(a*)*(a*)*b', 'x'),
        ('a' * 2000000, '(a+)+b', 'x'),
      ]) {
        expectSoon(() => expect(transform(value, pattern, format), value));
      }
      // At many cursors.
      expectSoon(() {
        final runner = TransformRunner();
        final endless = Transform.of('(a+)+b', const [])!;
        for (var i = 0; i < 1000; i++) {
          expect(runner.run(endless, '$text$i'), '$text$i');
        }
      });
    });

    test('has an expression that nobody can read', () {
      expectSoon(() {
        final deep = '${'(' * 101}a${')' * 101}';
        expect(parse('\${a/$deep/b/}').text, '\${a/$deep/b/}');
        expect(transform('xa', deep.substring(1, 202), 'b'), 'xb');
        final long = 'a' * 10001;
        expect(parse('\${a/$long/b/}').text, '\${a/$long/b/}');
        expect(transform('x$long', long.substring(1), 'b'), 'xba');
      });
    });

    test('makes a text that is too long', () {
      expectSoon(() {
        final long = 'x' * 10000;
        expect(transform(long, '.', long, 'g'), long);
      });
    });
  });

  test('a long text that an expression goes through once is no problem', () {
    final text = 'foo bar\n' * 50000;
    expect(transform(text, '^', '# ', 'gm'), '${'# foo bar\n' * 50000}# ');
    expect(
      transform(text, r'^(\s*)(.*)$', r'$1# $2', 'gm'),
      startsWith('# foo'),
    );
  });

  test('every flag that JavaScript has', () {
    expect(transform('aA', 'A', 'b', 'gi'), 'bb');
    expect(transform('a\nb', '^.', 'x', 'gm'), 'x\nx');
    expect(transform('a\nb', 'a.b', 'x', 's'), 'x');
    expect(transform('😀', '^.\$', 'x', 'u'), 'x');
    expect(transform('😀', '^.\$', 'x', 'v'), 'x');
    expect(transform('😀', '^.\$', 'x'), '😀');
    expect(transform('a', 'a', 'x', 'd'), 'x');
    expect(transform('aab', 'a', 'x', 'gy'), 'xxb');
    expect(transform('baa', 'a', 'x', 'gy'), 'baa');
    expect(transform('baa', 'a', 'x', 'y'), 'baa');
    for (final flags in ['gg', 'uv', 'x', 'G']) {
      expect(parse('\${a/b/c/$flags}').text, '\${a/b/c/$flags}');
    }
  });

  test('a match that is empty', () {
    expect(transform('ab', '', '-', 'g'), '-a-b-');
    expect(transform('ab', '', '-'), '-ab');
    expect(transform('a😀b', '', '-', 'gu'), '-a-😀-b-');
    expect(transform('ab', 'x*', '-', 'g'), '-a-b-');
  });

  test('`kebabcase` loses no letter', () {
    String kebab(String value) =>
        const FormatString(1, shorthandName: 'kebabcase').resolve(value);
    expect(kebab('HTML5'), 'html5');
    expect(kebab('HTML5Parser'), 'html5-parser');
    expect(kebab('foo.BAR.x'), 'foo-bar-x');
    expect(kebab('HTMLPage'), 'html-page');
    expect(kebab('aXb'), 'a-xb');
    expect(kebab('日本Foo'), '日本-foo');
    expect(kebab('𐐀𐐁𐐨'), '𐐨-𐐩𐐨');
    expect(kebab('𐐀𐐁5𐐀𐐁𐐨'), '𐐨𐐩5-𐐨-𐐩𐐨');
    expect(kebab('12'), '12');
    expect(kebab('__'), '__');
    expect(kebab(''), '');
  });

  test('a case without a text', () {
    for (final name in [
      'upcase',
      'downcase',
      'capitalize',
      'pascalcase',
      'camelcase',
      'snakecase',
    ]) {
      expect(FormatString(1, shorthandName: name).resolve(null), '');
      expect(
        FormatString(1, shorthandName: name).resolve('-'),
        name == 'snakecase' ? '_' : '-',
      );
    }
  });

  test('the limits of the transforms of one action', () {
    Transform of(String pattern, [String result = 'x']) =>
        parse('\${1/$pattern/$result/}').placeholders.first.transform!;
    final twice = of('a+', r'$0$0');
    expect(TransformRunner(charactersLeft: 6).run(twice, 'aaa'), 'aaaaaa');
    expect(TransformRunner(charactersLeft: 5).run(twice, 'aaa'), 'aaa');
    expect(
      TransformRunner(charactersLeft: 6).run(of('a+', r'$0$0b'), 'aaa'),
      'aaa',
    );
    final runner = TransformRunner(charactersLeft: 7);
    expect(
      [for (var i = 0; i < 3; i++) runner.run(of('a'), 'aaa')],
      ['xaa', 'xaa', 'aaa'],
    );

    // 8 steps and 9, with one for what is written.
    expect(TransformRunner(stepsLeft: 0).run(of('(a)'), 'a'), 'x');
    expect(TransformRunner(stepsLeft: 0).run(of(r'(a)\b'), 'a'), 'a');
    expect(TransformRunner(stepsLeft: 1).run(of(r'(a)\b'), 'a'), 'x');
    final steps = TransformRunner(stepsLeft: 0, moreSteps: 13);
    expect(steps.run(of('(a)'), 'a'), 'x');
    expect(steps.run(of('a'), 'a'), 'x');
    expect(steps.run(of('a'), 'a'), 'a');
  });

  test('what is written costs steps', () {
    int stepsFor(String value, String result) {
      final transform = parse('\${1/.+/$result/}')
          .placeholders
          .first
          .transform!;
      String run(int steps) =>
          TransformRunner(stepsLeft: steps, moreSteps: 0).run(transform, value);
      var steps = 0;
      while (run(steps) == value) {
        steps++;
      }
      // With the last step everything is there.
      expect(run(steps), TransformRunner().run(transform, value));
      return steps;
    }

    final text = stepsFor('abcdefgh', 'x');
    expect(stepsFor('abcdefgh', r'x$1'), text + 1);
    expect(stepsFor('abcdefgh', r'x$0'), text + 2);
    expect(stepsFor('abcdefgh', r'${0:/upcase}'), text + 32);
  });

  test('an expression that is too long is none', () {
    expect(Transform.of('a' * 10000, const []), isNotNull);
    expect(Transform.of('a' * 10001, const []), isNull);
    String nested(int depth) => '${'(' * depth}a${')' * depth}';
    expect(Transform.of(nested(100), const []), isNotNull);
    expect(Transform.of('a${nested(100) * 3}', const []), isNotNull);
    expect(Transform.of('a${nested(101)}', const []), isNull);
    // What is only a sign does not count.
    expect(Transform.of('[)]${nested(101)}', const []), isNull);
    expect(Transform.of(r'(\)' * 101 + ')' * 101, const []), isNull);
    expect(Transform.of('([)]' * 101 + ')' * 101, const []), isNull);
    expect(Transform.of(r'\(' * 200, const []), isNotNull);
    expect(Transform.of('[((]' * 200, const []), isNotNull);
    expect(Transform.of('()' * 200, const []), isNotNull);
  });

  test('an expression goes through a long text', () {
    final text = 'ab\n' * 5000;
    expect(
      transform(text, r'^((?:.|\n)*)$', r'${1:/upcase}'),
      text.toUpperCase(),
    );
    expect(transform('AB', '(?i:a)B', 'x'), 'x');
  });

  test('kebabcase is that of VS Code unless a letter is lost there', () {
    final found = RegExp(
      r'\p{Lu}{2,}(?=\p{Lu}\p{Ll}+[0-9]*|[\s_-]|$)|\p{Lu}?\p{Ll}+[0-9]*|'
      r'\p{Lu}(?=\p{Lu}\p{Ll})|\p{Lu}(?=[\s_-]|$)|[0-9]+',
      unicode: true,
    );
    final signs = RegExp(r'[^\p{L}0-9]+', unicode: true);
    String lettersOf(String text) => text.toLowerCase().replaceAll(signs, '');
    final random = Random(5);
    const parts = ['a', 'B', 'C', 'd', '1', '_', '-', ' ', '#', '.', '中', '\n'];
    var same = 0;
    for (var i = 0; i < 20000; i++) {
      final value = [
        for (var j = random.nextInt(8); j >= 0; j--)
          parts[random.nextInt(parts.length)],
      ].join();
      if (lettersOf(value).isEmpty) continue;
      final text = value.trim().replaceAll(RegExp(r'^_+|_+$'), '');
      final words = [for (final match in found.allMatches(text)) match[0]!];
      final expected =
          (words.isEmpty
                  ? text.split(RegExp(r'[\s_-]+')).where((it) => it.isNotEmpty)
                  : words)
              .map((word) => word.toLowerCase())
              .join('-');
      final result = const FormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve(value);
      expect(lettersOf(result), lettersOf(value), reason: value);
      if (lettersOf(expected) != lettersOf(value)) continue;
      same++;
      expect(result, expected, reason: value);
    }
    expect(same, greaterThan(5000));
  });

  test('kebabcase keeps the signs that it keeps in VS Code', () {
    for (final (value, result) in [
      ...[('C#', 'c#'), ('C++', 'c++'), ('README.', 'readme.')],
      ...[('fooBar', 'foo-bar'), ('__foo bar_', 'foo-bar'), ('#', '#')],
      // There it loses letters.
      ...[('HTML5Parser', 'html5-parser'), ('foo.BAR.x', 'foo-bar-x')],
      ('C# Sharp', 'c-sharp'),
    ]) {
      expect(
        const FormatString(1, shorthandName: 'kebabcase').resolve(value),
        result,
        reason: value,
      );
    }
  });
}

class const _Always(final String? _value) implements IVariableResolver {
  @override
  String? resolve(Variable variable) => _value;
}
