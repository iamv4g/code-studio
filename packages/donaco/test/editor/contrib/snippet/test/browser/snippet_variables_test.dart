// Upstream: src/vs/editor/contrib/snippet/test/browser/snippetVariables.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_parser.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_variables.dart';
import 'package:test/test.dart';

import '../../../../test/common/test_text_model.dart';

void main() {
  late TextModel model;
  late IVariableResolver resolver;

  setUp(() {
    model = createTextModel(
      [
        'this is line one',
        'this is line two',
        '    this is line three',
      ].join('\n'),
      uri: ResourceUri.parse('file:///foo/files/text.txt'),
    );

    resolver = CompositeSnippetVariableResolver([
      ModelBasedVariableResolver(SnippetEnvironment(), model),
      SelectionBasedVariableResolver(model, const Selection(1, 1, 1, 1), 0),
    ]);
  });

  tearDown(() => model.dispose());

  void assertVariableResolve(
    IVariableResolver resolver,
    String varName, [
    String? expected,
  ]) {
    final snippet = SnippetParser().parse('\$$varName');
    final variable = snippet.children[0] as Variable;
    final isResolved = variable.resolve(resolver);
    expect(isResolved ? variable.text : null, expected, reason: varName);
  }

  ITextModel createModelAt(String uri) {
    final model = createTextModel('', uri: ResourceUri.parse(uri));
    addTearDown(model.dispose);
    return model;
  }

  IVariableResolver forFile(String uri, [SnippetEnvironment? environment]) =>
      ModelBasedVariableResolver(
        environment ?? SnippetEnvironment(),
        createModelAt(uri),
      );

  test('editor variables, basics', () {
    assertVariableResolve(resolver, 'TM_FILENAME', 'text.txt');
    assertVariableResolve(resolver, 'something');
  });

  test('editor variables, file/dir', () {
    assertVariableResolve(resolver, 'TM_FILENAME', 'text.txt');
    assertVariableResolve(resolver, 'TM_DIRECTORY', '/foo/files');
    assertVariableResolve(resolver, 'TM_DIRECTORY_BASE', 'files');
    assertVariableResolve(resolver, 'TM_FILEPATH', '/foo/files/text.txt');

    resolver = forFile('http://www.pb.o/abc/def/ghi');
    assertVariableResolve(resolver, 'TM_FILENAME', 'ghi');
    assertVariableResolve(resolver, 'TM_DIRECTORY', '/abc/def');
    assertVariableResolve(resolver, 'TM_DIRECTORY_BASE', 'def');
    assertVariableResolve(resolver, 'TM_FILEPATH', '/abc/def/ghi');

    resolver = forFile('mem:fff.ts');
    assertVariableResolve(resolver, 'TM_DIRECTORY', '');
    assertVariableResolve(resolver, 'TM_DIRECTORY_BASE', '');
    assertVariableResolve(resolver, 'TM_FILEPATH', 'fff.ts');
  });

  test("Path delimiters in code snippet variables aren't specific to remote OS #76840", () {
    final resolver = CompositeSnippetVariableResolver([
      forFile('foo:///foo/files/text.txt', _Bars()),
    ]);

    assertVariableResolve(resolver, 'TM_FILEPATH', '|foo|files|text.txt');
  });

  test('editor variables, selection', () {
    resolver = SelectionBasedVariableResolver(
      model,
      const Selection(1, 2, 2, 3),
      0,
    );
    assertVariableResolve(resolver, 'TM_SELECTED_TEXT', 'his is line one\nth');
    assertVariableResolve(resolver, 'TM_CURRENT_LINE', 'this is line two');
    assertVariableResolve(resolver, 'TM_LINE_INDEX', '1');
    assertVariableResolve(resolver, 'TM_LINE_NUMBER', '2');
    assertVariableResolve(resolver, 'CURSOR_INDEX', '0');
    assertVariableResolve(resolver, 'CURSOR_NUMBER', '1');

    resolver = SelectionBasedVariableResolver(
      model,
      const Selection(1, 2, 2, 3),
      4,
    );
    assertVariableResolve(resolver, 'CURSOR_INDEX', '4');
    assertVariableResolve(resolver, 'CURSOR_NUMBER', '5');

    resolver = SelectionBasedVariableResolver(
      model,
      const Selection(2, 3, 1, 2),
      0,
    );
    assertVariableResolve(resolver, 'TM_SELECTED_TEXT', 'his is line one\nth');
    assertVariableResolve(resolver, 'TM_CURRENT_LINE', 'this is line one');
    assertVariableResolve(resolver, 'TM_LINE_INDEX', '0');
    assertVariableResolve(resolver, 'TM_LINE_NUMBER', '1');

    resolver = SelectionBasedVariableResolver(
      model,
      const Selection(1, 2, 1, 2),
      0,
    );
    assertVariableResolve(resolver, 'TM_SELECTED_TEXT');

    assertVariableResolve(resolver, 'TM_CURRENT_WORD', 'this');

    resolver = SelectionBasedVariableResolver(
      model,
      const Selection(3, 1, 3, 1),
      0,
    );
    assertVariableResolve(resolver, 'TM_CURRENT_WORD');
  });

  test('TextmateSnippet, resolve variable', () {
    final snippet = SnippetParser().parse(
      r'"$TM_CURRENT_WORD"',
      insertFinalTabstop: true,
    );
    expect(snippet.text, '""');
    snippet.resolveVariables(resolver);
    expect(snippet.text, '"this"');
  });

  test('TextmateSnippet, resolve variable with default', () {
    final snippet = SnippetParser().parse(
      r'"${TM_CURRENT_WORD:foo}"',
      insertFinalTabstop: true,
    );
    expect(snippet.text, '"foo"');
    snippet.resolveVariables(resolver);
    expect(snippet.text, '"this"');
  });

  test('More useful environment variables for snippets, #32737', () {
    assertVariableResolve(resolver, 'TM_FILENAME_BASE', 'text');

    resolver = forFile('http://www.pb.o/abc/def/ghi');
    assertVariableResolve(resolver, 'TM_FILENAME_BASE', 'ghi');

    resolver = forFile('mem:.git');
    assertVariableResolve(resolver, 'TM_FILENAME_BASE', '.git');

    resolver = forFile('mem:foo.');
    assertVariableResolve(resolver, 'TM_FILENAME_BASE', 'foo');
  });

  void assertVariableResolve2(
    String input,
    String expected, [
    String? varValue,
  ]) {
    final snippet = SnippetParser().parse(input)
      ..resolveVariables(_Always(varValue));
    expect(snippet.text, expected);
  }

  test('Variable Snippet Transform', () {
    final snippet = SnippetParser().parse(
      r'name=${TM_FILENAME/(.*)\..+$/$1/}',
      insertFinalTabstop: true,
    );
    snippet.resolveVariables(resolver);
    expect(snippet.text, 'name=text');

    assertVariableResolve2(r'${ThisIsAVar/([A-Z]).*(Var)/$2/}', 'Var');
    assertVariableResolve2(
      r'${ThisIsAVar/([A-Z]).*(Var)/$2-${1:/downcase}/}',
      'Var-t',
    );
    assertVariableResolve2(r'${Foo/(.*)/${1:+Bar}/img}', 'Bar');

    // https://github.com/microsoft/vscode/issues/33162
    assertVariableResolve2(
      r'export default class ${TM_FILENAME/(\w+)\.js/$1/g}',
      'export default class FooFile',
      'FooFile.js',
    );

    assertVariableResolve2(
      r'${foobarfoobar/(foo)/${1:+FAR}/g}',
      'FARbarFARbar',
    ); // global
    assertVariableResolve2(
      r'${foobarfoobar/(foo)/${1:+FAR}/}',
      'FARbarfoobar',
    ); // first match
    assertVariableResolve2(
      r'${foobarfoobar/(bazz)/${1:+FAR}/g}',
      'foobarfoobar',
    ); // no match, no else

    assertVariableResolve2(
      r'${foobarfoobar/(foo)/${2:+FAR}/g}',
      'barbar',
    ); // bad group reference
  });

  test('Snippet transforms do not handle regex with alternatives or optional matches, #36089', () {
    const pascal =
        r'${TM_FILENAME/^(.)|(?:-(.))|(\.js)/${1:/upcase}${2:/upcase}/g}';
    assertVariableResolve2(pascal, 'MyClass', 'my-class.js');

    // no hyphens
    assertVariableResolve2(pascal, 'Myclass', 'myclass.js');

    // none matching suffix
    assertVariableResolve2(pascal, 'Myclass.foo', 'myclass.foo');

    // more than one hyphen
    assertVariableResolve2(pascal, 'ThisIsAFile', 'this-is-a-file.js');

    // KEBAB CASE
    const kebab =
        r'${TM_FILENAME_BASE/([A-Z][a-z]+)([A-Z][a-z]+$)?/${1:/downcase}-${2:/downcase}/g}';
    assertVariableResolve2(kebab, 'capital-case', 'CapitalCase');
    assertVariableResolve2(kebab, 'capital-case-more', 'CapitalCaseMore');
  });

  IVariableResolver forClipboard(
    String? text,
    int index,
    int count, {
    bool isSpread = true,
  }) => ClipboardBasedVariableResolver(
    SnippetClipboard(text, selectionCount: count, isSpread: isSpread),
    index,
  );

  test('Add variable to insert value from clipboard to a snippet #40153', () {
    assertVariableResolve(forClipboard(null, 1, 0), 'CLIPBOARD');
    assertVariableResolve(forClipboard('', 1, 0), 'CLIPBOARD');
    assertVariableResolve(forClipboard('foo', 1, 0), 'CLIPBOARD', 'foo');
    assertVariableResolve(forClipboard('foo', 1, 0), 'foo');
    assertVariableResolve(forClipboard('foo', 1, 0), 'cLIPBOARD');
  });

  test(
    'Add variable to insert value from clipboard to a snippet #40153, 2',
    () {
      assertVariableResolve(forClipboard('line1', 1, 2), 'CLIPBOARD', 'line1');
      assertVariableResolve(
        forClipboard('line1\nline2\nline3', 1, 2),
        'CLIPBOARD',
        'line1\nline2\nline3',
      );

      assertVariableResolve(
        forClipboard('line1\nline2', 1, 2),
        'CLIPBOARD',
        'line2',
      );
      assertVariableResolve(
        forClipboard('line1\nline2', 0, 2),
        'CLIPBOARD',
        'line1',
      );

      assertVariableResolve(
        forClipboard('line1\nline2', 0, 2, isSpread: false),
        'CLIPBOARD',
        'line1\nline2',
      );
    },
  );

  const timeVariables = [
    ...['CURRENT_YEAR', 'CURRENT_YEAR_SHORT', 'CURRENT_MONTH', 'CURRENT_DATE'],
    ...['CURRENT_HOUR', 'CURRENT_MINUTE', 'CURRENT_SECOND'],
    ...['CURRENT_MILLISECOND', 'CURRENT_DAY_NAME', 'CURRENT_DAY_NAME_SHORT'],
    ...['CURRENT_MONTH_NAME', 'CURRENT_MONTH_NAME_SHORT'],
    ...['CURRENT_SECONDS_UNIX', 'CURRENT_MILLISECONDS_UNIX'],
    ...['CURRENT_TIMEZONE_OFFSET', 'CURRENT_TIMEZONE_NAME'],
  ];

  test('Add time variables for snippets #41631, #43140', () {
    final resolver = TimeBasedVariableResolver(SnippetEnvironment());

    for (final name in timeVariables) {
      final variable = SnippetParser().parse('\$$name').children[0] as Variable;
      expect(
        variable.resolve(resolver),
        isTrue,
        reason: '$name failed to resolve',
      );
    }
  });

  test('Time-based snippet variables have deterministic millisecond and unix values', () {
    final now = DateTime.utc(2024, 4, 15, 12, 34, 56, 7);
    final resolver = TimeBasedVariableResolver(_At(now));

    assertVariableResolve(resolver, 'CURRENT_YEAR', '2024');
    assertVariableResolve(resolver, 'CURRENT_YEAR_SHORT', '24');
    assertVariableResolve(resolver, 'CURRENT_MONTH', '04');
    assertVariableResolve(resolver, 'CURRENT_DATE', '15');
    assertVariableResolve(resolver, 'CURRENT_HOUR', '12');
    assertVariableResolve(resolver, 'CURRENT_MINUTE', '34');
    assertVariableResolve(resolver, 'CURRENT_SECOND', '56');
    assertVariableResolve(resolver, 'CURRENT_MILLISECOND', '007');
    assertVariableResolve(resolver, 'CURRENT_SECONDS_UNIX', '1713184496');
    assertVariableResolve(
      resolver,
      'CURRENT_MILLISECONDS_UNIX',
      '1713184496007',
    );
  });

  test('Time-based snippet variables resolve to the same values even as time progresses', () {
    final snippetText = timeVariables.map((name) => '\$$name').join('\n');
    final environment = _At(DateTime(1970));
    final resolver = TimeBasedVariableResolver(environment);

    String resolve() =>
        (SnippetParser().parse(snippetText)..resolveVariables(resolver)).text;
    final firstResolve = resolve();
    // 1 year + 1 day + 1 hour + 1 minute + 1 second
    environment.time = environment.time.add(
      const Duration(days: 366, hours: 1, minutes: 1, seconds: 1),
    );
    expect(resolve(), firstResolve);
  });

  test("creating snippet - format-condition doesn't work #53617", () {
    final snippet = SnippetParser().parse(
      r'${TM_LINE_NUMBER/(10)/${1:?It is:It is not}/} line 10',
      insertFinalTabstop: true,
    );
    snippet.resolveVariables(const _Always('10'));
    expect(snippet.text, 'It is line 10');

    snippet.resolveVariables(const _Always('11'));
    expect(snippet.text, 'It is not line 10');
  });

  test('Add workspace name and folder variables for snippets #68261', () {
    final environment = _InWorkspace();
    final resolver = WorkspaceBasedVariableResolver(environment);

    // empty workspace
    assertVariableResolve(resolver, 'WORKSPACE_NAME');
    assertVariableResolve(resolver, 'WORKSPACE_FOLDER');

    // single folder workspace without config
    environment.workspace = .folder(ResourceUri.file('/folderName'));
    assertVariableResolve(resolver, 'WORKSPACE_NAME', 'folderName');
    assertVariableResolve(resolver, 'WORKSPACE_FOLDER', '/folderName');

    // workspace with config
    environment.workspace = .file(
      ResourceUri.file('testWorkspace.code-workspace'),
    );
    assertVariableResolve(resolver, 'WORKSPACE_NAME', 'testWorkspace');
    assertVariableResolve(resolver, 'WORKSPACE_FOLDER', '/');
  });

  test('Add RELATIVE_FILEPATH snippet variable #114208', () {
    // empty workspace
    const uri = 'file:///foo/files/text.txt';
    final environment = _InWorkspace();
    resolver = forFile(uri, environment);
    assertVariableResolve(resolver, 'RELATIVE_FILEPATH', '/foo/files/text.txt');

    // single folder workspace
    environment.workspace = .folder(ResourceUri.file('/foo'));
    assertVariableResolve(resolver, 'RELATIVE_FILEPATH', 'files/text.txt');
  });
}

class _Bars() extends SnippetEnvironment {
  @override
  String labelOf(ResourceUri uri, {required bool isRelative}) =>
      uri.fsPath.replaceAll(RegExp(r'[/\\]'), '|');
}

class _At(var DateTime time) extends SnippetEnvironment {
  @override
  DateTime now() => time;
}

class _InWorkspace() extends SnippetEnvironment {
  @override
  SnippetWorkspace? workspace;
}

/// Its name if there is no text.
class const _Always(final String? _text) implements IVariableResolver {
  @override
  String resolve(Variable variable) => _text ?? variable.name;
}
