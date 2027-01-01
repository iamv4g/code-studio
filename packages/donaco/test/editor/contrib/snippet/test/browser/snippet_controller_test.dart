/*---------------------------------------------------------------------------------------------
 *  Copyright (c) Microsoft Corporation. All rights reserved.
 *  Licensed under the MIT License. See License.txt in the project root for license information.
 *--------------------------------------------------------------------------------------------*/
// Upstream: src/vs/editor/contrib/snippet/test/browser/snippetController2.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';

void main() {
  late SnippetController ctrl;
  late CodeEditor editor;
  late TextModel model;

  void assertSelections(CodeEditor editor, List<Selection> expected) =>
      expect(editor.selections, expected);

  ({bool inSnippet, bool hasPrev, bool hasNext}) getContextState() => (
    inSnippet: ctrl.isInSnippet.get(),
    hasPrev: ctrl.hasPreviousTabstop,
    hasNext: ctrl.hasNextTabstop,
  );

  void assertContextKeys(bool inSnippet, bool hasPrev, bool hasNext) => expect(
    getContextState(),
    (inSnippet: inSnippet, hasPrev: hasPrev, hasNext: hasNext),
  );

  setUp(() {
    model = createTextModel('if\n    \$state\nfi');
    editor = createWholeEditor('', model: model);
    editor.viewModel.hasFocus = true;
    ctrl = editor.getContribution(SnippetController.contribution)!;
    editor.selections = [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ];
    expect(model.eol, '\n');
  });

  test('creation', () {
    assertContextKeys(false, false, false);
  });

  test('insert, insert -> abort', () {
    ctrl.insert(r'foo${1:bar}foo$0');
    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);

    ctrl.cancel();
    assertContextKeys(false, false, false);
    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);
  });

  test('insert, insert -> tab, tab, done', () {
    ctrl.insert(r'${1:one}${2:two}$0');
    assertContextKeys(true, false, true);

    ctrl.next();
    assertContextKeys(true, true, true);

    ctrl.next();
    assertContextKeys(false, false, false);

    editor.type('\t');
    expect(ctrl.isInSnippet.get(), isFalse);
    expect(ctrl.hasNextTabstop, isFalse);
    expect(ctrl.hasPreviousTabstop, isFalse);
  });

  test('insert, insert -> cursor moves out (left/right)', () {
    ctrl.insert(r'foo${1:bar}foo$0');
    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);

    // bad selection change
    editor.selections = [
      const Selection(1, 12, 1, 12),
      const Selection(2, 16, 2, 16),
    ];
    assertContextKeys(false, false, false);
  });

  test('insert, insert -> cursor moves out (up/down)', () {
    ctrl.insert(r'foo${1:bar}foo$0');
    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);

    // bad selection change
    editor.selections = [
      const Selection(2, 4, 2, 7),
      const Selection(3, 8, 3, 11),
    ];
    assertContextKeys(false, false, false);
  });

  test('insert, insert -> cursors collapse', () {
    ctrl.insert(r'foo${1:bar}foo$0');
    expect(ctrl.isInSnippet.get(), isTrue);
    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);

    // bad selection change
    editor.selections = [const Selection(1, 4, 1, 7)];
    assertContextKeys(false, false, false);
  });

  test('insert, insert plain text -> no snippet mode', () {
    ctrl.insert('foobar');
    assertContextKeys(false, false, false);
    assertSelections(editor, [
      const Selection(1, 7, 1, 7),
      const Selection(2, 11, 2, 11),
    ]);
  });

  test('insert, delete snippet text', () {
    ctrl.insert(r'${1:foobar}$0');
    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 1, 1, 7),
      const Selection(2, 5, 2, 11),
    ]);

    editor.cut();
    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ]);

    editor.type('abc');
    assertContextKeys(true, false, true);

    ctrl.next();
    assertContextKeys(false, false, false);

    editor.runCommand('tab');
    assertContextKeys(false, false, false);

    // editor.type('abc');
    // assertContextKeys(false, false, false);
  });

  test('insert, nested trivial snippet', () {
    ctrl.insert(r'${1:foo}bar$0');
    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 1, 1, 4),
      const Selection(2, 5, 2, 8),
    ]);

    ctrl.insert(r'FOO$0');
    assertSelections(editor, [
      const Selection(1, 4, 1, 4),
      const Selection(2, 8, 2, 8),
    ]);
    assertContextKeys(true, false, true);

    ctrl.next();
    assertSelections(editor, [
      const Selection(1, 7, 1, 7),
      const Selection(2, 11, 2, 11),
    ]);
    assertContextKeys(false, false, false);
  });

  test('insert, nested snippet', () {
    ctrl.insert(r'${1:foobar}$0');
    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 1, 1, 7),
      const Selection(2, 5, 2, 11),
    ]);

    ctrl.insert(r'far$1boo$0');
    assertSelections(editor, [
      const Selection(1, 4, 1, 4),
      const Selection(2, 8, 2, 8),
    ]);
    assertContextKeys(true, false, true);

    ctrl.next();
    assertSelections(editor, [
      const Selection(1, 7, 1, 7),
      const Selection(2, 11, 2, 11),
    ]);
    assertContextKeys(true, true, true);

    ctrl.next();
    assertSelections(editor, [
      const Selection(1, 7, 1, 7),
      const Selection(2, 11, 2, 11),
    ]);
    assertContextKeys(false, false, false);
  });

  test('insert, nested plain text', () {
    ctrl.insert(r'${1:foobar}$0');
    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 1, 1, 7),
      const Selection(2, 5, 2, 11),
    ]);

    ctrl.insert('farboo');
    assertSelections(editor, [
      const Selection(1, 7, 1, 7),
      const Selection(2, 11, 2, 11),
    ]);
    assertContextKeys(true, false, true);

    ctrl.next();
    assertSelections(editor, [
      const Selection(1, 7, 1, 7),
      const Selection(2, 11, 2, 11),
    ]);
    assertContextKeys(false, false, false);
  });

  test('Nested snippets without final placeholder jumps to next outer placeholder, #27898', () {
    ctrl.insert(r'for(const ${1:element} of ${2:array}) {$0}');
    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 11, 1, 18),
      const Selection(2, 15, 2, 22),
    ]);

    ctrl.next();
    assertContextKeys(true, true, true);
    assertSelections(editor, [
      const Selection(1, 22, 1, 27),
      const Selection(2, 26, 2, 31),
    ]);

    ctrl.insert('document');
    assertContextKeys(true, true, true);
    assertSelections(editor, [
      const Selection(1, 30, 1, 30),
      const Selection(2, 34, 2, 34),
    ]);

    ctrl.next();
    assertContextKeys(false, false, false);
  });

  test('Inconsistent tab stop behaviour with recursive snippets and tab / shift tab, #27543', () {
    ctrl.insert(r"1_calize(${1:nl}, '${2:value}')$0");

    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 10, 1, 12),
      const Selection(2, 14, 2, 16),
    ]);

    ctrl.insert(r"2_calize(${1:nl}, '${2:value}')$0");

    assertSelections(editor, [
      const Selection(1, 19, 1, 21),
      const Selection(2, 23, 2, 25),
    ]);

    ctrl.next(); // inner 'value'
    assertSelections(editor, [
      const Selection(1, 24, 1, 29),
      const Selection(2, 28, 2, 33),
    ]);

    ctrl.next(); // inner '$0'
    assertSelections(editor, [
      const Selection(1, 31, 1, 31),
      const Selection(2, 35, 2, 35),
    ]);

    ctrl.next(); // outer 'value'
    assertSelections(editor, [
      const Selection(1, 34, 1, 39),
      const Selection(2, 38, 2, 43),
    ]);

    ctrl.previous(); // inner '$0'
    assertSelections(editor, [
      const Selection(1, 31, 1, 31),
      const Selection(2, 35, 2, 35),
    ]);
  });

  test('Snippet tabstop selecting content of previously entered variable only works when separated by space, #23728', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);

    ctrl.insert(r"import ${2:${1:module}} from '${1:module}'$0");

    assertContextKeys(true, false, true);
    assertSelections(editor, [
      const Selection(1, 8, 1, 14),
      const Selection(1, 21, 1, 27),
    ]);

    ctrl.insert('foo');
    assertSelections(editor, [
      const Selection(1, 11, 1, 11),
      const Selection(1, 21, 1, 21),
    ]);

    ctrl.next(); // ${2:...}
    assertSelections(editor, [const Selection(1, 8, 1, 11)]);
  });

  test('HTML Snippets Combine, #32211', () {
    model.setValue('');
    model.updateOptions(
      insertSpaces: false,
      tabSize: 4,
      trimAutoWhitespace: false,
    );
    editor.selection = const Selection(1, 1, 1, 1);

    ctrl.insert(
      '\n\t\t\t<!DOCTYPE html>\n\t\t\t<html lang="en">\n\t\t\t<head>\n\t\t\t\t<meta charset="UTF-8">\n\t\t\t\t<meta name="viewport" content="width=\${2:device-width}, initial-scale=\${3:1.0}">\n\t\t\t\t<meta http-equiv="X-UA-Compatible" content="\${5:ie=edge}">\n\t\t\t\t<title>\${7:Document}</title>\n\t\t\t</head>\n\t\t\t<body>\n\t\t\t\t\${8}\n\t\t\t</body>\n\t\t\t</html>\n\t\t',
    );
    ctrl.next();
    ctrl.next();
    ctrl.next();
    ctrl.next();
    assertSelections(editor, [const Selection(11, 5, 11, 5)]);

    ctrl.insert(r'<input type="${2:text}">');
    assertSelections(editor, [const Selection(11, 18, 11, 22)]);
  });

  test('Problems with nested snippet insertion #39594', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);

    ctrl.insert(r'$1 = ConvertTo-Json $1');
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(1, 19, 1, 19),
    ]);

    editor.selection = const Selection(1, 19, 1, 19);

    // snippet mode should stop because $1 has two occurrences
    // and we only have one selection left
    assertContextKeys(false, false, false);
  });

  test('Problems with nested snippet insertion #39594 (part2)', () {
    // ensure selection-change-to-cancel logic isn't too aggressive

    model.setValue('a-\naaa-');
    editor.selections = [
      const Selection(2, 5, 2, 5),
      const Selection(1, 3, 1, 3),
    ];

    ctrl.insert(r'log($1);$0');
    assertSelections(editor, [
      const Selection(2, 9, 2, 9),
      const Selection(1, 7, 1, 7),
    ]);
    assertContextKeys(true, false, true);
  });

  test('“Nested” snippets terminating abruptly in VSCode 1.19.2. #42012', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    ctrl.insert(r'var ${2:${1:name}} = ${1:name} + 1;${0}');

    assertSelections(editor, [
      const Selection(1, 5, 1, 9),
      const Selection(1, 12, 1, 16),
    ]);
    assertContextKeys(true, false, true);

    ctrl.next();
    assertContextKeys(true, true, true);
  });

  test('Placeholders order #58267', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    ctrl.insert(r'\pth{$1}$0');

    assertSelections(editor, [const Selection(1, 6, 1, 6)]);
    assertContextKeys(true, false, true);

    ctrl.insert(
      r'\itv{${1:left}}{${2:right}}{${3:left_value}}{${4:right_value}}$0',
    );
    assertSelections(editor, [const Selection(1, 11, 1, 15)]);

    ctrl.next();
    assertSelections(editor, [const Selection(1, 17, 1, 22)]);

    ctrl.next();
    assertSelections(editor, [const Selection(1, 24, 1, 34)]);

    ctrl.next();
    assertSelections(editor, [const Selection(1, 36, 1, 47)]);

    ctrl.next();
    assertSelections(editor, [const Selection(1, 48, 1, 48)]);

    ctrl.next();
    assertSelections(editor, [const Selection(1, 49, 1, 49)]);
    assertContextKeys(false, false, false);
  });

  test('Must tab through deleted tab stops in snippets #31619', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    ctrl.insert(r'foo${1:a${2:bar}baz}end$0');
    assertSelections(editor, [const Selection(1, 4, 1, 11)]);

    editor.cut();
    assertSelections(editor, [const Selection(1, 4, 1, 4)]);

    ctrl.next();
    assertSelections(editor, [const Selection(1, 7, 1, 7)]);
    assertContextKeys(false, false, false);
  });

  test(
    'Cancelling snippet mode should discard added cursors #68512 (soft cancel)',
    () {
      model.setValue('');
      editor.selection = const Selection(1, 1, 1, 1);

      ctrl.insert(
        '.REGION \${2:FUNCTION_NAME}\nCREATE.FUNCTION \${1:VOID} \${2:FUNCTION_NAME}(\${3:})\n\t\${4:}\nEND\n.ENDREGION\$0',
      );
      assertSelections(editor, [const Selection(2, 17, 2, 21)]);

      ctrl.next();
      assertSelections(editor, [
        const Selection(1, 9, 1, 22),
        const Selection(2, 22, 2, 35),
      ]);
      assertContextKeys(true, true, true);

      editor.selections = [
        const Selection(1, 22, 1, 22),
        const Selection(2, 35, 2, 35),
      ];
      assertContextKeys(true, true, true);

      editor.selections = [
        const Selection(2, 1, 2, 1),
        const Selection(2, 36, 2, 36),
      ];
      assertContextKeys(false, false, false);
      assertSelections(editor, [
        const Selection(2, 1, 2, 1),
        const Selection(2, 36, 2, 36),
      ]);
    },
  );

  test(
    'Cancelling snippet mode should discard added cursors #68512 (hard cancel)',
    () {
      model.setValue('');
      editor.selection = const Selection(1, 1, 1, 1);

      ctrl.insert(
        '.REGION \${2:FUNCTION_NAME}\nCREATE.FUNCTION \${1:VOID} \${2:FUNCTION_NAME}(\${3:})\n\t\${4:}\nEND\n.ENDREGION\$0',
      );
      assertSelections(editor, [const Selection(2, 17, 2, 21)]);

      ctrl.next();
      assertSelections(editor, [
        const Selection(1, 9, 1, 22),
        const Selection(2, 22, 2, 35),
      ]);
      assertContextKeys(true, true, true);

      editor.selections = [
        const Selection(1, 22, 1, 22),
        const Selection(2, 35, 2, 35),
      ];
      assertContextKeys(true, true, true);

      ctrl.cancel(resetSelection: true);
      assertContextKeys(false, false, false);
      assertSelections(editor, [const Selection(1, 22, 1, 22)]);
    },
  );

  test('User defined snippet tab stops ignored #72862', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);

    ctrl.insert(r'export default $1');
    assertContextKeys(true, false, true);
  });

  test('Optional tabstop in snippets #72358', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);

    ctrl.insert('\${1:prop: {\$2\\},}\nmore\$0');
    assertContextKeys(true, false, true);

    assertSelections(editor, [const Selection(1, 1, 1, 10)]);
    editor.cut();

    assertSelections(editor, [const Selection(1, 1, 1, 1)]);

    ctrl.next();
    assertSelections(editor, [const Selection(2, 5, 2, 5)]);
    assertContextKeys(false, false, false);
  });

  test('issue #90135: confusing trim whitespace edits', () {
    model.setValue('');
    editor.runCommand('tab');

    ctrl.insert('\nfoo');
    assertSelections(editor, [const Selection(2, 8, 2, 8)]);
  });

  test('issue #145727: insertSnippet can put snippet selections in wrong positions (1 of 2)', () {
    model.setValue('');
    editor.runCommand('tab');

    ctrl.insert(
      '\naProperty: aClass<\${2:boolean}> = new aClass<\${2:boolean}>();\n',
      options: const SnippetInsertOptions(adjustWhitespace: false),
    );
    assertSelections(editor, [
      const Selection(2, 19, 2, 26),
      const Selection(2, 41, 2, 48),
    ]);
  });

  test('issue #145727: insertSnippet can put snippet selections in wrong positions (2 of 2)', () {
    model.setValue('');
    editor.runCommand('tab');

    ctrl.insert(
      '\naProperty: aClass<\${2:boolean}> = new aClass<\${2:boolean}>();\n',
    );
    // This will insert \n    aProperty....
    assertSelections(editor, [
      const Selection(2, 23, 2, 30),
      const Selection(2, 45, 2, 52),
    ]);
  });

  test("leading TAB by snippets won't replace by spaces #101870", () {
    model.setValue('');
    model.updateOptions(insertSpaces: true, tabSize: 4);
    ctrl.insert('\tHello World\n\tNew Line');
    expect(model.getValue(), '    Hello World\n    New Line');
  });

  test("leading TAB by snippets won't replace by spaces #101870 (part 2)", () {
    model.setValue('');
    model.updateOptions(insertSpaces: true, tabSize: 4);
    ctrl.insert('\tHello World\n\tNew Line\n\${1:\tmore}');
    expect(model.getValue(), '    Hello World\n    New Line\n    more');
  });

  test('Snippet transformation does not work after inserting variable using intellisense, #112362', () {
    {
      // HAPPY - no nested snippet
      model.setValue('');
      model.updateOptions(insertSpaces: true, tabSize: 4);
      ctrl.insert("\$1\n\n\${1/([A-Za-z0-9]+): ([A-Za-z]+).*/\$1: '\$2',/gm}");

      assertSelections(editor, [
        const Selection(1, 1, 1, 1),
        const Selection(3, 1, 3, 1),
      ]);
      editor.type('foo: number;');
      ctrl.next();
      expect(model.getValue(), "foo: number;\n\nfoo: 'number',");
    }

    model.setValue('');
    model.updateOptions(insertSpaces: true, tabSize: 4);
    ctrl.insert("\$1\n\n\${1/([A-Za-z0-9]+): ([A-Za-z]+).*/\$1: '\$2',/gm}");

    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(3, 1, 3, 1),
    ]);
    editor.type('foo: ');
    ctrl.insert('number;');
    ctrl.next();
    expect(model.getValue(), "foo: number;\n\nfoo: 'number',");
    // editor.type(';');
  });

  group('createEditsAndSnippetsFromEdits', () {
    test('apply, tab, done', () {
      model.setValue('foo("bar")');

      ctrl.apply([
        const SnippetEdit(Range(1, 5, 1, 10), r'$1'),
        const SnippetEdit(
          Range(1, 1, 1, 1),
          'const \${1:new_const} = "bar";\n',
        ),
      ]);

      expect(model.getValue(), 'const new_const = "bar";\nfoo(new_const)');
      assertContextKeys(true, false, true);
      expect(editor.selections, [
        const Selection(1, 7, 1, 16),
        const Selection(2, 5, 2, 14),
      ]);

      ctrl.next();
      assertContextKeys(false, false, false);
      expect(editor.selections, [const Selection(2, 14, 2, 14)]);
    });

    test('apply, tab, done with special final tabstop', () {
      model.setValue('foo("bar")');

      ctrl.apply([
        const SnippetEdit(Range(1, 5, 1, 10), r'$1'),
        const SnippetEdit(
          Range(1, 1, 1, 1),
          'const \${1:new_const}\$0 = "bar";\n',
        ),
      ]);

      expect(model.getValue(), 'const new_const = "bar";\nfoo(new_const)');
      assertContextKeys(true, false, true);
      expect(editor.selections, [
        const Selection(1, 7, 1, 16),
        const Selection(2, 5, 2, 14),
      ]);

      ctrl.next();
      assertContextKeys(false, false, false);
      expect(editor.selections, [const Selection(1, 16, 1, 16)]);
    });

    test('apply, tab, tab, done', () {
      model.setValue('foo\nbar');

      ctrl.apply([
        const SnippetEdit(Range(1, 4, 1, 4), r'${3}'),
        const SnippetEdit(Range(2, 4, 2, 4), r'$3'),
        const SnippetEdit(Range(1, 1, 1, 1), '### \${2:Header}\n'),
      ]);

      expect(model.getValue(), '### Header\nfoo\nbar');
      expect(getContextState(), (
        inSnippet: true,
        hasPrev: false,
        hasNext: true,
      ));
      expect(editor.selections, [const Selection(1, 5, 1, 11)]);

      ctrl.next();
      expect(getContextState(), (
        inSnippet: true,
        hasPrev: true,
        hasNext: true,
      ));
      expect(editor.selections, [
        const Selection(2, 4, 2, 4),
        const Selection(3, 4, 3, 4),
      ]);

      ctrl.next();
      expect(getContextState(), (
        inSnippet: false,
        hasPrev: false,
        hasNext: false,
      ));
      expect(editor.selections, [const Selection(3, 4, 3, 4)]);
    });

    test('nested into apply works', () {
      model.setValue('onetwo');

      editor.selections = [
        const Selection(1, 1, 1, 1),
        const Selection(2, 1, 2, 1),
      ];

      ctrl.apply([const SnippetEdit(Range(1, 7, 1, 7), r'$0${1:three}')]);

      expect(model.getValue(), 'onetwothree');
      expect(getContextState(), (
        inSnippet: true,
        hasPrev: false,
        hasNext: true,
      ));
      expect(editor.selections, [const Selection(1, 7, 1, 12)]);

      ctrl.insert(r'foo$1bar$1');
      expect(model.getValue(), 'onetwofoobar');
      expect(editor.selections, [
        const Selection(1, 10, 1, 10),
        const Selection(1, 13, 1, 13),
      ]);
      expect(getContextState(), (
        inSnippet: true,
        hasPrev: false,
        hasNext: true,
      ));

      ctrl.next();
      expect(getContextState(), (
        inSnippet: true,
        hasPrev: true,
        hasNext: true,
      ));
      expect(editor.selections, [const Selection(1, 13, 1, 13)]);

      ctrl.next();
      expect(getContextState(), (
        inSnippet: false,
        hasPrev: false,
        hasNext: false,
      ));
      expect(editor.selections, [const Selection(1, 7, 1, 7)]);
    });

    test('nested into insert abort "outer" snippet', () {
      model.setValue('one\ntwo');

      editor.selections = [
        const Selection(1, 1, 1, 1),
        const Selection(2, 1, 2, 1),
      ];

      ctrl.insert(r'foo${1:bar}bazz${1:bang}');
      expect(editor.selections, [
        const Selection(1, 4, 1, 7),
        const Selection(1, 11, 1, 14),
        const Selection(2, 4, 2, 7),
        const Selection(2, 11, 2, 14),
      ]);
      expect(getContextState(), (
        inSnippet: true,
        hasPrev: false,
        hasNext: true,
      ));

      ctrl.apply([const SnippetEdit(Range(1, 4, 1, 7), r'$0A')]);

      expect(model.getValue(), 'fooAbazzbarone\nfoobarbazzbartwo');
      expect(getContextState(), (
        inSnippet: false,
        hasPrev: false,
        hasNext: false,
      ));
      expect(editor.selections, [const Selection(1, 4, 1, 4)]);
    });

    test('nested into "insert" abort "outer" snippet (2)', () {
      model.setValue('one\ntwo');

      editor.selections = [
        const Selection(1, 1, 1, 1),
        const Selection(2, 1, 2, 1),
      ];

      ctrl.insert(r'foo${1:bar}bazz${1:bang}');
      expect(editor.selections, [
        const Selection(1, 4, 1, 7),
        const Selection(1, 11, 1, 14),
        const Selection(2, 4, 2, 7),
        const Selection(2, 11, 2, 14),
      ]);
      expect(getContextState(), (
        inSnippet: true,
        hasPrev: false,
        hasNext: true,
      ));

      final edits = [
        const SnippetEdit(Range(1, 4, 1, 7), 'A'),
        const SnippetEdit(Range(1, 11, 1, 14), 'B'),
        const SnippetEdit(Range(2, 4, 2, 7), 'C'),
        const SnippetEdit(Range(2, 11, 2, 14), 'D'),
      ];
      ctrl.apply(edits);

      expect(model.getValue(), 'fooAbazzBone\nfooCbazzDtwo');
      expect(getContextState(), (
        inSnippet: false,
        hasPrev: false,
        hasNext: false,
      ));
      expect(editor.selections, [
        const Selection(1, 5, 1, 5),
        const Selection(1, 10, 1, 10),
        const Selection(2, 5, 2, 5),
        const Selection(2, 10, 2, 10),
      ]);
    });
  });

  test(r'Bug: cursor position $0 with user snippets #163808', () {
    model.setValue('');

    ctrl.insert(
      '<Element1 Attr1="foo" \$1>\n  <Element2 Attr1="\$2"/>\n\$0"\n</Element1>',
    );
    expect(editor.selections, [const Selection(1, 23, 1, 23)]);

    ctrl.insert(r'Qualifier="$0"');
    expect(
      model.getValue(),
      '<Element1 Attr1="foo" Qualifier="">\n  <Element2 Attr1=""/>\n"\n</Element1>',
    );
    expect(editor.selections, [const Selection(1, 34, 1, 34)]);
  });

  test(
    'EOL-Sequence (CRLF) shifts tab stop in isFileTemplate snippets #167386',
    () {
      model.setValue('');
      model.setEol(.crlf);

      ctrl.apply([
        SnippetEdit(
          model.fullModelRange,
          'line 54321\${1:FOO}\nline 54321\${1:FOO}\n(no tab stop)\nline 54321\${1:FOO}\nline 54321',
        ),
      ]);

      expect(editor.selections, [
        const Selection(1, 11, 1, 14),
        const Selection(2, 11, 2, 14),
        const Selection(4, 11, 4, 14),
      ]);
    },
  );

  test('"Surround With" code action snippets use incorrect indentation levels and styles #169319', () {
    model.setValue(
      'function foo(f, x, condition) {\n    f();\n    return x;\n}',
    );
    final sel = const Range(2, 5, 3, 14);
    editor.selection = .fromRange(sel, .ltr);
    ctrl.apply([
      SnippetEdit(sel, 'if (\${1:condition}) {\n\t\$TM_SELECTED_TEXT\$0\n}'),
    ]);

    expect(
      model.getValue(),
      'function foo(f, x, condition) {\n    if (condition) {\n        f();\n        return x;\n    }\n}',
    );
  });

  test(r'$TM_SELECTED_TEXT resolves per edit, not the last selection (multi-cursor wrap snippet) #206121', () {
    model.setValue('aaa\nbbb\nccc');
    final ranges = [
      const Range(1, 1, 1, 4),
      const Range(2, 1, 2, 4),
      const Range(3, 1, 3, 4),
    ];
    editor.selections = [
      for (final range in ranges) Selection.fromRange(range, .ltr),
    ];

    ctrl.apply([
      for (final range in ranges)
        SnippetEdit(range, r'if(${1:cond}) {$TM_SELECTED_TEXT}$0'),
    ]);

    expect(model.getValue(), 'if(cond) {aaa}\nif(cond) {bbb}\nif(cond) {ccc}');
  });

  test(r'apply with multiple cursors threads $CURSOR_NUMBER per edit', () {
    model.setValue('aa\nbb\ncc');

    ctrl.apply([
      const SnippetEdit(Range(1, 3, 1, 3), r':$CURSOR_NUMBER'),
      const SnippetEdit(Range(2, 3, 2, 3), r':$CURSOR_NUMBER'),
      const SnippetEdit(Range(3, 3, 3, 3), r':$CURSOR_NUMBER'),
    ]);

    expect(model.getValue(), 'aa:1\nbb:2\ncc:3');
  });

  test(
    'undo restores original selection after apply (regression for #170041)',
    () {
      model.setValue('Some text and more text');
      editor.selection = const Selection(1, 1, 1, 1);

      ctrl.apply([const SnippetEdit(Range(1, 6, 1, 10), r'${0:hi}')]);

      expect(model.getValue(), 'Some hi and more text');

      editor.runCommand('undo');

      expect(model.getValue(), 'Some text and more text');
      expect(editor.selections, [const Selection(1, 1, 1, 1)]);
    },
  );
}
