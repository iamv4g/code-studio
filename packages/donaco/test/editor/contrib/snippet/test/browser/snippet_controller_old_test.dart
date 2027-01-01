/*---------------------------------------------------------------------------------------------
 *  Copyright (c) Microsoft Corporation. All rights reserved.
 *  Licensed under the MIT License. See License.txt in the project root for license information.
 *--------------------------------------------------------------------------------------------*/
// Upstream: src/vs/editor/contrib/snippet/test/browser/snippetController2.old.test.ts
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_text_model.dart';

void main() {
  void snippetTest(
    void Function(
      CodeEditor editor,
      String template,
      SnippetController snippetController,
    )
    callback, [
    List<String> lines = const [
      'function test() {',
      '\tvar x = 3;',
      '\tvar arr = [];',
      '\t',
      '}',
    ],
  ]) {
    final editor = createWholeEditor(
      '',
      model: createTextModel(lines.join('\n')),
    );
    editor.text.updateOptions(insertSpaces: false);
    final snippetController = editor.getContribution(
      SnippetController.contribution,
    )!;
    final template = [
      r'for (var ${1:index}; $1 < ${2:array}.length; $1++) {',
      '\tvar element = \$2[\$1];',
      '\t\$0',
      '}',
    ].join('\n');

    callback(editor, template, snippetController);
    snippetController.dispose();
  }

  test('Simple accepted', () {
    snippetTest((editor, template, snippetController) {
      editor.position = const Position(4, 2);

      snippetController.insert(template);
      expect(
        editor.text.getLineContent(4),
        '\tfor (var index; index < array.length; index++) {',
      );
      expect(editor.text.getLineContent(5), '\t\tvar element = array[index];');
      expect(editor.text.getLineContent(6), '\t\t');
      expect(editor.text.getLineContent(7), '\t}');

      editor.type('i');
      expect(
        editor.text.getLineContent(4),
        '\tfor (var i; i < array.length; i++) {',
      );
      expect(editor.text.getLineContent(5), '\t\tvar element = array[i];');
      expect(editor.text.getLineContent(6), '\t\t');
      expect(editor.text.getLineContent(7), '\t}');

      snippetController.next();
      editor.type('arr');
      expect(
        editor.text.getLineContent(4),
        '\tfor (var i; i < arr.length; i++) {',
      );
      expect(editor.text.getLineContent(5), '\t\tvar element = arr[i];');
      expect(editor.text.getLineContent(6), '\t\t');
      expect(editor.text.getLineContent(7), '\t}');

      snippetController.previous();
      editor.type('j');
      expect(
        editor.text.getLineContent(4),
        '\tfor (var j; j < arr.length; j++) {',
      );
      expect(editor.text.getLineContent(5), '\t\tvar element = arr[j];');
      expect(editor.text.getLineContent(6), '\t\t');
      expect(editor.text.getLineContent(7), '\t}');

      snippetController.next();
      snippetController.next();
      expect(editor.position, const Position(6, 3));
    });
  });

  test('Simple canceled', () {
    snippetTest((editor, template, snippetController) {
      editor.position = const Position(4, 2);

      snippetController.insert(template);
      expect(
        editor.text.getLineContent(4),
        '\tfor (var index; index < array.length; index++) {',
      );
      expect(editor.text.getLineContent(5), '\t\tvar element = array[index];');
      expect(editor.text.getLineContent(6), '\t\t');
      expect(editor.text.getLineContent(7), '\t}');

      snippetController.cancel();
      expect(editor.position, const Position(4, 16));
    });
  });

  // test('Stops when deleting lines above', () {
  //   snippetTest((editor, codeSnippet, snippetController) {
  //     editor.position = const Position(4, 2);
  //     snippetController.insert(codeSnippet, 0, 0);

  //     editor.text.applyEdits([{
  //       forceMoveMarkers: false,
  //       identifier: null,
  //       isAutoWhitespaceEdit: false,
  //       range: Range(1, 1, 3, 1),
  //       text: null
  //     }]);

  //     expect(snippetController.isInSnippet.get(), isFalse);
  //   });
  // });

  // test('Stops when deleting lines below', () {
  //   snippetTest((editor, codeSnippet, snippetController) {
  //     editor.position = const Position(4, 2);
  //     snippetController.run(codeSnippet, 0, 0);

  //     editor.text.applyEdits([{
  //       forceMoveMarkers: false,
  //       identifier: null,
  //       isAutoWhitespaceEdit: false,
  //       range: Range(8, 1, 8, 100),
  //       text: null
  //     }]);

  //     expect(snippetController.isInSnippet.get(), isFalse);
  //   });
  // });

  // test('Stops when inserting lines above', () {
  //   snippetTest((editor, codeSnippet, snippetController) {
  //     editor.position = const Position(4, 2);
  //     snippetController.run(codeSnippet, 0, 0);

  //     editor.text.applyEdits([{
  //       forceMoveMarkers: false,
  //       identifier: null,
  //       isAutoWhitespaceEdit: false,
  //       range: Range(1, 100, 1, 100),
  //       text: '\nHello'
  //     }]);

  //     expect(snippetController.isInSnippet.get(), isFalse);
  //   });
  // });

  // test('Stops when inserting lines below', () {
  //   snippetTest((editor, codeSnippet, snippetController) {
  //     editor.position = const Position(4, 2);
  //     snippetController.run(codeSnippet, 0, 0);

  //     editor.text.applyEdits([{
  //       forceMoveMarkers: false,
  //       identifier: null,
  //       isAutoWhitespaceEdit: false,
  //       range: Range(8, 100, 8, 100),
  //       text: '\nHello'
  //     }]);

  //     expect(snippetController.isInSnippet.get(), isFalse);
  //   });
  // });

  test('Stops when calling model.setValue()', () {
    snippetTest((editor, codeSnippet, snippetController) {
      editor.position = const Position(4, 2);
      snippetController.insert(codeSnippet);

      editor.text.setValue('goodbye');

      expect(snippetController.isInSnippet.get(), isFalse);
    });
  });

  test('Stops when undoing', () {
    snippetTest((editor, codeSnippet, snippetController) {
      editor.position = const Position(4, 2);
      snippetController.insert(codeSnippet);

      editor.text.undo();

      expect(snippetController.isInSnippet.get(), isFalse);
    });
  });

  test('Stops when moving cursor outside', () {
    snippetTest((editor, codeSnippet, snippetController) {
      editor.position = const Position(4, 2);
      snippetController.insert(codeSnippet);

      editor.position = const Position(1, 1);

      expect(snippetController.isInSnippet.get(), isFalse);
    });
  });

  test('Stops when disconnecting editor model', () {
    snippetTest((editor, codeSnippet, snippetController) {
      editor.position = const Position(4, 2);
      snippetController.insert(codeSnippet);

      editor.setText(null);

      expect(snippetController.isInSnippet.get(), isFalse);
    });
  });

  test('Stops when disposing editor', () {
    snippetTest((editor, codeSnippet, snippetController) {
      editor.position = const Position(4, 2);
      snippetController.insert(codeSnippet);

      snippetController.dispose();

      expect(snippetController.isInSnippet.get(), isFalse);
    });
  });

  test('Final tabstop with multiple selections', () {
    snippetTest((editor, codeSnippet, snippetController) {
      editor.selections = [
        const Selection(1, 1, 1, 1),
        const Selection(2, 1, 2, 1),
      ];

      codeSnippet = r'foo$0';
      snippetController.insert(codeSnippet);

      expect(editor.selections.length, 2);
      final [first, second, ...] = editor.selections;
      expect(first, const Selection(1, 4, 1, 4));
      expect(second, const Selection(2, 4, 2, 4));
    });

    snippetTest((editor, codeSnippet, snippetController) {
      editor.selections = [
        const Selection(1, 1, 1, 1),
        const Selection(2, 1, 2, 1),
      ];

      codeSnippet = r'foo$0bar';
      snippetController.insert(codeSnippet);

      expect(editor.selections.length, 2);
      final [first, second, ...] = editor.selections;
      expect(first, const Selection(1, 4, 1, 4));
      expect(second, const Selection(2, 4, 2, 4));
    });

    snippetTest((editor, codeSnippet, snippetController) {
      editor.selections = [
        const Selection(1, 1, 1, 1),
        const Selection(1, 5, 1, 5),
      ];

      codeSnippet = r'foo$0bar';
      snippetController.insert(codeSnippet);

      expect(editor.selections.length, 2);
      final [first, second, ...] = editor.selections;
      expect(first, const Selection(1, 4, 1, 4));
      expect(second, const Selection(1, 14, 1, 14));
    });

    snippetTest((editor, codeSnippet, snippetController) {
      editor.selections = [
        const Selection(1, 1, 1, 1),
        const Selection(1, 5, 1, 5),
      ];

      codeSnippet = 'foo\n\$0\nbar';
      snippetController.insert(codeSnippet);

      expect(editor.selections.length, 2);
      final [first, second, ...] = editor.selections;
      expect(first, const Selection(2, 1, 2, 1));
      expect(second, const Selection(4, 1, 4, 1));
    });

    snippetTest((editor, codeSnippet, snippetController) {
      editor.selections = [
        const Selection(1, 1, 1, 1),
        const Selection(1, 5, 1, 5),
      ];

      codeSnippet = 'foo\n\$0\nbar';
      snippetController.insert(codeSnippet);

      expect(editor.selections.length, 2);
      final [first, second, ...] = editor.selections;
      expect(first, const Selection(2, 1, 2, 1));
      expect(second, const Selection(4, 1, 4, 1));
    });

    snippetTest((editor, codeSnippet, snippetController) {
      editor.selections = [const Selection(2, 7, 2, 7)];

      codeSnippet = r'xo$0r';
      snippetController.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 1),
      );

      expect(editor.selections.length, 1);
      expect(editor.selection, const Selection(2, 8, 2, 8));
    });
  });

  test('Final tabstop, #11742 simple', () {
    snippetTest((editor, codeSnippet, controller) {
      editor.selection = const Selection(1, 19, 1, 19);

      codeSnippet = r'{{% url_**$1** %}}';
      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 2),
      );

      expect(editor.selections.length, 1);
      expect(editor.selection, const Selection(1, 27, 1, 27));
      expect(editor.text.getValue(), 'example example {{% url_**** %}}');
    }, ['example example sc']);

    snippetTest((editor, codeSnippet, controller) {
      editor.selection = const Selection(1, 3, 1, 3);

      codeSnippet = ['afterEach((done) {', '\t\${1}test', '});'].join('\n');

      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 2),
      );

      expect(editor.selections.length, 1);
      expect(editor.selection, const Selection(2, 2, 2, 2));
      expect(editor.text.getValue(), 'afterEach((done) {\n\ttest\n});');
    }, ['af']);

    snippetTest((editor, codeSnippet, controller) {
      editor.selection = const Selection(1, 3, 1, 3);

      codeSnippet = ['afterEach((done) {', '\${1}\ttest', '});'].join('\n');

      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 2),
      );

      expect(editor.selections.length, 1);
      expect(editor.selection, const Selection(2, 1, 2, 1));
      expect(editor.text.getValue(), 'afterEach((done) {\n\ttest\n});');
    }, ['af']);

    snippetTest((editor, codeSnippet, controller) {
      editor.selection = const Selection(1, 9, 1, 9);

      codeSnippet = [r'aft${1}er'].join('\n');

      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 8),
      );

      expect(editor.text.getValue(), 'after');
      expect(editor.selections.length, 1);
      expect(editor.selection, const Selection(1, 4, 1, 4));
    }, ['afterone']);
  });

  test('Final tabstop, #11742 different indents', () {
    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [
        const Selection(2, 4, 2, 4),
        const Selection(1, 3, 1, 3),
      ];

      codeSnippet = ['afterEach((done) {', '\t\${0}test', '});'].join('\n');

      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 2),
      );

      expect(editor.selections.length, 2);
      final [first, second, ...] = editor.selections;

      expect(first, const Selection(5, 3, 5, 3));
      expect(second, const Selection(2, 2, 2, 2));
    }, ['af', '\taf']);
  });

  test('Final tabstop, #11890 stay at the beginning', () {
    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [const Selection(1, 5, 1, 5)];

      codeSnippet = ['afterEach((done) {', '\${1}\ttest', '});'].join('\n');

      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 2),
      );

      expect(editor.selections.length, 1);
      final [first, ...] = editor.selections;

      expect(first, const Selection(2, 3, 2, 3));
    }, ['  af']);
  });

  test('Final tabstop, no tabstop', () {
    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [const Selection(1, 3, 1, 3)];

      codeSnippet = 'afterEach';

      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 2),
      );

      expect(editor.selection, const Selection(1, 10, 1, 10));
    }, ['af', '\taf']);
  });

  test('Multiple cursor and overwriteBefore/After, issue #11060', () {
    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [
        const Selection(1, 7, 1, 7),
        const Selection(2, 4, 2, 4),
      ];

      codeSnippet = '_foo';
      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 1),
      );
      expect(editor.text.getValue(), 'this._foo\nabc_foo');
    }, ['this._', 'abc']);

    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [
        const Selection(1, 7, 1, 7),
        const Selection(2, 4, 2, 4),
      ];

      codeSnippet = 'XX';
      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 1),
      );
      expect(editor.text.getValue(), 'this.XX\nabcXX');
    }, ['this._', 'abc']);

    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [
        const Selection(1, 7, 1, 7),
        const Selection(2, 4, 2, 4),
        const Selection(3, 5, 3, 5),
      ];

      codeSnippet = '_foo';
      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 1),
      );
      expect(editor.text.getValue(), 'this._foo\nabc_foo\ndef_foo');
    }, ['this._', 'abc', 'def_']);

    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [
        const Selection(1, 7, 1, 7), // primary at 'this._'
        const Selection(2, 4, 2, 4),
        const Selection(3, 6, 3, 6),
      ];

      codeSnippet = '._foo';
      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 2),
      );
      expect(editor.text.getValue(), 'this._foo\nabc._foo\ndef._foo');
    }, ['this._', 'abc', 'def._']);

    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [
        const Selection(3, 6, 3, 6), // primary at 'def._'
        const Selection(1, 7, 1, 7),
        const Selection(2, 4, 2, 4),
      ];

      codeSnippet = '._foo';
      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 2),
      );
      expect(editor.text.getValue(), 'this._foo\nabc._foo\ndef._foo');
    }, ['this._', 'abc', 'def._']);

    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [
        const Selection(2, 4, 2, 4), // primary at 'abc'
        const Selection(3, 6, 3, 6),
        const Selection(1, 7, 1, 7),
      ];

      codeSnippet = '._foo';
      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 2),
      );
      expect(editor.text.getValue(), 'this._._foo\na._foo\ndef._._foo');
    }, ['this._', 'abc', 'def._']);
  });

  test('Multiple cursor and overwriteBefore/After, #16277', () {
    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [
        const Selection(1, 5, 1, 5),
        const Selection(2, 5, 2, 5),
      ];

      codeSnippet = 'document';
      controller.insert(
        codeSnippet,
        options: const SnippetInsertOptions(overwriteBefore: 3),
      );
      expect(editor.text.getValue(), '{document}\n{document && true}');
    }, ['{foo}', '{foo && true}']);
  });

  test('Insert snippet twice, #19449', () {
    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [const Selection(1, 1, 1, 1)];

      codeSnippet = r'for (var ${1:i}=0; ${1:i}<len; ${1:i}++) { $0 }';
      controller.insert(codeSnippet);
      expect(
        editor.text.getValue(),
        'for (var i=0; i<len; i++) {  }for (var i=0; i<len; i++) {  }',
      );
    }, ['for (var i=0; i<len; i++) {  }']);

    snippetTest((editor, codeSnippet, controller) {
      editor.selections = [const Selection(1, 1, 1, 1)];

      codeSnippet = r'for (let ${1:i}=0; ${1:i}<len; ${1:i}++) { $0 }';
      controller.insert(codeSnippet);
      expect(
        editor.text.getValue(),
        'for (let i=0; i<len; i++) {  }for (var i=0; i<len; i++) {  }',
      );
    }, ['for (var i=0; i<len; i++) {  }']);
  });
}
