// Upstream: src/vs/editor/contrib/linesOperations/test/browser/linesOperations.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';

void main() {
  group('SortLinesAscendingAction', () {
    test('should sort selected lines in ascending order', () {
      withTestCodeEditor(['omicron', 'beta', 'alpha'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 1, 3, 5);
        LinesCommands.sortLinesAscending.execute(editor);
        expect(model.getLinesContent(), ['alpha', 'beta', 'omicron']);
        expect(editor.selections, [const Selection(1, 1, 3, 7)]);
      });
    });

    test('should sort lines in ascending order', () {
      withTestCodeEditor(['omicron', 'beta', 'alpha'].join('\n'), (editor) {
        final model = editor.model;

        LinesCommands.sortLinesAscending.execute(editor);
        expect(model.getLinesContent(), ['alpha', 'beta', 'omicron']);
      });
    });

    test('should sort multiple selections in ascending order', () {
      withTestCodeEditor(
        ['omicron', 'beta', 'alpha', '', 'omicron', 'beta', 'alpha'].join('\n'),
        (editor) {
          final model = editor.model;

          editor.selections = [
            const Selection(1, 1, 3, 5),
            const Selection(5, 1, 7, 5),
          ];
          LinesCommands.sortLinesAscending.execute(editor);
          expect(model.getLinesContent(), [
            'alpha',
            'beta',
            'omicron',
            '',
            'alpha',
            'beta',
            'omicron',
          ]);
          const expectedSelections = [
            Selection(1, 1, 3, 7),
            Selection(5, 1, 7, 7),
          ];
          expect(editor.selections, expectedSelections);
        },
      );
    });

    test('applies to whole document when selection is single line', () {
      withTestCodeEditor(['omicron', 'beta', 'alpha'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(2, 1, 2, 4);
        LinesCommands.sortLinesAscending.execute(editor);
        expect(model.getLinesContent(), ['alpha', 'beta', 'omicron']);
      });
    });
  });

  group('SortLinesDescendingAction', () {
    test('should sort selected lines in descending order', () {
      withTestCodeEditor(['alpha', 'beta', 'omicron'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 1, 3, 7);
        LinesCommands.sortLinesDescending.execute(editor);
        expect(model.getLinesContent(), ['omicron', 'beta', 'alpha']);
        expect(editor.selections, [const Selection(1, 1, 3, 5)]);
      });
    });

    test('should sort multiple selections in descending order', () {
      withTestCodeEditor(
        ['alpha', 'beta', 'omicron', '', 'alpha', 'beta', 'omicron'].join('\n'),
        (editor) {
          final model = editor.model;

          editor.selections = [
            const Selection(1, 1, 3, 7),
            const Selection(5, 1, 7, 7),
          ];
          LinesCommands.sortLinesDescending.execute(editor);
          expect(model.getLinesContent(), [
            'omicron',
            'beta',
            'alpha',
            '',
            'omicron',
            'beta',
            'alpha',
          ]);
          const expectedSelections = [
            Selection(1, 1, 3, 5),
            Selection(5, 1, 7, 5),
          ];
          expect(editor.selections, expectedSelections);
        },
      );
    });
  });

  group('DeleteDuplicateLinesAction', () {
    test('should remove duplicate lines within selection', () {
      withTestCodeEditor(
        ['alpha', 'beta', 'beta', 'beta', 'alpha', 'omicron'].join('\n'),
        (editor) {
          final model = editor.model;

          editor.selection = const Selection(1, 3, 6, 4);
          LinesCommands.deleteDuplicateLines.execute(editor);
          expect(model.getLinesContent(), ['alpha', 'beta', 'omicron']);
          expect(editor.selections, [const Selection(1, 1, 3, 8)]);
        },
      );
    });

    test('should remove duplicate lines', () {
      withTestCodeEditor(
        ['alpha', 'beta', 'beta', 'beta', 'alpha', 'omicron'].join('\n'),
        (editor) {
          final model = editor.model;

          LinesCommands.deleteDuplicateLines.execute(editor);
          expect(model.getLinesContent(), ['alpha', 'beta', 'omicron']);
          expect(editor.selection.isEmpty, isTrue);
        },
      );
    });

    test('should remove duplicate lines in multiple selections', () {
      withTestCodeEditor(
        [
          'alpha',
          'beta',
          'beta',
          'omicron',
          '',
          'alpha',
          'alpha',
          'beta',
        ].join('\n'),
        (editor) {
          final model = editor.model;

          editor.selections = [
            const Selection(1, 2, 4, 3),
            const Selection(6, 2, 8, 3),
          ];
          LinesCommands.deleteDuplicateLines.execute(editor);
          expect(model.getLinesContent(), [
            'alpha',
            'beta',
            'omicron',
            '',
            'alpha',
            'beta',
          ]);
          const expectedSelections = [
            Selection(1, 1, 3, 8),
            Selection(5, 1, 6, 5),
          ];
          expect(editor.selections, expectedSelections);
        },
      );
    });

    test('applies to whole document when selection is single line', () {
      withTestCodeEditor(['alpha', 'beta', 'alpha', 'omicron'].join('\n'), (
        editor,
      ) {
        final model = editor.model;

        editor.selection = const Selection(2, 1, 2, 2);
        LinesCommands.deleteDuplicateLines.execute(editor);
        expect(model.getLinesContent(), ['alpha', 'beta', 'omicron']);
      });
    });
  });

  group('DeleteAllLeftAction', () {
    test('should delete to the left of the cursor', () {
      withTestCodeEditor(['one', 'two', 'three'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 2, 1, 2);
        LinesCommands.deleteAllLeft.execute(editor);
        expect(model.getLineContent(1), 'ne');

        editor.selections = [
          const Selection(2, 2, 2, 2),
          const Selection(3, 2, 3, 2),
        ];
        LinesCommands.deleteAllLeft.execute(editor);
        expect(model.getLineContent(2), 'wo');
        expect(model.getLineContent(3), 'hree');
      });
    });

    test('should jump to the previous line when on first column', () {
      withTestCodeEditor(['one', 'two', 'three'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(2, 1, 2, 1);
        LinesCommands.deleteAllLeft.execute(editor);
        expect(model.getLineContent(1), 'onetwo');

        editor.selections = [
          const Selection(1, 1, 1, 1),
          const Selection(2, 1, 2, 1),
        ];
        LinesCommands.deleteAllLeft.execute(editor);
        expect(model.getLinesContent()[0], 'onetwothree');
        expect(model.getLinesContent().length, 1);

        editor.selection = const Selection(1, 1, 1, 1);
        LinesCommands.deleteAllLeft.execute(editor);
        expect(model.getLinesContent()[0], 'onetwothree');
      });
    });

    test('should keep deleting lines in multi cursor mode', () {
      withTestCodeEditor(
        [
          'hi my name is Carlos Matos',
          'BCC',
          'waso waso waso',
          'my wife doesnt believe in me',
          'nonononono',
          'bitconneeeect',
        ].join('\n'),
        (editor) {
          final model = editor.model;

          const beforeSecondWasoSelection = Selection(3, 5, 3, 5);
          const endOfBCCSelection = Selection(2, 4, 2, 4);
          const endOfNonono = Selection(5, 11, 5, 11);

          editor.selections = [
            beforeSecondWasoSelection,
            endOfBCCSelection,
            endOfNonono,
          ];

          LinesCommands.deleteAllLeft.execute(editor);
          var selections = editor.selections;

          expect(model.getLineContent(2), '');
          expect(model.getLineContent(3), ' waso waso');
          expect(model.getLineContent(5), '');

          expect(
            [
              selections[0].startLineNumber,
              selections[0].startColumn,
              selections[0].endLineNumber,
              selections[0].endColumn,
            ],
            [3, 1, 3, 1],
          );

          expect(
            [
              selections[1].startLineNumber,
              selections[1].startColumn,
              selections[1].endLineNumber,
              selections[1].endColumn,
            ],
            [2, 1, 2, 1],
          );

          expect(
            [
              selections[2].startLineNumber,
              selections[2].startColumn,
              selections[2].endLineNumber,
              selections[2].endColumn,
            ],
            [5, 1, 5, 1],
          );

          LinesCommands.deleteAllLeft.execute(editor);
          selections = editor.selections;

          expect(
            model.getLineContent(1),
            'hi my name is Carlos Matos waso waso',
          );
          expect(selections.length, 2);

          expect(
            [
              selections[0].startLineNumber,
              selections[0].startColumn,
              selections[0].endLineNumber,
              selections[0].endColumn,
            ],
            [1, 27, 1, 27],
          );

          expect(
            [
              selections[1].startLineNumber,
              selections[1].startColumn,
              selections[1].endLineNumber,
              selections[1].endColumn,
            ],
            [2, 29, 2, 29],
          );
        },
      );
    });

    test('should work in multi cursor mode', () {
      withTestCodeEditor(
        [
          'hello',
          'world',
          'hello world',
          'hello',
          'bonjour',
          'hola',
          'world',
          'hello world',
        ].join('\n'),
        (editor) {
          final model = editor.model;

          editor.selections = [
            const Selection(1, 2, 1, 2),
            const Selection(1, 4, 1, 4),
          ];
          LinesCommands.deleteAllLeft.execute(editor);
          expect(model.getLineContent(1), 'lo');

          editor.selections = [
            const Selection(2, 2, 2, 2),
            const Selection(2, 4, 2, 5),
          ];
          LinesCommands.deleteAllLeft.execute(editor);
          expect(model.getLineContent(2), 'd');

          editor.selections = [
            const Selection(3, 2, 3, 5),
            const Selection(3, 7, 3, 7),
          ];
          LinesCommands.deleteAllLeft.execute(editor);
          expect(model.getLineContent(3), 'world');

          editor.selections = [
            const Selection(4, 3, 4, 3),
            const Selection(4, 5, 5, 4),
          ];
          LinesCommands.deleteAllLeft.execute(editor);
          expect(model.getLineContent(4), 'jour');

          editor.selections = [
            const Selection(5, 3, 6, 3),
            const Selection(6, 5, 7, 5),
            const Selection(7, 7, 7, 7),
          ];
          LinesCommands.deleteAllLeft.execute(editor);
          expect(model.getLineContent(5), 'world');
        },
      );
    });

    test('issue #36234: should push undo stop', () {
      withTestCodeEditor(['one', 'two', 'three'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 1, 1, 1);

        editor.viewModel.type('Typing some text here on line ');
        expect(model.getLineContent(1), 'Typing some text here on line one');
        expect(editor.selection, const Selection(1, 31, 1, 31));

        LinesCommands.deleteAllLeft.execute(editor);
        expect(model.getLineContent(1), 'one');
        expect(editor.selection, const Selection(1, 1, 1, 1));

        editor.model.undo();
        expect(model.getLineContent(1), 'Typing some text here on line one');
        expect(editor.selection, const Selection(1, 31, 1, 31));
      });
    });
  });

  group('JoinLinesAction', () {
    test('should join lines and insert space if necessary', () {
      withTestCodeEditor(
        [
          'hello',
          'world',
          'hello ',
          'world',
          'hello		',
          '	world',
          'hello   ',
          '	world',
          '',
          '',
          'hello world',
        ].join('\n'),
        (editor) {
          final model = editor.model;

          editor.selection = const Selection(1, 2, 1, 2);
          LinesCommands.joinLines.execute(editor);
          expect(model.getLineContent(1), 'hello world');
          expect(editor.selections, [const Selection(1, 6, 1, 6)]);

          editor.selection = const Selection(2, 2, 2, 2);
          LinesCommands.joinLines.execute(editor);
          expect(model.getLineContent(2), 'hello world');
          expect(editor.selections, [const Selection(2, 7, 2, 7)]);

          editor.selection = const Selection(3, 2, 3, 2);
          LinesCommands.joinLines.execute(editor);
          expect(model.getLineContent(3), 'hello world');
          expect(editor.selections, [const Selection(3, 7, 3, 7)]);

          editor.selection = const Selection(4, 2, 5, 3);
          LinesCommands.joinLines.execute(editor);
          expect(model.getLineContent(4), 'hello world');
          expect(editor.selections, [const Selection(4, 2, 4, 8)]);

          editor.selection = const Selection(5, 1, 7, 3);
          LinesCommands.joinLines.execute(editor);
          expect(model.getLineContent(5), 'hello world');
          expect(editor.selections, [const Selection(5, 1, 5, 3)]);
        },
      );
    });

    test('#50471 Join lines at the end of document', () {
      withTestCodeEditor(['hello', 'world'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(2, 1, 2, 1);
        LinesCommands.joinLines.execute(editor);
        expect(model.getLineContent(1), 'hello');
        expect(model.getLineContent(2), 'world');
        expect(editor.selections, [const Selection(2, 6, 2, 6)]);
      });
    });

    test('should work in multi cursor mode', () {
      withTestCodeEditor(
        [
          'hello',
          'world',
          'hello ',
          'world',
          'hello		',
          '	world',
          'hello   ',
          '	world',
          '',
          '',
          'hello world',
        ].join('\n'),
        (editor) {
          final model = editor.model;

          editor.selections = [
            /** primary cursor */
            const Selection(5, 2, 5, 2),
            const Selection(1, 2, 1, 2),
            const Selection(3, 2, 4, 2),
            const Selection(5, 4, 6, 3),
            const Selection(7, 5, 8, 4),
            const Selection(10, 1, 10, 1),
          ];

          LinesCommands.joinLines.execute(editor);
          expect(
            model.getLinesContent().join('\n'),
            'hello world\nhello world\nhello world\nhello world\n\nhello world',
          );
          expect(editor.selections, [
            /** primary cursor */
            const Selection(3, 4, 3, 8),
            const Selection(1, 6, 1, 6),
            const Selection(2, 2, 2, 8),
            const Selection(4, 5, 4, 9),
            const Selection(6, 1, 6, 1),
          ]);
        },
      );
    });

    test('should push undo stop', () {
      withTestCodeEditor(['hello', 'world'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 6, 1, 6);

        editor.viewModel.type(' my dear');
        expect(model.getLineContent(1), 'hello my dear');
        expect(editor.selection, const Selection(1, 14, 1, 14));

        LinesCommands.joinLines.execute(editor);
        expect(model.getLineContent(1), 'hello my dear world');
        expect(editor.selection, const Selection(1, 14, 1, 14));

        editor.model.undo();
        expect(model.getLineContent(1), 'hello my dear');
        expect(editor.selection, const Selection(1, 14, 1, 14));
      });
    });
  });

  group('ReverseLinesAction', () {
    test('reverses lines', () {
      withTestCodeEditor(['alice', 'bob', 'charlie'].join('\n'), (editor) {
        final model = editor.model;

        LinesCommands.reverseLines.execute(editor);
        expect(model.getLinesContent(), ['charlie', 'bob', 'alice']);
      });
    });

    test('excludes empty last line', () {
      withTestCodeEditor(['alice', 'bob', 'charlie', ''].join('\n'), (editor) {
        final model = editor.model;

        LinesCommands.reverseLines.execute(editor);
        expect(model.getLinesContent(), ['charlie', 'bob', 'alice', '']);
      });
    });

    test('updates cursor', () {
      withTestCodeEditor(['alice', 'bob', 'charlie'].join('\n'), (editor) {
        // cursor at third column of third line 'charlie'
        editor.position = const Position(3, 3);

        LinesCommands.reverseLines.execute(editor);
        // cursor at third column of *first* line 'charlie'
        expect(editor.position, const Position(1, 3));
      });
    });

    test('preserves cursor on empty last line', () {
      withTestCodeEditor(['alice', 'bob', 'charlie', ''].join('\n'), (editor) {
        editor.position = const Position(4, 1);

        LinesCommands.reverseLines.execute(editor);
        expect(editor.position, const Position(4, 1));
      });
    });

    test(
      'does not duplicate a line when another cursor is on the empty last line',
      () {
        withTestCodeEditor(['alice', 'bob', 'charlie', ''].join('\n'), (
          editor,
        ) {
          final model = editor.model;
          editor.selections = [
            const Selection(1, 1, 2, 4),
            const Selection(4, 1, 4, 1),
          ];

          LinesCommands.reverseLines.execute(editor);
          expect(model.getLinesContent(), ['bob', 'alice', 'charlie', '']);
        });
      },
    );

    test('is a no-op on an empty document', () {
      withTestCodeEditor([''].join('\n'), (editor) {
        final model = editor.model;

        LinesCommands.reverseLines.execute(editor);
        expect(model.getLinesContent(), ['']);
      });
    });

    test('preserves selected text when selections do not span lines', () {
      withTestCodeEditor(['alice', 'bob', 'charlie', ''].join('\n'), (editor) {
        final model = editor.model;
        editor.selections = [
          const Selection(1, 1, 1, 3),
          const Selection(2, 1, 2, 4),
          const Selection(3, 1, 3, 5),
        ];
        const expectedSelectedText = ['al', 'bob', 'char'];
        expect(
          editor.selections.map(model.getValueInRange),
          expectedSelectedText,
        );

        LinesCommands.reverseLines.execute(editor);
        expect(
          editor.selections.map(model.getValueInRange),
          expectedSelectedText,
        );
      });
    });

    test('reverses lines within selection', () {
      withTestCodeEditor(
        ['line1', 'line2', 'line3', 'line4', 'line5'].join('\n'),
        (editor) {
          final model = editor.model;

          // Select lines 2-4
          editor.selection = const Selection(2, 1, 4, 6);
          LinesCommands.reverseLines.execute(editor);
          expect(model.getLinesContent(), [
            'line1',
            'line4',
            'line3',
            'line2',
            'line5',
          ]);
        },
      );
    });

    test('reverses lines within partial selection', () {
      withTestCodeEditor(
        ['line1', 'line2', 'line3', 'line4', 'line5'].join('\n'),
        (editor) {
          final model = editor.model;

          // Select partial lines 2-4 (from middle of line2 to middle of line4)
          editor.selection = const Selection(2, 3, 4, 3);
          LinesCommands.reverseLines.execute(editor);
          expect(model.getLinesContent(), [
            'line1',
            'line4',
            'line3',
            'line2',
            'line5',
          ]);
        },
      );
    });

    test('reverses lines with multiple selections', () {
      withTestCodeEditor(
        ['line1', 'line2', 'line3', 'line4', 'line5', 'line6'].join('\n'),
        (editor) {
          final model = editor.model;

          // Select lines 1-2 and lines 4-5
          editor.selections = [
            const Selection(1, 1, 2, 6),
            const Selection(4, 1, 5, 6),
          ];
          LinesCommands.reverseLines.execute(editor);
          expect(model.getLinesContent(), [
            'line2',
            'line1',
            'line3',
            'line5',
            'line4',
            'line6',
          ]);
        },
      );
    });

    test('updates selection positions after reversal', () {
      withTestCodeEditor(['line1', 'line2', 'line3', 'line4'].join('\n'), (
        editor,
      ) {
        // Select lines 1-3
        editor.selection = const Selection(1, 2, 3, 3);
        LinesCommands.reverseLines.execute(editor);

        // After reversal, selection should be updated to maintain relative position
        // Originally line 1 col 2 -> line 3 col 3, so after reversal should be line 3 col 2 -> line 1 col 3
        final selection = editor.selection;
        // The selection should cover the same logical text after reversal
        // Range normalization ensures startLineNumber <= endLineNumber
        expect(selection.startLineNumber, 1);
        expect(selection.startColumn, 3);
        expect(selection.endLineNumber, 3);
        expect(selection.endColumn, 2);
      });
    });

    test('applies to whole document when selection is single line', () {
      withTestCodeEditor(['line1', 'line2', 'line3'].join('\n'), (editor) {
        final model = editor.model;

        // Select only line 2
        editor.selection = const Selection(2, 1, 2, 6);
        LinesCommands.reverseLines.execute(editor);
        expect(model.getLinesContent(), ['line3', 'line2', 'line1']);
      });
    });

    test('excludes end line when selection ends at column 1', () {
      withTestCodeEditor(
        ['line1', 'line2', 'line3', 'line4', 'line5'].join('\n'),
        (editor) {
          final model = editor.model;

          // Select from line 2 to line 4 column 1 (should exclude line 4)
          editor.selection = const Selection(2, 1, 4, 1);
          LinesCommands.reverseLines.execute(editor);
          expect(model.getLinesContent(), [
            'line1',
            'line3',
            'line2',
            'line4',
            'line5',
          ]);
        },
      );
    });

    test('applies to whole document when selection is single line', () {
      withTestCodeEditor(['omicron', 'beta', 'alpha'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(2, 1, 2, 4);
        LinesCommands.reverseLines.execute(editor);
        expect(model.getLinesContent(), ['alpha', 'beta', 'omicron']);
      });
    });
  });

  test('transpose', () {
    withTestCodeEditor(['hello world', '', '', '   '].join('\n'), (editor) {
      final model = editor.model;

      editor.selection = const Selection(1, 1, 1, 1);
      LinesCommands.transposeLetters.execute(editor);
      expect(model.getLineContent(1), 'hello world');
      expect(editor.selections, [const Selection(1, 2, 1, 2)]);

      editor.selection = const Selection(1, 6, 1, 6);
      LinesCommands.transposeLetters.execute(editor);
      expect(model.getLineContent(1), 'hell oworld');
      expect(editor.selections, [const Selection(1, 7, 1, 7)]);

      editor.selection = const Selection(1, 12, 1, 12);
      LinesCommands.transposeLetters.execute(editor);
      expect(model.getLineContent(1), 'hell oworl');
      expect(editor.selections, [const Selection(2, 2, 2, 2)]);

      editor.selection = const Selection(3, 1, 3, 1);
      LinesCommands.transposeLetters.execute(editor);
      expect(model.getLineContent(3), '');
      expect(editor.selections, [const Selection(4, 1, 4, 1)]);

      editor.selection = const Selection(4, 2, 4, 2);
      LinesCommands.transposeLetters.execute(editor);
      expect(model.getLineContent(4), '   ');
      expect(editor.selections, [const Selection(4, 3, 4, 3)]);
    });

    // fix #16633
    withTestCodeEditor(
      [
        '',
        '',
        'hello',
        'world',
        '',
        'hello world',
        '',
        'hello world',
      ].join('\n'),
      (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 1, 1, 1);
        LinesCommands.transposeLetters.execute(editor);
        expect(model.getLineContent(2), '');
        expect(editor.selections, [const Selection(2, 1, 2, 1)]);

        editor.selection = const Selection(3, 6, 3, 6);
        LinesCommands.transposeLetters.execute(editor);
        expect(model.getLineContent(4), 'oworld');
        expect(editor.selections, [const Selection(4, 2, 4, 2)]);

        editor.selection = const Selection(6, 12, 6, 12);
        LinesCommands.transposeLetters.execute(editor);
        expect(model.getLineContent(7), 'd');
        expect(editor.selections, [const Selection(7, 2, 7, 2)]);

        editor.selection = const Selection(8, 12, 8, 12);
        LinesCommands.transposeLetters.execute(editor);
        expect(model.getLineContent(8), 'hello world');
        expect(editor.selections, [const Selection(8, 12, 8, 12)]);
      },
    );
  });

  test('toggle case', () {
    withTestCodeEditor(
      [
        'hello world',
        'öçşğü',
        'parseHTMLString',
        'getElementById',
        'insertHTML',
        'PascalCase',
        'CSSSelectorsList',
        'iD',
        'tEST',
        'öçşÖÇŞğüĞÜ',
        'audioConverter.convertM4AToMP3();',
        'snake_case',
        'Capital_Snake_Case',
        'function helloWorld() {',
        'return someGlobalObject.printHelloWorld("en", "utf-8");',
        '}',
        'helloWorld();',
        "'JavaScript'",
        'parseHTML4String',
        '_accessor: ServicesAccessor',
      ].join('\n'),
      (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 1, 1, 12);
        LinesCommands.toUpperCase.execute(editor);
        expect(model.getLineContent(1), 'HELLO WORLD');
        expect(editor.selections, [const Selection(1, 1, 1, 12)]);

        editor.selection = const Selection(1, 1, 1, 12);
        LinesCommands.toLowerCase.execute(editor);
        expect(model.getLineContent(1), 'hello world');
        expect(editor.selections, [const Selection(1, 1, 1, 12)]);

        editor.selection = const Selection(1, 3, 1, 3);
        LinesCommands.toUpperCase.execute(editor);
        expect(model.getLineContent(1), 'HELLO world');
        expect(editor.selections, [const Selection(1, 3, 1, 3)]);

        editor.selection = const Selection(1, 4, 1, 4);
        LinesCommands.toLowerCase.execute(editor);
        expect(model.getLineContent(1), 'hello world');
        expect(editor.selections, [const Selection(1, 4, 1, 4)]);

        editor.selection = const Selection(1, 1, 1, 12);
        LinesCommands.toTitleCase.execute(editor);
        expect(model.getLineContent(1), 'Hello World');
        expect(editor.selections, [const Selection(1, 1, 1, 12)]);

        editor.selection = const Selection(2, 1, 2, 6);
        LinesCommands.toUpperCase.execute(editor);
        expect(model.getLineContent(2), 'ÖÇŞĞÜ');
        expect(editor.selections, [const Selection(2, 1, 2, 6)]);

        editor.selection = const Selection(2, 1, 2, 6);
        LinesCommands.toLowerCase.execute(editor);
        expect(model.getLineContent(2), 'öçşğü');
        expect(editor.selections, [const Selection(2, 1, 2, 6)]);

        editor.selection = const Selection(2, 1, 2, 6);
        LinesCommands.toTitleCase.execute(editor);
        expect(model.getLineContent(2), 'Öçşğü');
        expect(editor.selections, [const Selection(2, 1, 2, 6)]);

        editor.selection = const Selection(3, 1, 3, 16);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(3), 'parse_html_string');
        expect(editor.selections, [const Selection(3, 1, 3, 18)]);

        editor.selection = const Selection(4, 1, 4, 15);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(4), 'get_element_by_id');
        expect(editor.selections, [const Selection(4, 1, 4, 18)]);

        editor.selection = const Selection(5, 1, 5, 11);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(5), 'insert_html');
        expect(editor.selections, [const Selection(5, 1, 5, 12)]);

        editor.selection = const Selection(6, 1, 6, 11);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(6), 'pascal_case');
        expect(editor.selections, [const Selection(6, 1, 6, 12)]);

        editor.selection = const Selection(7, 1, 7, 17);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(7), 'css_selectors_list');
        expect(editor.selections, [const Selection(7, 1, 7, 19)]);

        editor.selection = const Selection(8, 1, 8, 3);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(8), 'i_d');
        expect(editor.selections, [const Selection(8, 1, 8, 4)]);

        editor.selection = const Selection(9, 1, 9, 5);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(9), 't_est');
        expect(editor.selections, [const Selection(9, 1, 9, 6)]);

        editor.selection = const Selection(10, 1, 10, 11);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(10), 'öçş_öç_şğü_ğü');
        expect(editor.selections, [const Selection(10, 1, 10, 14)]);

        editor.selection = const Selection(11, 1, 11, 34);
        LinesCommands.toSnakeCase.execute(editor);
        expect(
          model.getLineContent(11),
          'audio_converter.convert_m4a_to_mp3();',
        );
        expect(editor.selections, [const Selection(11, 1, 11, 38)]);

        editor.selection = const Selection(12, 1, 12, 11);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(12), 'snake_case');
        expect(editor.selections, [const Selection(12, 1, 12, 11)]);

        editor.selection = const Selection(13, 1, 13, 19);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(13), 'capital_snake_case');
        expect(editor.selections, [const Selection(13, 1, 13, 19)]);

        editor.selection = const Selection(14, 1, 17, 14);
        LinesCommands.toSnakeCase.execute(editor);
        expect(
          model.getValueInRange(const Selection(14, 1, 17, 15)),
          'function hello_world() {\n'
          'return some_global_object.print_hello_world("en", "utf-8");\n'
          '}\n'
          'hello_world();',
        );
        expect(editor.selections, [const Selection(14, 1, 17, 15)]);

        editor.selection = const Selection(18, 1, 18, 13);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(18), "'java_script'");
        expect(editor.selections, [const Selection(18, 1, 18, 14)]);

        editor.selection = const Selection(19, 1, 19, 17);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(19), 'parse_html4_string');
        expect(editor.selections, [const Selection(19, 1, 19, 19)]);

        editor.selection = const Selection(20, 1, 20, 28);
        LinesCommands.toSnakeCase.execute(editor);
        expect(model.getLineContent(20), '_accessor: services_accessor');
        expect(editor.selections, [const Selection(20, 1, 20, 29)]);
      },
    );

    withTestCodeEditor(
      [
        'foO baR BaZ',
        'foO\'baR\'BaZ',
        'foO[baR]BaZ',
        'foO`baR~BaZ',
        'foO^baR%BaZ',
        r'foO$baR!BaZ',
        '\'physician\'s assistant\'',
      ].join('\n'),
      (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 1, 1, 12);
        LinesCommands.toTitleCase.execute(editor);
        expect(model.getLineContent(1), 'Foo Bar Baz');

        editor.selection = const Selection(2, 1, 2, 12);
        LinesCommands.toTitleCase.execute(editor);
        expect(model.getLineContent(2), 'Foo\'bar\'baz');

        editor.selection = const Selection(3, 1, 3, 12);
        LinesCommands.toTitleCase.execute(editor);
        expect(model.getLineContent(3), 'Foo[Bar]Baz');

        editor.selection = const Selection(4, 1, 4, 12);
        LinesCommands.toTitleCase.execute(editor);
        expect(model.getLineContent(4), 'Foo`Bar~Baz');

        editor.selection = const Selection(5, 1, 5, 12);
        LinesCommands.toTitleCase.execute(editor);
        expect(model.getLineContent(5), 'Foo^Bar%Baz');

        editor.selection = const Selection(6, 1, 6, 12);
        LinesCommands.toTitleCase.execute(editor);
        expect(model.getLineContent(6), r'Foo$Bar!Baz');

        editor.selection = const Selection(7, 1, 7, 23);
        LinesCommands.toTitleCase.execute(editor);
        expect(model.getLineContent(7), '\'Physician\'s Assistant\'');
      },
    );

    withTestCodeEditor(
      [
        'camel from words',
        'from_snake_case',
        'from-kebab-case',
        'alreadyCamel',
        'ReTain_some_CAPitalization',
        'my_var.test_function()',
        'öçş_öç_şğü_ğü',
        'XMLHttpRequest',
        '\tfunction hello_world() {',
        '\t\treturn some_global_object;',
        '\t}',
      ].join('\n'),
      (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 1, 1, 18);
        LinesCommands.toCamelCase.execute(editor);
        expect(model.getLineContent(1), 'camelFromWords');

        editor.selection = const Selection(2, 1, 2, 15);
        LinesCommands.toCamelCase.execute(editor);
        expect(model.getLineContent(2), 'fromSnakeCase');

        editor.selection = const Selection(3, 1, 3, 15);
        LinesCommands.toCamelCase.execute(editor);
        expect(model.getLineContent(3), 'fromKebabCase');

        editor.selection = const Selection(4, 1, 4, 12);
        LinesCommands.toCamelCase.execute(editor);
        expect(model.getLineContent(4), 'alreadyCamel');

        editor.selection = const Selection(5, 1, 5, 26);
        LinesCommands.toCamelCase.execute(editor);
        expect(model.getLineContent(5), 'reTainSomeCAPitalization');

        editor.selection = const Selection(6, 1, 6, 23);
        LinesCommands.toCamelCase.execute(editor);
        expect(model.getLineContent(6), 'myVar.testFunction()');

        editor.selection = const Selection(7, 1, 7, 14);
        LinesCommands.toCamelCase.execute(editor);
        expect(model.getLineContent(7), 'öçşÖçŞğüĞü');

        editor.selection = const Selection(8, 1, 8, 14);
        LinesCommands.toCamelCase.execute(editor);
        expect(model.getLineContent(8), 'XMLHttpRequest');

        editor.selection = const Selection(9, 1, 11, 2);
        LinesCommands.toCamelCase.execute(editor);
        expect(
          model.getValueInRange(const Selection(9, 1, 11, 3)),
          '\tfunction helloWorld() {\n\t\treturn someGlobalObject;\n\t}',
        );
      },
    );

    withTestCodeEditor(['', '   '].join('\n'), (editor) {
      final model = editor.model;

      editor.selection = const Selection(1, 1, 1, 1);
      LinesCommands.toUpperCase.execute(editor);
      expect(model.getLineContent(1), '');
      expect(editor.selections, [const Selection(1, 1, 1, 1)]);

      editor.selection = const Selection(1, 1, 1, 1);
      LinesCommands.toLowerCase.execute(editor);
      expect(model.getLineContent(1), '');
      expect(editor.selections, [const Selection(1, 1, 1, 1)]);

      editor.selection = const Selection(2, 2, 2, 2);
      LinesCommands.toUpperCase.execute(editor);
      expect(model.getLineContent(2), '   ');
      expect(editor.selections, [const Selection(2, 2, 2, 2)]);

      editor.selection = const Selection(2, 2, 2, 2);
      LinesCommands.toLowerCase.execute(editor);
      expect(model.getLineContent(2), '   ');
      expect(editor.selections, [const Selection(2, 2, 2, 2)]);
    });

    withTestCodeEditor(
      [
        'hello world',
        'öçşğü',
        'parseHTMLString',
        'getElementById',
        'PascalCase',
        'öçşÖÇŞğüĞÜ',
        'audioConverter.convertM4AToMP3();',
        'Capital_Snake_Case',
        'parseHTML4String',
        '_accessor: ServicesAccessor',
        'Kebab-Case',
      ].join('\n'),
      (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 1, 1, 12);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(1), 'hello world');
        expect(editor.selections, [const Selection(1, 1, 1, 12)]);

        editor.selection = const Selection(2, 1, 2, 6);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(2), 'öçşğü');
        expect(editor.selections, [const Selection(2, 1, 2, 6)]);

        editor.selection = const Selection(3, 1, 3, 16);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(3), 'parse-html-string');
        expect(editor.selections, [const Selection(3, 1, 3, 18)]);

        editor.selection = const Selection(4, 1, 4, 15);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(4), 'get-element-by-id');
        expect(editor.selections, [const Selection(4, 1, 4, 18)]);

        editor.selection = const Selection(5, 1, 5, 11);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(5), 'pascal-case');
        expect(editor.selections, [const Selection(5, 1, 5, 12)]);

        editor.selection = const Selection(6, 1, 6, 11);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(6), 'öçş-öç-şğü-ğü');
        expect(editor.selections, [const Selection(6, 1, 6, 14)]);

        editor.selection = const Selection(7, 1, 7, 34);
        LinesCommands.toKebabCase.execute(editor);
        expect(
          model.getLineContent(7),
          'audio-converter.convert-m4a-to-mp3();',
        );
        expect(editor.selections, [const Selection(7, 1, 7, 38)]);

        editor.selection = const Selection(8, 1, 8, 19);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(8), 'capital-snake-case');
        expect(editor.selections, [const Selection(8, 1, 8, 19)]);

        editor.selection = const Selection(9, 1, 9, 17);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(9), 'parse-html4-string');
        expect(editor.selections, [const Selection(9, 1, 9, 19)]);

        editor.selection = const Selection(10, 1, 10, 28);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(10), '_accessor: services-accessor');
        expect(editor.selections, [const Selection(10, 1, 10, 29)]);

        editor.selection = const Selection(11, 1, 11, 11);
        LinesCommands.toKebabCase.execute(editor);
        expect(model.getLineContent(11), 'kebab-case');
        expect(editor.selections, [const Selection(11, 1, 11, 11)]);
      },
    );

    withTestCodeEditor(
      [
        'hello world',
        'öçşğü',
        'parseHTMLString',
        'getElementById',
        'PascalCase',
        'öçşÖÇŞğüĞÜ',
        'audioConverter.convertM4AToMP3();',
        'Capital_Snake_Case',
        'parseHTML4String',
        'Kebab-Case',
        'FOO_BAR',
        'FOO BAR A',
        'xML_HTTP-reQUEsT',
        'ÉCOLE',
        'ΩMEGA_CASE',
        'ДОМ_ТЕСТ',
      ].join('\n'),
      (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 1, 1, 12);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(1), 'HelloWorld');
        expect(editor.selections, [const Selection(1, 1, 1, 11)]);

        editor.selection = const Selection(2, 1, 2, 6);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(2), 'Öçşğü');
        expect(editor.selections, [const Selection(2, 1, 2, 6)]);

        editor.selection = const Selection(3, 1, 3, 16);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(3), 'ParseHTMLString');
        expect(editor.selections, [const Selection(3, 1, 3, 16)]);

        editor.selection = const Selection(4, 1, 4, 15);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(4), 'GetElementById');
        expect(editor.selections, [const Selection(4, 1, 4, 15)]);

        editor.selection = const Selection(5, 1, 5, 11);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(5), 'PascalCase');
        expect(editor.selections, [const Selection(5, 1, 5, 11)]);

        editor.selection = const Selection(6, 1, 6, 11);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(6), 'ÖçşÖÇŞğüĞÜ');
        expect(editor.selections, [const Selection(6, 1, 6, 11)]);

        editor.selection = const Selection(7, 1, 7, 34);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(7), 'AudioConverter.ConvertM4AToMP3();');
        expect(editor.selections, [const Selection(7, 1, 7, 34)]);

        editor.selection = const Selection(8, 1, 8, 19);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(8), 'CapitalSnakeCase');
        expect(editor.selections, [const Selection(8, 1, 8, 17)]);

        editor.selection = const Selection(9, 1, 9, 17);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(9), 'ParseHTML4String');
        expect(editor.selections, [const Selection(9, 1, 9, 17)]);

        editor.selection = const Selection(10, 1, 10, 11);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(10), 'KebabCase');
        expect(editor.selections, [const Selection(10, 1, 10, 10)]);

        editor.selection = const Selection(9, 1, 10, 11);
        LinesCommands.toPascalCase.execute(editor);
        expect(
          model.getValueInRange(const Selection(9, 1, 10, 11)),
          'ParseHTML4String\nKebabCase',
        );
        expect(editor.selections, [const Selection(9, 1, 10, 10)]);

        editor.selection = const Selection(11, 1, 11, 8);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(11), 'FooBar');
        expect(editor.selections, [const Selection(11, 1, 11, 7)]);

        editor.selection = const Selection(12, 1, 12, 10);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(12), 'FooBarA');
        expect(editor.selections, [const Selection(12, 1, 12, 8)]);

        editor.selection = const Selection(13, 1, 13, 17);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(13), 'XmlHttpReQUEsT');
        expect(editor.selections, [const Selection(13, 1, 13, 15)]);

        editor.selection = const Selection(14, 1, 14, 6);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(14), 'École');
        expect(editor.selections, [const Selection(14, 1, 14, 6)]);

        editor.selection = const Selection(15, 1, 15, 11);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(15), 'ΩmegaCase');
        expect(editor.selections, [const Selection(15, 1, 15, 10)]);

        editor.selection = const Selection(16, 1, 16, 9);
        LinesCommands.toPascalCase.execute(editor);
        expect(model.getLineContent(16), 'ДомТест');
        expect(editor.selections, [const Selection(16, 1, 16, 8)]);
      },
    );
  });

  group('DeleteAllRightAction', () {
    test('should be noop on empty', () {
      withTestCodeEditor([''].join('\n'), (editor) {
        final model = editor.model;

        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['']);
        expect(editor.selections, [const Selection(1, 1, 1, 1)]);

        editor.selection = const Selection(1, 1, 1, 1);
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['']);
        expect(editor.selections, [const Selection(1, 1, 1, 1)]);

        editor.selections = [
          const Selection(1, 1, 1, 1),
          const Selection(1, 1, 1, 1),
          const Selection(1, 1, 1, 1),
        ];
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['']);
        expect(editor.selections, [const Selection(1, 1, 1, 1)]);
      });
    });

    test('should delete selected range', () {
      withTestCodeEditor(['hello', 'world'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 2, 1, 5);
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['ho', 'world']);
        expect(editor.selections, [const Selection(1, 2, 1, 2)]);

        editor.selection = const Selection(1, 1, 2, 4);
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['ld']);
        expect(editor.selections, [const Selection(1, 1, 1, 1)]);

        editor.selection = const Selection(1, 1, 1, 3);
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['']);
        expect(editor.selections, [const Selection(1, 1, 1, 1)]);
      });
    });

    test('should delete to the right of the cursor', () {
      withTestCodeEditor(['hello', 'world'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 3, 1, 3);
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['he', 'world']);
        expect(editor.selections, [const Selection(1, 3, 1, 3)]);

        editor.selection = const Selection(2, 1, 2, 1);
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['he', '']);
        expect(editor.selections, [const Selection(2, 1, 2, 1)]);
      });
    });

    test('should join two lines, if at the end of the line', () {
      withTestCodeEditor(['hello', 'world'].join('\n'), (editor) {
        final model = editor.model;

        editor.selection = const Selection(1, 6, 1, 6);
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['helloworld']);
        expect(editor.selections, [const Selection(1, 6, 1, 6)]);

        editor.selection = const Selection(1, 6, 1, 6);
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['hello']);
        expect(editor.selections, [const Selection(1, 6, 1, 6)]);

        editor.selection = const Selection(1, 6, 1, 6);
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['hello']);
        expect(editor.selections, [const Selection(1, 6, 1, 6)]);
      });
    });

    test('should work with multiple cursors', () {
      withTestCodeEditor(['hello', 'there', 'world'].join('\n'), (editor) {
        final model = editor.model;

        editor.selections = [
          const Selection(1, 3, 1, 3),
          const Selection(1, 6, 1, 6),
          const Selection(3, 4, 3, 4),
        ];
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['hethere', 'wor']);
        expect(editor.selections, [
          const Selection(1, 3, 1, 3),
          const Selection(2, 4, 2, 4),
        ]);

        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['he', 'wor']);
        expect(editor.selections, [
          const Selection(1, 3, 1, 3),
          const Selection(2, 4, 2, 4),
        ]);

        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['hewor']);
        expect(editor.selections, [
          const Selection(1, 3, 1, 3),
          const Selection(1, 6, 1, 6),
        ]);

        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['he']);
        expect(editor.selections, [const Selection(1, 3, 1, 3)]);

        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['he']);
        expect(editor.selections, [const Selection(1, 3, 1, 3)]);
      });
    });

    test('should work with undo/redo', () {
      withTestCodeEditor(['hello', 'there', 'world'].join('\n'), (editor) {
        final model = editor.model;

        editor.selections = [
          const Selection(1, 3, 1, 3),
          const Selection(1, 6, 1, 6),
          const Selection(3, 4, 3, 4),
        ];
        LinesCommands.deleteAllRight.execute(editor);
        expect(model.getLinesContent(), ['hethere', 'wor']);
        expect(editor.selections, [
          const Selection(1, 3, 1, 3),
          const Selection(2, 4, 2, 4),
        ]);

        editor.model.undo();
        expect(editor.selections, [
          const Selection(1, 3, 1, 3),
          const Selection(1, 6, 1, 6),
          const Selection(3, 4, 3, 4),
        ]);
        editor.model.redo();
        expect(editor.selections, [
          const Selection(1, 3, 1, 3),
          const Selection(2, 4, 2, 4),
        ]);
      });
    });
  });

  test('InsertLineBeforeAction', () {
    void testInsertLineBefore(
      int lineNumber,
      int column,
      void Function(TextModel model, TestViewModel viewModel) callback,
    ) {
      const lines = ['First line', 'Second line', 'Third line'];
      withTestCodeEditor(lines.join('\n'), (editor) {
        editor.position = Position(lineNumber, column);

        LinesCommands.insertLineBefore.execute(editor);
        callback(editor.model, editor.viewModel);
      });
    }

    testInsertLineBefore(1, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(1, 1, 1, 1));
      expect(model.getLineContent(1), '');
      expect(model.getLineContent(2), 'First line');
      expect(model.getLineContent(3), 'Second line');
      expect(model.getLineContent(4), 'Third line');
    });

    testInsertLineBefore(2, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(2, 1, 2, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), '');
      expect(model.getLineContent(3), 'Second line');
      expect(model.getLineContent(4), 'Third line');
    });

    testInsertLineBefore(3, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(3, 1, 3, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), 'Second line');
      expect(model.getLineContent(3), '');
      expect(model.getLineContent(4), 'Third line');
    });
  });

  test('InsertLineAfterAction', () {
    void testInsertLineAfter(
      int lineNumber,
      int column,
      void Function(TextModel model, TestViewModel viewModel) callback,
    ) {
      const lines = ['First line', 'Second line', 'Third line'];
      withTestCodeEditor(lines.join('\n'), (editor) {
        editor.position = Position(lineNumber, column);

        LinesCommands.insertLineAfter.execute(editor);
        callback(editor.model, editor.viewModel);
      });
    }

    testInsertLineAfter(1, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(2, 1, 2, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), '');
      expect(model.getLineContent(3), 'Second line');
      expect(model.getLineContent(4), 'Third line');
    });

    testInsertLineAfter(2, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(3, 1, 3, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), 'Second line');
      expect(model.getLineContent(3), '');
      expect(model.getLineContent(4), 'Third line');
    });

    testInsertLineAfter(3, 3, (model, viewModel) {
      expect(viewModel.selections.first, const Selection(4, 1, 4, 1));
      expect(model.getLineContent(1), 'First line');
      expect(model.getLineContent(2), 'Second line');
      expect(model.getLineContent(3), 'Third line');
      expect(model.getLineContent(4), '');
    });
  });

  test('Bug 18276:[editor] Indentation broken when selection is empty', () {
    withTestCodeEditor('function baz() {', (editor) {
      editor.model.updateOptions(insertSpaces: false);
      final model = editor.model;
      editor.position = const Position(1, 2);

      LinesCommands.indentLines.execute(editor);
      expect(model.getLineContent(1), '\tfunction baz() {');
      expect(editor.selection, const Selection(1, 3, 1, 3));

      CoreEditingCommands.tab.execute(editor);
      expect(model.getLineContent(1), '\tf\tunction baz() {');
    });
  });

  test('issue #80736: Indenting while the cursor is at the start of a line of text causes the added spaces or tab to be selected', () {
    withTestCodeEditor('Some text', (editor) {
      editor.model.updateOptions(insertSpaces: false);
      final model = editor.model;
      editor.position = const Position(1, 1);

      LinesCommands.indentLines.execute(editor);
      expect(model.getLineContent(1), '\tSome text');
      expect(editor.selection, const Selection(1, 2, 1, 2));
    });
  });

  test('Indenting on empty line should move cursor', () {
    withTestCodeEditor('', options: EditorOptions(useTabStops: false), (
      editor,
    ) {
      final model = editor.model;
      editor.position = const Position(1, 1);

      LinesCommands.indentLines.execute(editor);
      expect(model.getLineContent(1), '    ');
      expect(editor.selection, const Selection(1, 5, 1, 5));
    });
  });

  test('issue #62112: Delete line does not work properly when multiple cursors are on line', () {
    const lines = ['a', 'foo boo', 'too', 'c'];
    withTestCodeEditor(lines.join('\n'), (editor) {
      editor.selections = [
        const Selection(2, 4, 2, 4),
        const Selection(2, 8, 2, 8),
        const Selection(3, 4, 3, 4),
      ];
      LinesCommands.deleteLines.execute(editor);

      expect(editor.value, 'a\nc');
    });
  });

  void testDeleteLinesCommand(
    List<String> initialText,
    List<Selection> initialSelections,
    List<String> resultingText,
    List<Selection> resultingSelections,
  ) {
    withTestCodeEditor(initialText.join('\n'), (editor) {
      editor.selections = initialSelections;
      LinesCommands.deleteLines.execute(editor);

      expect(editor.value, resultingText.join('\n'));
      expect(editor.selections, resultingSelections);
    });
  }

  test('empty selection in middle of lines', () {
    testDeleteLinesCommand(
      ['first', 'second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(2, 3, 2, 3)],
      ['first', 'third line', 'fourth line', 'fifth'],
      [const Selection(2, 3, 2, 3)],
    );
  });

  test('empty selection at top of lines', () {
    testDeleteLinesCommand(
      ['first', 'second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(1, 5, 1, 5)],
      ['second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(1, 5, 1, 5)],
    );
  });

  test('empty selection at end of lines', () {
    testDeleteLinesCommand(
      ['first', 'second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(5, 2, 5, 2)],
      ['first', 'second line', 'third line', 'fourth line'],
      [const Selection(4, 2, 4, 2)],
    );
  });

  test('with selection in middle of lines', () {
    testDeleteLinesCommand(
      ['first', 'second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(3, 3, 2, 2)],
      ['first', 'fourth line', 'fifth'],
      [const Selection(2, 2, 2, 2)],
    );
  });

  test('with selection at top of lines', () {
    testDeleteLinesCommand(
      ['first', 'second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(1, 4, 1, 5)],
      ['second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(1, 5, 1, 5)],
    );
  });

  test('with selection at end of lines', () {
    testDeleteLinesCommand(
      ['first', 'second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(5, 1, 5, 2)],
      ['first', 'second line', 'third line', 'fourth line'],
      [const Selection(4, 2, 4, 2)],
    );
  });

  test('with full line selection in middle of lines', () {
    testDeleteLinesCommand(
      ['first', 'second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(4, 1, 2, 1)],
      ['first', 'fourth line', 'fifth'],
      [const Selection(2, 1, 2, 1)],
    );
  });

  test('with full line selection at top of lines', () {
    testDeleteLinesCommand(
      ['first', 'second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(2, 1, 1, 5)],
      ['second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(1, 5, 1, 5)],
    );
  });

  test('with full line selection at end of lines', () {
    testDeleteLinesCommand(
      ['first', 'second line', 'third line', 'fourth line', 'fifth'],
      [const Selection(4, 1, 5, 2)],
      ['first', 'second line', 'third line'],
      [const Selection(3, 2, 3, 2)],
    );
  });

  test('multicursor 1', () {
    testDeleteLinesCommand(
      [
        'class P {',
        '',
        '    getA() {',
        '        if (true) {',
        '            return "a";',
        '        }',
        '    }',
        '',
        '    getB() {',
        '        if (true) {',
        '            return "b";',
        '        }',
        '    }',
        '',
        '    getC() {',
        '        if (true) {',
        '            return "c";',
        '        }',
        '    }',
        '}',
      ],
      [
        const Selection(4, 1, 5, 1),
        const Selection(10, 1, 11, 1),
        const Selection(16, 1, 17, 1),
      ],
      [
        'class P {',
        '',
        '    getA() {',
        '            return "a";',
        '        }',
        '    }',
        '',
        '    getB() {',
        '            return "b";',
        '        }',
        '    }',
        '',
        '    getC() {',
        '            return "c";',
        '        }',
        '    }',
        '}',
      ],
      [
        const Selection(4, 1, 4, 1),
        const Selection(9, 1, 9, 1),
        const Selection(14, 1, 14, 1),
      ],
    );
  });
}
