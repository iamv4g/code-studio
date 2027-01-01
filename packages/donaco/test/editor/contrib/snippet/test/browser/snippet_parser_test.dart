// Upstream: src/vs/editor/contrib/snippet/test/browser/snippetParser.test.ts
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_parser.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_transform.dart';
import 'package:test/test.dart';

void main() {
  test('Scanner', () {
    var scanner = Scanner();
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('abc');
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('{{abc}}');
    expect(scanner.next().type, TokenType.curlyOpen);
    expect(scanner.next().type, TokenType.curlyOpen);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.curlyClose);
    expect(scanner.next().type, TokenType.curlyClose);
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('abc() ');
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.format);
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('abc 123');
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.format);
    expect(scanner.next().type, TokenType.integer);
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('\$foo');
    expect(scanner.next().type, TokenType.dollar);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('\$foo_bar');
    expect(scanner.next().type, TokenType.dollar);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('\$foo-bar');
    expect(scanner.next().type, TokenType.dollar);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.dash);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('\${foo}');
    expect(scanner.next().type, TokenType.dollar);
    expect(scanner.next().type, TokenType.curlyOpen);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.curlyClose);
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('\${1223:foo}');
    expect(scanner.next().type, TokenType.dollar);
    expect(scanner.next().type, TokenType.curlyOpen);
    expect(scanner.next().type, TokenType.integer);
    expect(scanner.next().type, TokenType.colon);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.curlyClose);
    expect(scanner.next().type, TokenType.eof);

    scanner = Scanner('\\\${}');
    expect(scanner.next().type, TokenType.backslash);
    expect(scanner.next().type, TokenType.dollar);
    expect(scanner.next().type, TokenType.curlyOpen);
    expect(scanner.next().type, TokenType.curlyClose);

    scanner = Scanner('\${foo/regex/format/option}');
    expect(scanner.next().type, TokenType.dollar);
    expect(scanner.next().type, TokenType.curlyOpen);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.forwardSlash);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.forwardSlash);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.forwardSlash);
    expect(scanner.next().type, TokenType.variableName);
    expect(scanner.next().type, TokenType.curlyClose);
    expect(scanner.next().type, TokenType.eof);
  });

  void assertText(String value, String expected) =>
      expect(SnippetParser.asInsertText(value), expected);

  void assertMarker(Object input, List<Type> types) => expect([
    for (final marker in switch (input) {
      final TextmateSnippet snippet => snippet.children,
      final String value => SnippetParser().parse(value).children,
      _ => input as List<Marker>,
    })
      marker.runtimeType,
  ], types);

  void assertTextAndMarker(String value, String escaped, List<Type> types) {
    assertText(value, escaped);
    assertMarker(value, types);
  }

  void assertEscaped(String value, String expected) =>
      expect(SnippetParser.escape(value), expected);

  test('Parser, escaped', () {
    assertEscaped('foo\$0', 'foo\\\$0');
    assertEscaped('foo\\\$0', 'foo\\\\\\\$0');
    assertEscaped('f\$1oo\$0', 'f\\\$1oo\\\$0');
    assertEscaped('\${1:foo}\$0', '\\\${1:foo\\}\\\$0');
    assertEscaped('\$', '\\\$');
  });

  test('Parser, text', () {
    assertText('\$', '\$');
    assertText('\\\\\$', '\\\$');
    assertText('{', '{');
    assertText('\\}', '}');
    assertText('\\abc', '\\abc');
    assertText('foo\${f:\\}}bar', 'foo}bar');
    assertText('\\{', '\\{');
    assertText('I need \\\\\\\$', 'I need \\\$');
    assertText('\\', '\\');
    assertText('\\{{', '\\{{');
    assertText('{{', '{{');
    assertText('{{dd', '{{dd');
    assertText('}}', '}}');
    assertText('ff}}', 'ff}}');

    assertText('farboo', 'farboo');
    assertText('far{{}}boo', 'far{{}}boo');
    assertText('far{{123}}boo', 'far{{123}}boo');
    assertText('far\\{{123}}boo', 'far\\{{123}}boo');
    assertText('far{{id:bern}}boo', 'far{{id:bern}}boo');
    assertText('far{{id:bern {{basel}}}}boo', 'far{{id:bern {{basel}}}}boo');
    assertText(
      'far{{id:bern {{id:basel}}}}boo',
      'far{{id:bern {{id:basel}}}}boo',
    );
    assertText(
      'far{{id:bern {{id2:basel}}}}boo',
      'far{{id:bern {{id2:basel}}}}boo',
    );
  });

  test('Parser, TM text', () {
    assertTextAndMarker('foo\${1:bar}}', 'foobar}', [Text, Placeholder, Text]);
    assertTextAndMarker('foo\${1:bar}\${2:foo}}', 'foobarfoo}', [
      Text,
      Placeholder,
      Placeholder,
      Text,
    ]);

    assertTextAndMarker('foo\${1:bar\\}\${2:foo}}', 'foobar}foo', [
      Text,
      Placeholder,
    ]);

    final [_, placeholder] = SnippetParser()
        .parse('foo\${1:bar\\}\${2:foo}}')
        .children;
    final children = (placeholder as Placeholder).children;

    expect(placeholder.index, 1);
    expect(children[0], isA<Text>());
    expect(children[0].text, 'bar}');
    expect(children[1], isA<Placeholder>());
    expect(children[1].text, 'foo');
  });

  test('Parser, placeholder', () {
    assertTextAndMarker('farboo', 'farboo', [Text]);
    assertTextAndMarker('far{{}}boo', 'far{{}}boo', [Text]);
    assertTextAndMarker('far{{123}}boo', 'far{{123}}boo', [Text]);
    assertTextAndMarker('far\\{{123}}boo', 'far\\{{123}}boo', [Text]);
  });

  test('Parser, literal code', () {
    assertTextAndMarker('far`123`boo', 'far`123`boo', [Text]);
    assertTextAndMarker('far\\`123\\`boo', 'far\\`123\\`boo', [Text]);
  });

  test('Parser, variables/tabstop', () {
    assertTextAndMarker('\$far-boo', '-boo', [Variable, Text]);
    assertTextAndMarker('\\\$far-boo', '\$far-boo', [Text]);
    assertTextAndMarker('far\$farboo', 'far', [Text, Variable]);
    assertTextAndMarker('far\${farboo}', 'far', [Text, Variable]);
    assertTextAndMarker('\$123', '', [Placeholder]);
    assertTextAndMarker('\$farboo', '', [Variable]);
    assertTextAndMarker('\$far12boo', '', [Variable]);
    assertTextAndMarker('000_\${far}_000', '000__000', [Text, Variable, Text]);
    assertTextAndMarker('FFF_\${TM_SELECTED_TEXT}_FFF\$0', 'FFF__FFF', [
      Text,
      Variable,
      Text,
      Placeholder,
    ]);
  });

  test('Parser, variables/placeholder with defaults', () {
    assertTextAndMarker('\${name:value}', 'value', [Variable]);
    assertTextAndMarker('\${1:value}', 'value', [Placeholder]);
    assertTextAndMarker('\${1:bar\${2:foo}bar}', 'barfoobar', [Placeholder]);

    assertTextAndMarker('\${name:value', '\${name:value', [Text]);
    assertTextAndMarker('\${1:bar\${2:foobar}', '\${1:barfoobar', [
      Text,
      Placeholder,
    ]);
  });

  test('Parser, variable transforms', () {
    assertTextAndMarker('\${foo///}', '', [Variable]);
    assertTextAndMarker('\${foo/regex/format/gmi}', '', [Variable]);
    assertTextAndMarker('\${foo/([A-Z][a-z])/format/}', '', [Variable]);

    // invalid regex
    assertTextAndMarker(
      '\${foo/([A-Z][a-z])/format/GMI}',
      '\${foo/([A-Z][a-z])/format/GMI}',
      [Text],
    );
    assertTextAndMarker(
      '\${foo/([A-Z][a-z])/format/funky}',
      '\${foo/([A-Z][a-z])/format/funky}',
      [Text],
    );
    assertTextAndMarker(
      '\${foo/([A-Z][a-z]/format/}',
      '\${foo/([A-Z][a-z]/format/}',
      [Text],
    );

    // tricky regex
    assertTextAndMarker('\${foo/m\\/atch/\$1/i}', '', [Variable]);
    assertMarker('\${foo/regex/format/options}', [Text]);

    // incomplete
    assertTextAndMarker('\${foo///', '\${foo///', [Text]);
    assertTextAndMarker(
      '\${foo/regex/format/options',
      '\${foo/regex/format/options',
      [Text],
    );

    // format string
    assertMarker('\${foo/.*/\${0:fooo}/i}', [Variable]);
    assertMarker('\${foo/.*/\${1}/i}', [Variable]);
    assertMarker('\${foo/.*/\$1/i}', [Variable]);
    assertMarker('\${foo/.*/This-\$1-encloses/i}', [Variable]);
    assertMarker('\${foo/.*/complex\${1:else}/i}', [Variable]);
    assertMarker('\${foo/.*/complex\${1:-else}/i}', [Variable]);
    assertMarker('\${foo/.*/complex\${1:+if}/i}', [Variable]);
    assertMarker('\${foo/.*/complex\${1:?if:else}/i}', [Variable]);
    assertMarker('\${foo/.*/complex\${1:/upcase}/i}', [Variable]);
  });

  test('Parser, placeholder transforms', () {
    assertTextAndMarker('\${1///}', '', [Placeholder]);
    assertTextAndMarker('\${1/regex/format/gmi}', '', [Placeholder]);
    assertTextAndMarker('\${1/([A-Z][a-z])/format/}', '', [Placeholder]);

    // tricky regex
    assertTextAndMarker('\${1/m\\/atch/\$1/i}', '', [Placeholder]);
    assertMarker('\${1/regex/format/options}', [Text]);

    // incomplete
    assertTextAndMarker('\${1///', '\${1///', [Text]);
    assertTextAndMarker(
      '\${1/regex/format/options',
      '\${1/regex/format/options',
      [Text],
    );
  });

  test('No way to escape forward slash in snippet regex #36715', () {
    assertMarker('\${TM_DIRECTORY/src\\//\$1/}', [Variable]);
  });

  test('No way to escape forward slash in snippet format section #37562', () {
    assertMarker('\${TM_SELECTED_TEXT/a/\\/\$1/g}', [Variable]);
    assertMarker('\${TM_SELECTED_TEXT/a/in\\/\$1ner/g}', [Variable]);
    assertMarker('\${TM_SELECTED_TEXT/a/end\\//g}', [Variable]);
  });

  test('Parser, placeholder with choice', () {
    assertTextAndMarker('\${1|one,two,three|}', 'one', [Placeholder]);
    assertTextAndMarker('\${1|one|}', 'one', [Placeholder]);
    assertTextAndMarker('\${1|one1,two2|}', 'one1', [Placeholder]);
    assertTextAndMarker('\${1|one1\\,two2|}', 'one1,two2', [Placeholder]);
    assertTextAndMarker('\${1|one1\\|two2|}', 'one1|two2', [Placeholder]);
    assertTextAndMarker('\${1|one1\\atwo2|}', 'one1\\atwo2', [Placeholder]);
    assertTextAndMarker('\${1|one,two,three,|}', '\${1|one,two,three,|}', [
      Text,
    ]);
    assertTextAndMarker('\${1|one,', '\${1|one,', [Text]);

    final snippet = SnippetParser().parse('\${1|one,two,three|}');
    final markers = <Marker>[];
    snippet.walk((marker) {
      markers.add(marker);
      return true;
    });
    expect(markers, [
      isA<Placeholder>(),
      isA<Choice>().having((choice) => choice.options, 'options', hasLength(3)),
    ]);
  });

  test('Snippet choices: unable to escape comma and pipe, #31521', () {
    assertTextAndMarker(
      'console.log(\${1|not\\, not, five, 5, 1   23|});',
      'console.log(not, not);',
      [Text, Placeholder, Text],
    );
  });

  test('Marker, toTextmateString()', () {
    void assertTextsnippetString(String input, String expected) {
      final snippet = SnippetParser().parse(input);
      final actual = snippet.toTextmateString();
      expect(actual, expected);
    }

    assertTextsnippetString('\$1', '\$1');
    assertTextsnippetString('\\\$1', '\\\$1');
    assertTextsnippetString(
      'console.log(\${1|not\\, not, five, 5, 1   23|});',
      'console.log(\${1|not\\, not, five, 5, 1   23|});',
    );
    assertTextsnippetString(
      'console.log(\${1|not\\, not, \\| five, 5, 1   23|});',
      'console.log(\${1|not\\, not, \\| five, 5, 1   23|});',
    );
    assertTextsnippetString(
      '\${1|cho\\,ices,wi\\|th,esc\\\\aping,chall\\\\\\,enges|}',
      '\${1|cho\\,ices,wi\\|th,esc\\\\aping,chall\\\\\\,enges|}',
    );
    assertTextsnippetString('this is text', 'this is text');
    assertTextsnippetString(
      'this \${1:is \${2:nested with \$var}}',
      'this \${1:is \${2:nested with \${var}}}',
    );
    assertTextsnippetString(
      'this \${1:is \${2:nested with \$var}}}',
      'this \${1:is \${2:nested with \${var}}}\\}',
    );
  });

  test('Marker, toTextmateString() <-> identity', () {
    void assertIdent(String input) {
      // full loop: (1) parse input, (2) generate textmate string, (3) parse, (4) ensure both trees are equal
      final snippet = SnippetParser().parse(input);
      final input2 = snippet.toTextmateString();
      final snippet2 = SnippetParser().parse(input2);

      void checkCheckChildren(Marker marker1, Marker marker2) {
        expect(marker1.runtimeType, marker2.runtimeType);
        expect(marker1.children.length, marker2.children.length);
        expect(marker1.text, marker2.text);
        for (var i = 0; i < marker1.children.length; i++) {
          checkCheckChildren(marker1.children[i], marker2.children[i]);
        }
      }

      checkCheckChildren(snippet, snippet2);
    }

    assertIdent('\$1');
    assertIdent('\\\$1');
    assertIdent('console.log(\${1|not\\, not, five, 5, 1   23|});');
    assertIdent('console.log(\${1|not\\, not, \\| five, 5, 1   23|});');
    assertIdent('this is text');
    assertIdent('this \${1:is \${2:nested with \$var}}');
    assertIdent('this \${1:is \${2:nested with \$var}}}');
    assertIdent('this \${1:is \${2:nested with \$var}} and repeating \$1');
  });

  test('Parser, choise marker', () {
    final placeholders = SnippetParser()
        .parse('\${1|one,two,three|}')
        .placeholders;

    expect(placeholders.length, 1);
    expect(placeholders[0].choice, isA<Choice>());
    expect(placeholders[0].children[0], isA<Choice>());
    expect((placeholders[0].children[0] as Choice).options.length, 3);

    assertText('\${1|one,two,three|}', 'one');
    assertText('\\\${1|one,two,three|}', '\${1|one,two,three|}');
    assertText('\${1\\|one,two,three|}', '\${1\\|one,two,three|}');
    assertText('\${1||}', '\${1||}');
  });

  test('Backslash character escape in choice tabstop doesn\'t work #58494', () {
    final placeholders = SnippetParser()
        .parse('\${1|\\,,},\$,\\|,\\\\|}')
        .placeholders;
    expect(placeholders.length, 1);
    expect(placeholders[0].choice, isA<Choice>());
  });

  test('Parser, only textmate', () {
    final p = SnippetParser();
    assertMarker(p.parse('far{{}}boo'), [Text]);
    assertMarker(p.parse('far{{123}}boo'), [Text]);
    assertMarker(p.parse('far\\{{123}}boo'), [Text]);

    assertMarker(p.parse('far\$0boo'), [Text, Placeholder, Text]);
    assertMarker(p.parse('far\${123}boo'), [Text, Placeholder, Text]);
    assertMarker(p.parse('far\\\${123}boo'), [Text]);
  });

  test('Parser, real world', () {
    var marker = SnippetParser()
        .parse('console.warn(\${1: \$TM_SELECTED_TEXT })')
        .children;

    expect(marker[0].text, 'console.warn(');
    expect(marker[1], isA<Placeholder>());
    expect(marker[2].text, ')');

    final placeholder = marker[1] as Placeholder;
    expect(placeholder.index, 1);
    expect(placeholder.children.length, 3);
    expect(placeholder.children[0], isA<Text>());
    expect(placeholder.children[1], isA<Variable>());
    expect(placeholder.children[2], isA<Text>());
    expect(placeholder.children[0].text, ' ');
    expect(placeholder.children[1].text, '');
    expect(placeholder.children[2].text, ' ');

    final nestedVariable = placeholder.children[1] as Variable;
    expect(nestedVariable.name, 'TM_SELECTED_TEXT');
    expect(nestedVariable.children.length, 0);

    marker = SnippetParser().parse('\$TM_SELECTED_TEXT').children;
    expect(marker.length, 1);
    expect(marker[0], isA<Variable>());
  });

  test('Parser, transform example', () {
    final children = SnippetParser()
        .parse('\${1:name} : \${2:type}\${3/\\s:=(.*)/\${1:+ :=}\${1}/};\n\$0')
        .children;

    //${1:name}
    expect(children[0], isA<Placeholder>());
    expect(children[0].children.length, 1);
    expect(children[0].children[0].text, 'name');
    expect((children[0] as Placeholder).transform, null);

    // :
    expect(children[1], isA<Text>());
    expect(children[1].text, ' : ');

    //${2:type}
    expect(children[2], isA<Placeholder>());
    expect(children[2].children.length, 1);
    expect(children[2].children[0].text, 'type');

    //${3/\\s:=(.*)/${1:+ :=}${1}/}
    expect(children[3], isA<Placeholder>());
    expect(children[3].children.length, 0);
    expect((children[3] as Placeholder).transform, isNotNull);
    final transform = (children[3] as Placeholder).transform!;
    expect(transform.expression.pattern, r'\s:=(.*)');
    expect(transform.parts.length, 2);
    expect(transform.parts[0], isA<FormatString>());
    expect((transform.parts[0] as FormatString).index, 1);
    expect((transform.parts[0] as FormatString).ifValue, ' :=');
    expect(transform.parts[1], isA<FormatString>());
    expect((transform.parts[1] as FormatString).index, 1);
    expect(children[4], isA<Text>());
    expect(children[4].text, ';\n');
  });

  // TODO @jrieken making this strictEqul causes circular json conversion errors
  test('Parser, default placeholder values', () {
    assertMarker('errorContext: `\${1:err}`, error: \$1', [
      Text,
      Placeholder,
      Text,
      Placeholder,
    ]);

    final [_, p1, _, p2] = SnippetParser()
        .parse('errorContext: `\${1:err}`, error:\$1')
        .children;

    expect((p1 as Placeholder).index, 1);
    expect(p1.children.length, 1);
    expect(p1.children[0].text, 'err');

    expect((p2 as Placeholder).index, 1);
    expect(p2.children.length, 1);
    expect(p2.children[0].text, 'err');
  });

  // TODO @jrieken making this strictEqul causes circular json conversion errors
  test('Parser, default placeholder values and one transform', () {
    assertMarker('errorContext: `\${1:err}`, error: \${1/err/ok/}', [
      Text,
      Placeholder,
      Text,
      Placeholder,
    ]);

    final [_, p3, _, p4] = SnippetParser()
        .parse('errorContext: `\${1:err}`, error:\${1/err/ok/}')
        .children;

    expect((p3 as Placeholder).index, 1);
    expect(p3.children.length, 1);
    expect(p3.children[0].text, 'err');
    expect(p3.transform, null);

    expect((p4 as Placeholder).index, 1);
    expect(p4.children.length, 1);
    expect(p4.children[0].text, 'err');
    expect(p4.transform, isNotNull);
  });

  test('Repeated snippet placeholder should always inherit, #31040', () {
    assertText('\${1:foo}-abc-\$1', 'foo-abc-foo');
    assertText('\${1:foo}-abc-\${1}', 'foo-abc-foo');
    assertText('\${1:foo}-abc-\${1:bar}', 'foo-abc-foo');
    assertText('\${1}-abc-\${1:foo}', 'foo-abc-foo');
  });

  test('backspace esapce in TM only, #16212', () {
    final actual = SnippetParser.asInsertText('Foo \\\\\${abc}bar');
    expect(actual, 'Foo \\bar');
  });

  test('colon as variable/placeholder value, #16717', () {
    var actual = SnippetParser.asInsertText('\${TM_SELECTED_TEXT:foo:bar}');
    expect(actual, 'foo:bar');

    actual = SnippetParser.asInsertText('\${1:foo:bar}');
    expect(actual, 'foo:bar');
  });

  test('incomplete placeholder', () {
    assertTextAndMarker('\${1:}', '', [Placeholder]);
  });

  test('marker#len', () {
    void assertLen(String template, List<int> lengths) {
      final snippet = SnippetParser().parse(template, insertFinalTabstop: true);
      final actual = <int>[];
      snippet.walk((marker) {
        actual.add(marker.length);
        return true;
      });
      expect(actual, lengths);
    }

    assertLen('text\$0', [4, 0]);
    assertLen('\$1text\$0', [0, 4, 0]);
    assertLen('te\$1xt\$0', [2, 0, 2, 0]);
    assertLen('errorContext: `\${1:err}`, error: \$0', [15, 0, 3, 10, 0]);
    assertLen('errorContext: `\${1:err}`, error: \$1\$0', [
      15,
      0,
      3,
      10,
      0,
      3,
      0,
    ]);
    assertLen('\$TM_SELECTED_TEXT\$0', [0, 0]);
    assertLen('\${TM_SELECTED_TEXT:def}\$0', [0, 3, 0]);
  });

  test('parser, parent node', () {
    var snippet = SnippetParser().parse(
      'This \${1:is \${2:nested}}\$0',
      insertFinalTabstop: true,
    );

    expect(snippet.placeholders.length, 3);
    var [first, second, ...] = snippet.placeholders;
    expect(first.index, 1);
    expect(second.index, 2);
    expect(second.parent, same(first));
    expect(first.parent, same(snippet));

    snippet = SnippetParser().parse(
      '\${VAR:default\${1:value}}\$0',
      insertFinalTabstop: true,
    );
    expect(snippet.placeholders.length, 2);
    first = snippet.placeholders.first;
    expect(first.index, 1);

    expect(snippet.children[0], isA<Variable>());
    expect(first.parent, same(snippet.children[0]));
  });

  test('TextmateSnippet#enclosingPlaceholders', () {
    final snippet = SnippetParser().parse(
      'This \${1:is \${2:nested}}\$0',
      insertFinalTabstop: true,
    );
    final [first, second, ...] = snippet.placeholders;

    expect(first.enclosingPlaceholders, isEmpty);
    expect(second.enclosingPlaceholders, [first]);
  });

  test('TextmateSnippet#offset', () {
    var snippet = SnippetParser().parse('te\$1xt', insertFinalTabstop: true);
    expect(snippet.offsetOf(snippet.children[0]), 0);
    expect(snippet.offsetOf(snippet.children[1]), 2);
    expect(snippet.offsetOf(snippet.children[2]), 2);

    snippet = SnippetParser().parse(
      '\${TM_SELECTED_TEXT:def}',
      insertFinalTabstop: true,
    );
    expect(snippet.offsetOf(snippet.children[0]), 0);
    expect(snippet.offsetOf(snippet.children[0].children[0]), 0);

    // forgein marker
    expect(snippet.offsetOf(Text('foo')), -1);
  });

  test('TextmateSnippet#placeholder', () {
    var snippet = SnippetParser().parse('te\$1xt\$0', insertFinalTabstop: true);
    var placeholders = snippet.placeholders;
    expect(placeholders.length, 2);

    snippet = SnippetParser().parse('te\$1xt\$1\$0', insertFinalTabstop: true);
    placeholders = snippet.placeholders;
    expect(placeholders.length, 3);

    snippet = SnippetParser().parse('te\$1xt\$2\$0', insertFinalTabstop: true);
    placeholders = snippet.placeholders;
    expect(placeholders.length, 3);

    snippet = SnippetParser().parse(
      '\${1:bar\${2:foo}bar}\$0',
      insertFinalTabstop: true,
    );
    placeholders = snippet.placeholders;
    expect(placeholders.length, 3);
  });

  test('TextmateSnippet#replace 1/2', () {
    final snippet = SnippetParser().parse(
      'aaa\${1:bbb\${2:ccc}}\$0',
      insertFinalTabstop: true,
    );

    expect(snippet.placeholders.length, 3);
    final [_, second, ...] = snippet.placeholders;
    expect(second.index, 2);

    final enclosing = second.enclosingPlaceholders;
    expect(enclosing.length, 1);
    expect(enclosing[0].index, 1);

    final nested = SnippetParser().parse(
      'ddd\$1eee\$0',
      insertFinalTabstop: true,
    );
    second.replaceWith(nested.children);

    expect(snippet.text, 'aaabbbdddeee');
    expect(snippet.placeholders.length, 4);
    expect(snippet.placeholders[0].index, 1);
    expect(snippet.placeholders[1].index, 1);
    expect(snippet.placeholders[2].index, 0);
    expect(snippet.placeholders[3].index, 0);

    final newEnclosing = snippet.placeholders[1].enclosingPlaceholders;
    expect(newEnclosing[0], same(snippet.placeholders[0]));
    expect(newEnclosing.length, 1);
    expect(newEnclosing[0].index, 1);
  });

  test('TextmateSnippet#replace 2/2', () {
    final snippet = SnippetParser().parse(
      'aaa\${1:bbb\${2:ccc}}\$0',
      insertFinalTabstop: true,
    );

    expect(snippet.placeholders.length, 3);
    final [_, second, ...] = snippet.placeholders;
    expect(second.index, 2);

    final nested = SnippetParser().parse('dddeee\$0', insertFinalTabstop: true);
    second.replaceWith(nested.children);

    expect(snippet.text, 'aaabbbdddeee');
    expect(snippet.placeholders.length, 3);
  });

  test('Snippet order for placeholders, #28185', () {
    final ten = Placeholder(10);
    final two = Placeholder(2);

    expect(Placeholder.compareByIndex(ten, two), 1);
  });

  test('Maximum call stack size exceeded, #28983', () {
    SnippetParser().parse('\${1:\${foo:\${1}}}');
  });

  test('Snippet can freeze the editor, #30407', () {
    final seen = <Marker>{};

    seen.clear();
    SnippetParser()
        .parse(
          'class \${1:\${TM_FILENAME/(?:\\A|_)([A-Za-z0-9]+)(?:\\.rb)?/(?2::\\u\$1)/g}} < \${2:Application}Controller\n  \$3\nend',
        )
        .walk((marker) {
          expect(seen.add(marker), isTrue);
          return true;
        });

    seen.clear();
    SnippetParser().parse('\${1:\${FOO:abc\$1def}}').walk((marker) {
      expect(seen.add(marker), isTrue);
      return true;
    });
  });

  test('Snippets: make parser ignore `\${0|choice|}`, #31599', () {
    assertTextAndMarker('\${0|foo,bar|}', '\${0|foo,bar|}', [Text]);
    assertTextAndMarker('\${1|foo,bar|}', 'foo', [Placeholder]);
  });

  test('Transform -> FormatString#resolve', () {
    // shorthand functions
    expect(
      const FormatString(1, shorthandName: 'upcase').resolve('foo'),
      'FOO',
    );
    expect(
      const FormatString(1, shorthandName: 'downcase').resolve('FOO'),
      'foo',
    );
    expect(
      const FormatString(1, shorthandName: 'capitalize').resolve('bar'),
      'Bar',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'capitalize',
      ).resolve('bar no repeat'),
      'Bar no repeat',
    );
    expect(
      const FormatString(1, shorthandName: 'pascalcase').resolve('bar-foo'),
      'BarFoo',
    );
    expect(
      const FormatString(1, shorthandName: 'pascalcase').resolve('bar-42-foo'),
      'Bar42Foo',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'pascalcase',
      ).resolve('snake_AndPascalCase'),
      'SnakeAndPascalCase',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'pascalcase',
      ).resolve('kebab-AndPascalCase'),
      'KebabAndPascalCase',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'pascalcase',
      ).resolve('_justPascalCase'),
      'JustPascalCase',
    );
    expect(
      const FormatString(1, shorthandName: 'camelcase').resolve('bar-foo'),
      'barFoo',
    );
    expect(
      const FormatString(1, shorthandName: 'camelcase').resolve('bar-42-foo'),
      'bar42Foo',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'camelcase',
      ).resolve('snake_AndCamelCase'),
      'snakeAndCamelCase',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'camelcase',
      ).resolve('kebab-AndCamelCase'),
      'kebabAndCamelCase',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'camelcase',
      ).resolve('_JustCamelCase'),
      'justCamelCase',
    );
    expect(
      const FormatString(1, shorthandName: 'kebabcase').resolve('barFoo'),
      'bar-foo',
    );
    expect(
      const FormatString(1, shorthandName: 'kebabcase').resolve('BarFoo'),
      'bar-foo',
    );
    expect(
      const FormatString(1, shorthandName: 'kebabcase').resolve('ABarFoo'),
      'a-bar-foo',
    );
    expect(
      const FormatString(1, shorthandName: 'kebabcase').resolve('bar42Foo'),
      'bar42-foo',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve('snake_AndPascalCase'),
      'snake-and-pascal-case',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve('kebab-AndCamelCase'),
      'kebab-and-camel-case',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve('_justPascalCase'),
      'just-pascal-case',
    );
    expect(
      const FormatString(1, shorthandName: 'kebabcase').resolve('__UPCASE__'),
      'upcase',
    );
    expect(
      const FormatString(1, shorthandName: 'kebabcase').resolve('__BAR_FOO__'),
      'bar-foo',
    );
    expect(
      const FormatString(1, shorthandName: 'snakecase').resolve('bar-foo'),
      'bar_foo',
    );
    expect(
      const FormatString(1, shorthandName: 'snakecase').resolve('bar-42-foo'),
      'bar_42_foo',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'snakecase',
      ).resolve('snake_AndPascalCase'),
      'snake_and_pascal_case',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'snakecase',
      ).resolve('kebab-AndPascalCase'),
      'kebab_and_pascal_case',
    );
    expect(
      const FormatString(
        1,
        shorthandName: 'snakecase',
      ).resolve('_justPascalCase'),
      '_just_pascal_case',
    );
    expect(
      const FormatString(1, shorthandName: 'notKnown').resolve('input'),
      'input',
    );

    // if
    expect(const FormatString(1, ifValue: 'foo').resolve(null), '');
    expect(const FormatString(1, ifValue: 'foo').resolve(''), '');
    expect(const FormatString(1, ifValue: 'foo').resolve('bar'), 'foo');

    // else
    expect(const FormatString(1, elseValue: 'foo').resolve(null), 'foo');
    expect(const FormatString(1, elseValue: 'foo').resolve(''), 'foo');
    expect(const FormatString(1, elseValue: 'foo').resolve('bar'), 'bar');

    // if-else
    expect(
      const FormatString(1, ifValue: 'bar', elseValue: 'foo').resolve(null),
      'foo',
    );
    expect(
      const FormatString(1, ifValue: 'bar', elseValue: 'foo').resolve(''),
      'foo',
    );
    expect(
      const FormatString(1, ifValue: 'bar', elseValue: 'foo').resolve('baz'),
      'bar',
    );
  });

  test('Unicode Variable Transformations', () {
    void assertTransform(
      String transformName,
      String varName,
      String expected,
    ) {
      final snippet = SnippetParser().parse(
        '\${$varName/(.*)/\${1:/$transformName}/}',
      );
      final variable = snippet.children[0] as Variable;
      variable.resolve(const _Words());
      expect(
        variable.text,
        expected,
        reason: '$transformName failed for $varName',
      );
    }

    assertTransform('kebabcase', 'RUSSIAN', 'один-два');
    assertTransform('kebabcase', 'GREEK', 'ένας-δύο');
    assertTransform('snakecase', 'RUSSIAN', 'один_два');
    assertTransform('snakecase', 'GREEK', 'ένας_δύο');
    assertTransform('camelcase', 'RUSSIAN', 'одинДва');
    assertTransform('camelcase', 'GREEK', 'έναςΔύο');
    assertTransform('pascalcase', 'RUSSIAN', 'ОдинДва');
    assertTransform('pascalcase', 'GREEK', 'ΈναςΔύο');
    assertTransform('upcase', 'RUSSIAN', 'ОДИНДВА');
    assertTransform('downcase', 'RUSSIAN', 'одиндва');
    assertTransform('kebabcase', 'TURKISH', 'istanbul-lı');
    assertTransform('pascalcase', 'TURKISH', 'IstanbulLı');
    assertTransform('upcase', 'JAPANESE', 'こんにちは');
    assertTransform('kebabcase', 'JAPANESE', 'こんにちは');
  });

  test('Snippet variable transformation doesn\'t work if regex is complicated and snippet body contains \'\$\$\' #55627', () {
    final snippet = SnippetParser().parse(
      'final fileName = "\${TM_FILENAME/(.*)\\..+\$/\$1/}"',
    );
    expect(
      snippet.toTextmateString(),
      'final fileName = "\${TM_FILENAME/(.*)\\..+\$/\${1}/}"',
    );
  });

  test('[BUG] HTML attribute suggestions: Snippet session does not have end-position set, #33147', () {
    final placeholders = SnippetParser()
        .parse('src="\$1"', insertFinalTabstop: true)
        .placeholders;
    final [first, second] = placeholders;

    expect(placeholders.length, 2);
    expect(first.index, 1);
    expect(second.index, 0);
  });

  test('Snippet optional transforms are not applied correctly when reusing the same variable, #37702', () {
    final transform = Transform.of('^(.)|-(.)', const [
      FormatString(1, shorthandName: 'upcase'),
      FormatString(2, shorthandName: 'upcase'),
    ], flags: 'g')!;

    expect(TransformRunner().run(transform, 'my-file-name'), 'MyFileName');
    expect(TransformRunner().run(transform, 'my-file-name'), 'MyFileName');
  });

  test('problem with snippets regex #40570', () {
    final snippet = SnippetParser().parse(
      '\${TM_DIRECTORY/.*src[\\/](.*)/\$1/}',
    );
    assertMarker(snippet, [Variable]);
  });

  test('Variable transformation doesn\'t work if undefined variables are used in the same snippet #51769', () {
    final transform = Transform.of('foo', const [
      TransformText('bar'),
    ], flags: 'gi')!;
    expect(transform.toTextmateString(), '/foo/bar/ig');
  });

  test('transform serialization joins children without comma', () {
    final transform = Transform.of('foo', const [
      FormatString(1, shorthandName: 'upcase'),
      TransformText('_'),
    ], flags: 'g')!;
    final serialized = transform.toTextmateString();
    expect(serialized, r'/foo/${1:/upcase}_/g');

    final snippet = SnippetParser().parse('\${TM_FILENAME$serialized}');
    expect(snippet.toTextmateString(), '\${TM_FILENAME$serialized}');
  });

  test('Snippet parser freeze #53144', () {
    final snippet = SnippetParser().parse(
      '\${1/(void\$)|(.+)/\${1:?-\treturn nil;}/}',
    );
    assertMarker(snippet, [Placeholder]);
  });

  test('snippets variable not resolved in JSON proposal #52931', () {
    assertTextAndMarker('FOO\${1:/bin/bash}', 'FOO/bin/bash', [
      Text,
      Placeholder,
    ]);
  });

  test('Mirroring sequence of nested placeholders not selected properly on backjumping #58736', () {
    final snippet = SnippetParser().parse(
      '\${3:nest1 \${1:nest2 \${2:nest3}}} \$3',
    );
    expect(snippet.children.length, 3);
    expect(snippet.children[0], isA<Placeholder>());
    expect(snippet.children[1], isA<Text>());
    expect(snippet.children[2], isA<Placeholder>());

    void assertParent(Marker marker) {
      marker.children.forEach(assertParent);
      if (marker is! Placeholder) {
        return;
      }
      expect(marker.snippet, same(snippet));
    }

    final [_, _, clone] = snippet.children;
    assertParent(clone);
  });

  test('Backspace can\'t be escaped in snippet variable transforms #65412', () {
    final snippet = SnippetParser().parse(
      'namespace \${TM_DIRECTORY/[\\/]/\\\\/g};',
    );
    assertMarker(snippet, [Text, Variable, Text]);
  });

  test('Snippet cannot escape closing bracket inside conditional insertion variable replacement #78883', () {
    final snippet = SnippetParser().parse(
      '\${TM_DIRECTORY/(.+)/\${1:+import { hello \\} from world}/}',
    );
    final variable = snippet.children[0] as Variable;
    expect(snippet.children.length, 1);
    expect(variable, isA<Variable>());
    expect(variable.transform, isNotNull);
    expect(variable.transform!.parts.length, 1);
    expect(variable.transform!.parts[0], isA<FormatString>());
    expect(
      (variable.transform!.parts[0] as FormatString).ifValue,
      'import { hello } from world',
    );
    expect((variable.transform!.parts[0] as FormatString).elseValue, null);
  });

  test('Snippet escape backslashes inside conditional insertion variable replacement #80394', () {
    final snippet = SnippetParser().parse('\${CURRENT_YEAR/(.+)/\${1:+\\\\}/}');
    final variable = snippet.children[0] as Variable;
    expect(snippet.children.length, 1);
    expect(variable, isA<Variable>());
    expect(variable.transform, isNotNull);
    expect(variable.transform!.parts.length, 1);
    expect(variable.transform!.parts[0], isA<FormatString>());
    expect((variable.transform!.parts[0] as FormatString).ifValue, '\\');
    expect((variable.transform!.parts[0] as FormatString).elseValue, null);
  });

  test('Snippet placeholder empty right after expansion #152553', () {
    final snippet = SnippetParser().parse('\${1:prog}: \${2:\$1.cc} - \$2');
    final actual = snippet.text;
    expect(actual, 'prog: prog.cc - prog.cc');

    final snippet2 = SnippetParser().parse(
      '\${1:prog}: \${3:\${2:\$1.cc}.33} - \$2 \$3',
    );
    final actual2 = snippet2.text;
    expect(actual2, 'prog: prog.cc.33 - prog.cc prog.cc.33');

    // cyclic references of placeholders
    final snippet3 = SnippetParser().parse('\${1:\$2.one} <> \${2:\$1.two}');
    final actual3 = snippet3.text;
    expect(actual3, '.two.one.two.one <> .one.two.one.two');
  });

  test('Snippet choices are incorrectly escaped/applied #180132', () {
    assertTextAndMarker('\${1|aaa\$aaa|}bbb\\\$bbb', 'aaa\$aaabbb\$bbb', [
      Placeholder,
      Text,
    ]);
  });
}

class const _Words() implements IVariableResolver {
  @override
  String? resolve(Variable variable) => switch (variable.name) {
    'RUSSIAN' => 'одинДва',
    'GREEK' => 'έναςΔύο',
    'TURKISH' => 'istanbulLı',
    'JAPANESE' => 'こんにちは',
    _ => null,
  };
}
