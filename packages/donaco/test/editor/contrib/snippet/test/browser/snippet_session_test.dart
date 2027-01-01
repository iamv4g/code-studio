/*---------------------------------------------------------------------------------------------
 *  Copyright (c) Microsoft Corporation. All rights reserved.
 *  Licensed under the MIT License. See License.txt in the project root for license information.
 *--------------------------------------------------------------------------------------------*/
// Upstream: src/vs/editor/contrib/snippet/test/browser/snippetSession.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_parser.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_session.dart';
import 'package:test/test.dart';

import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';

void main() {
  late CodeEditor editor;
  late TextModel model;

  void assertSelections(CodeEditor editor, List<Selection> expected) =>
      expect(editor.selections, expected);

  setUp(() {
    model = createTextModel('function foo() {\n    console.log(a);\n}');
    editor = createWholeEditor('', model: model);
    editor.selections = [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ];
    expect(model.eol, '\n');
  });

  test('normalize whitespace', () {
    void assertNormalized(Position position, String input, String expected) {
      final snippet = SnippetParser().parse(input);
      SnippetSession.adjustWhitespace(
        model,
        getLeadingWhitespace(
          model.getLineContent(position.lineNumber),
          0,
          position.column - 1,
        ),
        snippet,
        adjustIndentation: true,
      );
      expect(snippet.toTextmateString(), expected);
    }

    assertNormalized(const Position(1, 1), 'foo', 'foo');
    assertNormalized(const Position(1, 1), 'foo\rbar', 'foo\nbar');
    assertNormalized(const Position(1, 1), 'foo\rbar', 'foo\nbar');
    assertNormalized(const Position(2, 5), 'foo\r\tbar', 'foo\n        bar');
    assertNormalized(const Position(2, 3), 'foo\r\tbar', 'foo\n    bar');
    assertNormalized(
      const Position(2, 5),
      'foo\r\tbar\nfoo',
      'foo\n        bar\n    foo',
    );

    //Indentation issue with choice elements that span multiple lines #46266
    assertNormalized(
      const Position(2, 5),
      'a\nb\${1|foo,\nbar|}',
      'a\n    b\${1|foo,\nbar|}',
    );
  });

  test('adjust selection (overwrite[Before|After])', () {
    var range = SnippetSession.adjustSelection(
      model,
      const Selection(1, 2, 1, 2),
      1,
      0,
    );
    expect(range, Selection.fromRange(const Range(1, 1, 1, 2), .ltr));
    range = SnippetSession.adjustSelection(
      model,
      const Selection(1, 2, 1, 2),
      1111,
      0,
    );
    expect(range, Selection.fromRange(const Range(1, 1, 1, 2), .ltr));
    range = SnippetSession.adjustSelection(
      model,
      const Selection(1, 2, 1, 2),
      0,
      10,
    );
    expect(range, Selection.fromRange(const Range(1, 2, 1, 12), .ltr));
    range = SnippetSession.adjustSelection(
      model,
      const Selection(1, 2, 1, 2),
      0,
      10111,
    );
    expect(range, Selection.fromRange(const Range(1, 2, 1, 17), .ltr));
  });

  test('text edits & selection', () {
    final session = SnippetSession(editor, r'foo${1:bar}foo$0');
    session.insert();
    expect(
      model.getValue(),
      'foobarfoofunction foo() {\n    foobarfooconsole.log(a);\n}',
    );

    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);
    session.next();
    assertSelections(editor, [
      const Selection(1, 10, 1, 10),
      const Selection(2, 14, 2, 14),
    ]);
  });

  test('text edit with reversed selection', () {
    final session = SnippetSession(editor, r'${1:bar}$0');
    editor.selections = [
      const Selection(2, 5, 2, 5),
      const Selection(1, 1, 1, 1),
    ];

    session.insert();
    expect(model.getValue(), 'barfunction foo() {\n    barconsole.log(a);\n}');
    assertSelections(editor, [
      const Selection(2, 5, 2, 8),
      const Selection(1, 1, 1, 4),
    ]);
  });

  test('snippets, repeated tabstops', () {
    final session = SnippetSession(editor, r'${1:abc}foo${1:abc}$0');
    session.insert();
    assertSelections(editor, [
      const Selection(1, 1, 1, 4),
      const Selection(1, 7, 1, 10),
      const Selection(2, 5, 2, 8),
      const Selection(2, 11, 2, 14),
    ]);
    session.next();
    assertSelections(editor, [
      const Selection(1, 10, 1, 10),
      const Selection(2, 14, 2, 14),
    ]);
  });

  test('snippets, just text', () {
    final session = SnippetSession(editor, 'foobar');
    session.insert();
    expect(
      model.getValue(),
      'foobarfunction foo() {\n    foobarconsole.log(a);\n}',
    );
    assertSelections(editor, [
      const Selection(1, 7, 1, 7),
      const Selection(2, 11, 2, 11),
    ]);
  });

  test('snippets, selections and new text with newlines', () {
    final session = SnippetSession(editor, 'foo\n\t\${1:bar}\n\$0');
    session.insert();

    expect(
      model.getValue(),
      'foo\n    bar\nfunction foo() {\n    foo\n        bar\n    console.log(a);\n}',
    );

    assertSelections(editor, [
      const Selection(2, 5, 2, 8),
      const Selection(5, 9, 5, 12),
    ]);

    session.next();
    assertSelections(editor, [
      const Selection(3, 1, 3, 1),
      const Selection(6, 5, 6, 5),
    ]);
  });

  test('snippets, newline NO whitespace adjust', () {
    editor.selection = const Selection(2, 5, 2, 5);
    final session = SnippetSession(
      editor,
      'abc\n    foo\n        bar\n\$0',
      const SnippetInsertOptions(
        overwriteBefore: 0,
        overwriteAfter: 0,
        adjustWhitespace: false,
      ),
    );
    session.insert();
    expect(
      model.getValue(),
      'function foo() {\n    abc\n    foo\n        bar\nconsole.log(a);\n}',
    );
  });

  test('snippets, selections -> next/prev', () {
    final session = SnippetSession(editor, r'f$1oo${2:bar}foo$0');
    session.insert();

    // @ $2
    assertSelections(editor, [
      const Selection(1, 2, 1, 2),
      const Selection(2, 6, 2, 6),
    ]);
    // @ $1
    session.next();
    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);
    // @ $2
    session.previous();
    assertSelections(editor, [
      const Selection(1, 2, 1, 2),
      const Selection(2, 6, 2, 6),
    ]);
    // @ $1
    session.next();
    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);
    // @ $0
    session.next();
    assertSelections(editor, [
      const Selection(1, 10, 1, 10),
      const Selection(2, 14, 2, 14),
    ]);
  });

  test('snippets, selections & typing', () {
    final session = SnippetSession(editor, r'f${1:oo}_$2_$0');
    session.insert();

    editor.type('X');
    session.next();
    editor.type('bar');

    // go back to ${2:oo} which is now just 'X'
    session.previous();
    assertSelections(editor, [
      const Selection(1, 2, 1, 3),
      const Selection(2, 6, 2, 7),
    ]);

    // go forward to $1 which is now 'bar'
    session.next();
    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);

    // go to final tabstop
    session.next();
    expect(
      model.getValue(),
      'fX_bar_function foo() {\n    fX_bar_console.log(a);\n}',
    );
    assertSelections(editor, [
      const Selection(1, 8, 1, 8),
      const Selection(2, 12, 2, 12),
    ]);
  });

  test('snippets, insert shorter snippet into non-empty selection', () {
    model.setValue('foo_bar_foo');
    editor.selections = [
      const Selection(1, 1, 1, 4),
      const Selection(1, 9, 1, 12),
    ];

    SnippetSession(editor, r'x$0').insert();
    expect(model.getValue(), 'x_bar_x');
    assertSelections(editor, [
      const Selection(1, 2, 1, 2),
      const Selection(1, 8, 1, 8),
    ]);
  });

  test('snippets, insert longer snippet into non-empty selection', () {
    model.setValue('foo_bar_foo');
    editor.selections = [
      const Selection(1, 1, 1, 4),
      const Selection(1, 9, 1, 12),
    ];

    SnippetSession(editor, r'LONGER$0').insert();
    expect(model.getValue(), 'LONGER_bar_LONGER');
    assertSelections(editor, [
      const Selection(1, 7, 1, 7),
      const Selection(1, 18, 1, 18),
    ]);
  });

  test("snippets, don't grow final tabstop", () {
    model.setValue('foo_zzz_foo');
    editor.selection = const Selection(1, 5, 1, 8);
    final session = SnippetSession(editor, r'$1bar$0');
    session.insert();

    assertSelections(editor, [const Selection(1, 5, 1, 5)]);
    editor.type('foo-');

    session.next();
    expect(model.getValue(), 'foo_foo-bar_foo');
    assertSelections(editor, [const Selection(1, 12, 1, 12)]);

    editor.type('XXX');
    expect(model.getValue(), 'foo_foo-barXXX_foo');
    session.previous();
    assertSelections(editor, [const Selection(1, 5, 1, 9)]);
    session.next();
    assertSelections(editor, [const Selection(1, 15, 1, 15)]);
  });

  test("snippets, don't merge touching tabstops 1/2", () {
    final session = SnippetSession(editor, r'$1$2$3$0');
    session.insert();
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ]);

    session.next();
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ]);

    session.next();
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ]);

    session.next();
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ]);

    session.previous();
    session.previous();
    session.previous();
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ]);
    editor.type('111');

    session.next();
    editor.type('222');

    session.next();
    editor.type('333');

    session.next();
    expect(
      model.getValue(),
      '111222333function foo() {\n    111222333console.log(a);\n}',
    );
    assertSelections(editor, [
      const Selection(1, 10, 1, 10),
      const Selection(2, 14, 2, 14),
    ]);

    session.previous();
    assertSelections(editor, [
      const Selection(1, 7, 1, 10),
      const Selection(2, 11, 2, 14),
    ]);
    session.previous();
    assertSelections(editor, [
      const Selection(1, 4, 1, 7),
      const Selection(2, 8, 2, 11),
    ]);
    session.previous();
    assertSelections(editor, [
      const Selection(1, 1, 1, 4),
      const Selection(2, 5, 2, 8),
    ]);
  });
  test("snippets, don't merge touching tabstops 2/2", () {
    final session = SnippetSession(editor, r'$1$2$3$0');
    session.insert();
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ]);

    editor.type('111');

    session.next();
    assertSelections(editor, [
      const Selection(1, 4, 1, 4),
      const Selection(2, 8, 2, 8),
    ]);
    editor.type('222');

    session.next();
    assertSelections(editor, [
      const Selection(1, 7, 1, 7),
      const Selection(2, 11, 2, 11),
    ]);
    editor.type('333');

    session.next();
    expect(session.isAtLastPlaceholder, isTrue);
  });

  test('snippets, gracefully move over final tabstop', () {
    final session = SnippetSession(editor, r'${1}bar$0');
    session.insert();

    expect(session.isAtLastPlaceholder, isFalse);
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(2, 5, 2, 5),
    ]);

    session.next();
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [
      const Selection(1, 4, 1, 4),
      const Selection(2, 8, 2, 8),
    ]);

    session.next();
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [
      const Selection(1, 4, 1, 4),
      const Selection(2, 8, 2, 8),
    ]);
  });

  test('snippets, overwriting nested placeholder', () {
    final session = SnippetSession(editor, r'log(${1:"$2"});$0');
    session.insert();
    assertSelections(editor, [
      const Selection(1, 5, 1, 7),
      const Selection(2, 9, 2, 11),
    ]);

    editor.type('XXX');
    expect(
      model.getValue(),
      'log(XXX);function foo() {\n    log(XXX);console.log(a);\n}',
    );

    session.next();
    expect(session.isAtLastPlaceholder, isFalse);
    // assertSelections(editor, [Selection(1, 7, 1, 7), Selection(2, 11, 2, 11)]);

    session.next();
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [
      const Selection(1, 10, 1, 10),
      const Selection(2, 14, 2, 14),
    ]);
  });

  test('snippets, selections and snippet ranges', () {
    final session = SnippetSession(editor, r'${1:foo}farboo${2:bar}$0');
    session.insert();
    expect(
      model.getValue(),
      'foofarboobarfunction foo() {\n    foofarboobarconsole.log(a);\n}',
    );
    assertSelections(editor, [
      const Selection(1, 1, 1, 4),
      const Selection(2, 5, 2, 8),
    ]);

    expect(session.isSelectionWithinPlaceholders, isTrue);

    editor.selections = [const Selection(1, 1, 1, 1)];
    expect(session.isSelectionWithinPlaceholders, isFalse);

    editor.selections = [
      const Selection(1, 6, 1, 6),
      const Selection(2, 10, 2, 10),
    ];
    expect(
      session.isSelectionWithinPlaceholders,
      isFalse,
    ); // in snippet, outside placeholder

    editor.selections = [
      const Selection(1, 6, 1, 6),
      const Selection(2, 10, 2, 10),
      const Selection(1, 1, 1, 1),
    ];
    expect(
      session.isSelectionWithinPlaceholders,
      isFalse,
    ); // in snippet, outside placeholder

    editor.selections = [
      const Selection(1, 6, 1, 6),
      const Selection(2, 10, 2, 10),
      const Selection(2, 20, 2, 21),
    ];
    expect(session.isSelectionWithinPlaceholders, isFalse);

    // reset selection to placeholder
    session.next();
    expect(session.isSelectionWithinPlaceholders, isTrue);
    assertSelections(editor, [
      const Selection(1, 10, 1, 13),
      const Selection(2, 14, 2, 17),
    ]);

    // reset selection to placeholder
    session.next();
    expect(session.isSelectionWithinPlaceholders, isTrue);
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [
      const Selection(1, 13, 1, 13),
      const Selection(2, 17, 2, 17),
    ]);
  });

  test('snippets, nested sessions', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);

    final first = SnippetSession(editor, r'foo${2:bar}foo$0');
    first.insert();
    expect(model.getValue(), 'foobarfoo');
    assertSelections(editor, [const Selection(1, 4, 1, 7)]);

    final second = SnippetSession(editor, r'ba${1:zzzz}$0');
    second.insert();
    expect(model.getValue(), 'foobazzzzfoo');
    assertSelections(editor, [const Selection(1, 6, 1, 10)]);

    second.next();
    expect(second.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [const Selection(1, 10, 1, 10)]);

    first.next();
    expect(first.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [const Selection(1, 13, 1, 13)]);
  });

  test('snippets, typing at final tabstop', () {
    final session = SnippetSession(editor, r'farboo$0');
    session.insert();
    expect(session.isAtLastPlaceholder, isTrue);
    expect(session.isSelectionWithinPlaceholders, isFalse);

    editor.type('XXX');
    expect(session.isSelectionWithinPlaceholders, isFalse);
  });

  test('snippets, typing at beginning', () {
    editor.selection = const Selection(1, 2, 1, 2);
    final session = SnippetSession(editor, r'farboo$0');
    session.insert();

    editor.selection = const Selection(1, 2, 1, 2);
    expect(session.isSelectionWithinPlaceholders, isFalse);
    expect(session.isAtLastPlaceholder, isTrue);

    editor.type('XXX');
    expect(model.getLineContent(1), 'fXXXfarboounction foo() {');
    expect(session.isSelectionWithinPlaceholders, isFalse);

    session.next();
    assertSelections(editor, [const Selection(1, 11, 1, 11)]);
  });

  test('snippets, typing with nested placeholder', () {
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(editor, r'This ${1:is ${2:nested}}.$0');
    session.insert();
    assertSelections(editor, [const Selection(1, 6, 1, 15)]);

    session.next();
    assertSelections(editor, [const Selection(1, 9, 1, 15)]);

    editor.cut();
    assertSelections(editor, [const Selection(1, 9, 1, 9)]);

    editor.type('XXX');
    session.previous();
    assertSelections(editor, [const Selection(1, 6, 1, 12)]);
  });

  test('snippets, snippet with variables', () {
    final session = SnippetSession(editor, r'@line=$TM_LINE_NUMBER$0');
    session.insert();

    expect(
      model.getValue(),
      '@line=1function foo() {\n    @line=2console.log(a);\n}',
    );
    assertSelections(editor, [
      const Selection(1, 8, 1, 8),
      const Selection(2, 12, 2, 12),
    ]);
  });

  test('snippets, merge', () {
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(editor, r'This ${1:is ${2:nested}}.$0');
    session.insert();
    session.next();
    assertSelections(editor, [const Selection(1, 9, 1, 15)]);

    session.merge(r'really ${1:nested}$0');
    assertSelections(editor, [const Selection(1, 16, 1, 22)]);

    session.next();
    assertSelections(editor, [const Selection(1, 22, 1, 22)]);
    expect(session.isAtLastPlaceholder, isFalse);

    session.next();
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [const Selection(1, 23, 1, 23)]);

    session.previous();
    editor.type('AAA');

    // back to `really ${1:nested}`
    session.previous();
    assertSelections(editor, [const Selection(1, 16, 1, 22)]);

    // back to `${1:is ...}` which now grew
    session.previous();
    assertSelections(editor, [const Selection(1, 6, 1, 25)]);
  });

  test(
    'snippets, next does not throw when placeholder decorations are missing',
    () {
      model.setValue('');
      editor.selection = const Selection(1, 1, 1, 1);

      final session = SnippetSession(editor, r'${1:foo}$0');
      session.insert();

      final decorationIds = [
        for (final decoration in model.getAllDecorations()) decoration.id,
      ];
      expect(decorationIds.isNotEmpty, isTrue);
      model.changeDecorations(
        (accessor) => decorationIds.forEach(accessor.removeDecoration),
      );

      session.next();
    },
  );

  test('snippets, deep merge does not produce phantom cursors (#279349)', () {
    // Recursively expanding a snippet (e.g. \sin\left(${1:x}\right)) used to assign
    // fractional placeholder indicies. After ~16 nestings, double-precision rounding
    // collapsed distinct placeholders onto the same index, producing a phantom cursor.
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(editor, r'\sin\left(${1:x}\right) ');
    session.insert();
    for (var i = 0; i < 25; i++) {
      session.merge(r'\sin\left(${1:x}\right) ');
      expect(
        editor.selections.length,
        1,
        reason: 'selection count after ${i + 1} merges',
      );
    }
  });

  test('snippets, merge preserves mirrors in nested snippet', () {
    // Nested snippets that themselves contain mirrors ($1...$1) must still
    // produce multi-cursor selections after renormalization of placeholder
    // indicies, since the renormalize step maps each unique old index to a
    // single new index.
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(editor, r'(${1:x})');
    session.insert();
    session.merge(r'${1:y}-${1}');
    expect(model.getValue(), '(y-y)');
    expect(editor.selections.length, 2);
  });

  test('snippets, merge does not throw when placeholder occurrences collapse to same position', () {
    // $1$1 places two zero-width occurrences of the same placeholder at the same position;
    // the editor's cursor normalization collapses these into one selection. Previously this
    // caused merge() to crash because there were more placeholder occurrences than nested snippets.
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(editor, r'$1$1$0');
    session.insert();

    session.merge(r'${1:nested}$0');
    expect(model.getValue(), 'nested');
  });

  test('snippets, transform', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(editor, r'${1/foo/bar/}$0');
    session.insert();
    assertSelections(editor, [const Selection(1, 1, 1, 1)]);

    editor.type('foo');
    session.next();

    expect(model.getValue(), 'bar');
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [const Selection(1, 4, 1, 4)]);
  });

  test('snippets, multi placeholder same index one transform', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(editor, r'$1 baz ${1/foo/bar/}$0');
    session.insert();
    assertSelections(editor, [
      const Selection(1, 1, 1, 1),
      const Selection(1, 6, 1, 6),
    ]);

    editor.type('foo');
    session.next();

    expect(model.getValue(), 'foo baz bar');
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [const Selection(1, 12, 1, 12)]);
  });

  test('snippets, transform example', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(
      editor,
      '\${1:name} : \${2:type}\${3/\\s:=(.*)/\${1:+ :=}\${1}/};\n\$0',
    );
    session.insert();

    assertSelections(editor, [const Selection(1, 1, 1, 5)]);
    editor.type('clk');
    session.next();

    assertSelections(editor, [const Selection(1, 7, 1, 11)]);
    editor.type('std_logic');
    session.next();

    assertSelections(editor, [const Selection(1, 16, 1, 16)]);
    session.next();

    expect(model.getValue(), 'clk : std_logic;\n');
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [const Selection(2, 1, 2, 1)]);
  });

  test('snippets, transform with indent', () {
    final snippet = [
      r'private readonly ${1} = new Emitter<$2>();',
      r'readonly ${1/^_(.*)/$1/}: Event<$2> = this.$1.event;',
      r'$0',
    ].join('\n');
    final expected = [
      '{',
      '\tprivate readonly _prop = new Emitter<string>();',
      '\treadonly prop: Event<string> = this._prop.event;',
      '\t',
      '}',
    ].join('\n');
    final base = ['{', '\t', '}'].join('\n');

    model.setValue(base);
    model.updateOptions(insertSpaces: false);
    editor.selection = const Selection(2, 2, 2, 2);

    final session = SnippetSession(editor, snippet);
    session.insert();

    assertSelections(editor, [
      const Selection(2, 19, 2, 19),
      const Selection(3, 11, 3, 11),
      const Selection(3, 28, 3, 28),
    ]);
    editor.type('_prop');
    session.next();

    assertSelections(editor, [
      const Selection(2, 39, 2, 39),
      const Selection(3, 23, 3, 23),
    ]);
    editor.type('string');
    session.next();

    expect(model.getValue(), expected);
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [const Selection(4, 2, 4, 2)]);
  });

  test('snippets, transform example hit if', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(
      editor,
      '\${1:name} : \${2:type}\${3/\\s:=(.*)/\${1:+ :=}\${1}/};\n\$0',
    );
    session.insert();

    assertSelections(editor, [const Selection(1, 1, 1, 5)]);
    editor.type('clk');
    session.next();

    assertSelections(editor, [const Selection(1, 7, 1, 11)]);
    editor.type('std_logic');
    session.next();

    assertSelections(editor, [const Selection(1, 16, 1, 16)]);
    editor.type(" := '1'");
    session.next();

    expect(model.getValue(), "clk : std_logic := '1';\n");
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [const Selection(2, 1, 2, 1)]);
  });

  test('Snippet tab stop selection issue #96545, snippets, transform adjacent to previous placeholder', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(editor, r'${1:{}${2:fff}${1/{/}/}');
    session.insert();

    assertSelections(editor, [
      const Selection(1, 1, 1, 2),
      const Selection(1, 5, 1, 6),
    ]);
    session.next();

    expect(model.getValue(), '{fff}');
    assertSelections(editor, [const Selection(1, 2, 1, 5)]);
    editor.type('ggg');
    session.next();

    expect(model.getValue(), '{ggg}');
    expect(session.isAtLastPlaceholder, isTrue);
    assertSelections(editor, [const Selection(1, 6, 1, 6)]);
  });

  test('Snippet tab stop selection issue #96545', () {
    model.setValue('');
    final session = SnippetSession(editor, r'${1:{}${2:fff}${1/[\{]/}/}$0');
    session.insert();
    expect(model.getValue(), '{fff{');

    assertSelections(editor, [
      const Selection(1, 1, 1, 2),
      const Selection(1, 5, 1, 6),
    ]);
    session.next();
    assertSelections(editor, [const Selection(1, 2, 1, 5)]);
  });

  test('Snippet placeholder index incorrect after using 2+ snippets in a row that each end with a placeholder, #30769', () {
    model.setValue('');
    editor.selection = const Selection(1, 1, 1, 1);
    final session = SnippetSession(editor, r'test ${1:replaceme}');
    session.insert();

    editor.type('1');
    editor.type('\n');
    expect(model.getValue(), 'test 1\n');

    session.merge(r'test ${1:replaceme}');
    editor.type('2');
    editor.type('\n');

    expect(model.getValue(), 'test 1\ntest 2\n');

    session.merge(r'test ${1:replaceme}');
    editor.type('3');
    editor.type('\n');

    expect(model.getValue(), 'test 1\ntest 2\ntest 3\n');

    session.merge(r'test ${1:replaceme}');
    editor.type('4');
    editor.type('\n');

    expect(model.getValue(), 'test 1\ntest 2\ntest 3\ntest 4\n');
  });

  test("Snippet variable text isn't whitespace normalised, #31124", () {
    model.setValue(['start', '\t\t-one', '\t\t-two', 'end'].join('\n'));

    model.updateOptions(insertSpaces: false);
    editor.selection = const Selection(2, 2, 3, 7);

    SnippetSession(editor, '<div>\n\t\$TM_SELECTED_TEXT\n</div>\$0').insert();

    var expected = [
      'start',
      '\t<div>',
      '\t\t\t-one',
      '\t\t\t-two',
      '\t</div>',
      'end',
    ].join('\n');

    expect(model.getValue(), expected);

    model.setValue(['start', '\t\t-one', '\t-two', 'end'].join('\n'));

    model.updateOptions(insertSpaces: false);
    editor.selection = const Selection(2, 2, 3, 7);

    SnippetSession(editor, '<div>\n\t\$TM_SELECTED_TEXT\n</div>\$0').insert();

    expected = [
      'start',
      '\t<div>',
      '\t\t\t-one',
      '\t\t-two',
      '\t</div>',
      'end',
    ].join('\n');

    expect(model.getValue(), expected);
  });

  test('Selecting text from left to right, and choosing item messes up code, #31199', () {
    model.setValue('console.log');

    var actual = SnippetSession.adjustSelection(
      model,
      const Selection(1, 12, 1, 9),
      3,
      0,
    );
    expect(actual, const Selection(1, 9, 1, 6));

    actual = SnippetSession.adjustSelection(
      model,
      const Selection(1, 9, 1, 12),
      3,
      0,
    );
    expect(actual, const Selection(1, 9, 1, 12));

    editor.selections = [const Selection(1, 9, 1, 12)];
    SnippetSession(
      editor,
      'far',
      const SnippetInsertOptions(
        overwriteBefore: 3,
        overwriteAfter: 0,
        adjustWhitespace: true,
      ),
    ).insert();
    expect(model.getValue(), 'console.far');
  });

  test(
    "Tabs don't get replaced with spaces in snippet transformations #103818",
    () {
      model.setValue('\n{\n  \n}');
      model.updateOptions(insertSpaces: true, indentSize: const IndentSize(2));
      editor.selections = [
        const Selection(1, 1, 1, 1),
        const Selection(3, 6, 3, 6),
      ];
      final session = SnippetSession(
        editor,
        [
          'function animate () {',
          '\tvar \${1:a} = 12;',
          '\tconsole.log(\${1/(.*)/\n\t\t\$1\n\t/})',
          '}',
        ].join('\n'),
      );

      session.insert();

      expect(
        model.getValue(),
        [
          'function animate () {',
          '  var a = 12;',
          '  console.log(a)',
          '}',
          '{',
          '  function animate () {',
          '    var a = 12;',
          '    console.log(a)',
          '  }',
          '}',
        ].join('\n'),
      );

      editor.type('bbb');
      session.next();

      expect(
        model.getValue(),
        [
          'function animate () {',
          '  var bbb = 12;',
          '  console.log(',
          '    bbb',
          '  )',
          '}',
          '{',
          '  function animate () {',
          '    var bbb = 12;',
          '    console.log(',
          '      bbb',
          '    )',
          '  }',
          '}',
        ].join('\n'),
      );
    },
  );

  group('createEditsAndSnippetsFromEdits', () {
    ({List<SingleEditOperation> edits, List<OneSnippet> snippets}) forEdits(
      List<SnippetEdit> edits,
    ) => SnippetSession.createEditsAndSnippetsFromEdits(
      editor,
      edits,
      const SnippetInsertOptions(),
      enforceFinalTabstop: true,
    );

    test('empty', () {
      final result = forEdits([]);

      expect(result.edits, isEmpty);
      expect(result.snippets, isEmpty);
    });

    test('basic', () {
      model.setValue('foo("bar")');

      final result = forEdits([
        const SnippetEdit(Range(1, 5, 1, 9), r'$1'),
        const SnippetEdit(Range(1, 1, 1, 1), r'const ${1:new_const} = "bar"'),
      ]);

      expect(result.edits.length, 2);
      expect(result.edits[0].range, const Range(1, 1, 1, 1));
      expect(result.edits[0].text, 'const new_const = "bar"');
      expect(result.edits[1].range, const Range(1, 5, 1, 9));
      expect(result.edits[1].text, 'new_const');

      expect(result.snippets.length, 1);
      expect(result.snippets[0].isTrivialSnippet, isFalse);
    });

    test(r'with $SELECTION variable', () {
      model.setValue('Some text and a selection');
      editor.selections = [const Selection(1, 17, 1, 26)];

      final result = forEdits([
        const SnippetEdit(Range(1, 17, 1, 26), r'wrapped <$SELECTION>'),
      ]);

      expect(result.edits.length, 1);
      expect(result.edits[0].range, const Range(1, 17, 1, 26));
      expect(result.edits[0].text, 'wrapped <selection>');

      expect(result.snippets.length, 1);
      expect(result.snippets[0].isTrivialSnippet, isTrue);
    });

    test(
      r'$TM_SELECTED_TEXT resolves per edit, not the primary selection #206121',
      () {
        model.setValue('aaa\nbbb\nccc');
        // primary selection covers "aaa", but the edits target other lines
        editor.selections = [const Selection(1, 1, 1, 4)];

        final result = forEdits([
          const SnippetEdit(Range(2, 1, 2, 4), r'[$TM_SELECTED_TEXT]'),
          const SnippetEdit(Range(3, 1, 3, 4), r'[$TM_SELECTED_TEXT]'),
        ]);

        expect(result.edits.length, 2);
        expect(result.edits[0].range, const Range(2, 1, 2, 4));
        expect(result.edits[0].text, '[bbb]');
        expect(result.edits[1].range, const Range(3, 1, 3, 4));
        expect(result.edits[1].text, '[ccc]');
      },
    );

    test(r'$TM_LINE_NUMBER resolves per edit', () {
      model.setValue('a\nb\nc');
      editor.selections = [const Selection(1, 1, 1, 1)];

      final result = forEdits([
        const SnippetEdit(Range(1, 2, 1, 2), r'$TM_LINE_NUMBER'),
        const SnippetEdit(Range(3, 2, 3, 2), r'$TM_LINE_NUMBER'),
      ]);

      expect(result.edits.length, 2);
      expect(result.edits[0].text, '1');
      expect(result.edits[1].text, '3');
    });

    test('per-edit resolution does not corrupt earlier edits when value lengths differ', () {
      // 100 lines so $TM_LINE_NUMBER produces values of differing widths (1 vs 100)
      model.setValue([for (var i = 1; i <= 100; i++) 'line$i'].join('\n'));
      editor.selections = [const Selection(1, 1, 1, 1)];

      final result = forEdits([
        const SnippetEdit(Range(1, 2, 1, 2), r'$TM_LINE_NUMBER'),
        const SnippetEdit(Range(100, 2, 100, 2), r'$TM_LINE_NUMBER'),
      ]);

      expect(result.edits.length, 2);
      expect(result.edits[0].text, '1');
      expect(result.edits[1].text, '100');
    });

    test(
      r'$CURSOR_NUMBER uses caller-supplied edit order, not range-sorted order',
      () {
        model.setValue('xx\nyy');
        editor.selections = [const Selection(1, 1, 1, 1)];

        final result = forEdits([
          const SnippetEdit(Range(2, 3, 2, 3), r'$CURSOR_NUMBER'),
          const SnippetEdit(Range(1, 3, 1, 3), r'$CURSOR_NUMBER'),
        ]);

        expect(result.edits.length, 2);
        expect(result.edits[0].range, const Range(1, 3, 1, 3));
        expect(result.edits[0].text, '2');
        expect(result.edits[1].range, const Range(2, 3, 2, 3));
        expect(result.edits[1].text, '1');
      },
    );

    test(
      'cross-edit placeholder backfill resolves variables in earlier edit',
      () {
        // parseFragment backfills the earlier $1 with a clone of the later default;
        // the cloned $TM_LINE_NUMBER lives outside the second edit's newNodes
        model.setValue('aaa\nbbb');
        editor.selections = [const Selection(1, 1, 1, 1)];

        final result = forEdits([
          const SnippetEdit(Range(1, 2, 1, 2), r'$1'),
          const SnippetEdit(Range(2, 2, 2, 2), r'${1:$TM_LINE_NUMBER}'),
        ]);

        var hasUnresolvedVariable = false;
        result.snippets[0].snippet.walk((marker) {
          hasUnresolvedVariable |=
              marker is Variable && marker.children.isEmpty;
          return true;
        });
        expect(
          hasUnresolvedVariable,
          isFalse,
          reason:
              r'backfilled $TM_LINE_NUMBER in earlier edit should be resolved',
        );
      },
    );
  });
}
