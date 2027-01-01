// Upstream: src/vs/editor/contrib/multicursor/test/browser/multicursor.test.ts
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';

/// An editor on a text that has the focus, and what upstream's tests do with it.
class _Test(
  List<String> lines, {
  SelectedTextMatchMode? mode,
  bool hasTextFocus = true,
}) {
  final CodeEditor editor = createWholeEditor(
    lines.join('\n'),
    options: EditorOptions(selectedTextMatchMode: mode),
  );
  late final FindController find = FindController.of(editor)!;

  FindReplaceState get state => find.state;

  this {
    isInText = hasTextFocus;
  }

  set isInText(bool value) => editor.viewModel.hasFocus = value;

  /// What a user does, where upstream's tests only change `isRevealed`.
  void openBox() {
    find.start();
    find.box!.onDidHighlightOptions.listen((_) => _highlights++);
  }

  int _highlights = 0;

  /// How often the box has shown how it looks for matches. While it is closed a hint does
  /// that, which stays for a while.
  int get highlightCount =>
      _highlights +
      editor.overlayWidgets.all
          .where((widget) => widget.content is FindOptionsHint)
          .length;

  void run(EditorCommand<Object?> command) => command.executeJson(editor);

  /// Each as the line and the column of its start and of its end.
  List<(int, int, int, int)> get selections => [
    for (final Selection(
          :startLineNumber,
          :startColumn,
          :endLineNumber,
          :endColumn,
        )
        in editor.selections)
      (startLineNumber, startColumn, endLineNumber, endColumn),
  ];

  /// The other places with what is selected, in the order of the text.
  List<(int, int, int, int)> get highlights {
    final ranges = [
      for (final ModelDecoration(:range, :options)
          in editor.text.getAllDecorations())
        if (options.className == 'selectionHighlight') range,
    ]..sort(Range.compareRangesUsingStarts);
    return [
      for (final Range(
            :startLineNumber,
            :startColumn,
            :endLineNumber,
            :endColumn,
          )
          in ranges)
        (startLineNumber, startColumn, endLineNumber, endColumn),
    ];
  }

  List<bool> get findOptions => [
    state.matchCase,
    state.wholeWord,
    state.isRegex,
  ];
}

const _kAddNext = MultiCursorCommands.addNextMatch;
const _kAddPrevious = MultiCursorCommands.addPreviousMatch;
const _kMoveToNext = MultiCursorCommands.moveToNextMatch;
const _kMoveToPrevious = MultiCursorCommands.moveToPreviousMatch;
const _kSelectAll = MultiCursorCommands.selectAllMatches;

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  group('Multicursor', () {
    test('issue #26393: Multiple cursors + Word wrap', () {
      final editor = createWholeEditor(
        ['a' * 20, 'a' * 20].join('\n'),
        options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 10),
      );
      List<int> viewLines() => [
        for (final state in editor.viewModel.cursorStates)
          state.viewState.position.lineNumber,
      ];
      AddCursorCommands.insertCursorBelow.executeJson(editor);
      expect(viewLines(), [1, 3]);

      editor.position = const Position(4, 1);
      AddCursorCommands.insertCursorAbove.executeJson(editor);
      expect(viewLines(), [4, 2]);
    });

    test('issue #2205: Multi-cursor pastes in reverse order', () {
      final editor = createWholeEditor('abc\ndef')
        ..selection = const Selection(2, 1, 2, 1);
      AddCursorCommands.insertCursorAbove.executeJson(editor);
      expect(editor.selections, hasLength(2));

      editor.paste('1\n2', pasteOnNewLine: false, multicursorText: ['1', '2']);
      expect(editor.text.getLineContent(1), '1abc');
      expect(editor.text.getLineContent(2), '2def');
    });

    test('issue #1336: Insert cursor below on last line adds a cursor to the end of the current line', () {
      final editor = createWholeEditor('abc');
      AddCursorCommands.insertCursorBelow.executeJson(editor);
      expect(editor.selections, hasLength(1));
    });
  });

  group('Multicursor selection', () {
    test(
      'issue #8817: Cursor position changes when you cancel multicursor',
      () {
        final it = _Test([
          'var x = (3 * 5)',
          'var y = (3 * 5)',
          'var z = (3 * 5)',
        ])..editor.selection = const Selection(2, 9, 2, 16);
        it.run(_kSelectAll);
        expect(it.selections, [(2, 9, 2, 16), (1, 9, 1, 16), (3, 9, 3, 16)]);

        it.editor.services.commands.execute(
          'removeSecondaryCursors',
          it.editor,
        );
        expect(it.selections, [(2, 9, 2, 16)]);
      },
    );

    test('issue #5400: "Select All Occurrences of Find Match" does not select all if find uses regex', () {
      final it = _Test([
        'something',
        'someething',
        'someeething',
        'nothing',
      ], hasTextFocus: false);
      it.state.change(
        searchString: 'some+thing',
        isRegex: true,
        moveCursor: false,
      );
      it
        ..openBox()
        ..run(_kSelectAll);
      expect(it.selections, [(1, 1, 1, 10), (2, 1, 2, 11), (3, 1, 3, 12)]);
      expect(it.state.searchString, 'some+thing');
    });

    const lines = ['', 'qwe', 'rty', '', 'qwe', '', 'rty', 'qwe', 'rty'];

    test('AddSelectionToNextFindMatchAction can work with multiline', () {
      final it = _Test(lines)..editor.selection = const Selection(2, 1, 3, 4);
      it.run(_kAddNext);
      expect(it.selections, [(2, 1, 3, 4), (8, 1, 9, 4)]);

      it.editor.services.commands.execute('removeSecondaryCursors', it.editor);
      expect(it.selections, [(2, 1, 3, 4)]);
    });

    test('issue #6661: AddSelectionToNextFindMatchAction can work with touching ranges', () {
      final it = _Test(['abcabc', 'abc', 'abcabc'])
        ..editor.selection = const Selection(1, 1, 1, 4)
        ..run(_kAddNext);
      expect(it.selections, [(1, 1, 1, 4), (1, 4, 1, 7)]);

      it
        ..run(_kAddNext)
        ..run(_kAddNext)
        ..run(_kAddNext);
      expect(it.selections, [
        (1, 1, 1, 4),
        (1, 4, 1, 7),
        (2, 1, 2, 4),
        (3, 1, 3, 4),
        (3, 4, 3, 7),
      ]);

      it.editor.type('z');
      expect(it.selections, [
        (1, 2, 1, 2),
        (1, 3, 1, 3),
        (2, 2, 2, 2),
        (3, 2, 3, 2),
        (3, 3, 3, 3),
      ]);
      expect(it.editor.text.getValue(), 'zz\nz\nzz');
    });

    test('issue #23541: Multiline Ctrl+D does not work in CRLF files', () {
      final it = _Test(lines)..editor.text.setEol(.crlf);
      it
        ..editor.selection = const Selection(2, 1, 3, 4)
        ..run(_kAddNext);
      expect(it.selections, [(2, 1, 3, 4), (8, 1, 9, 4)]);

      it.editor.services.commands.execute('removeSecondaryCursors', it.editor);
      expect(it.selections, [(2, 1, 3, 4)]);
    });

    /// Adds the next match again and again, and says what is selected each time.
    void expectSteps(
      List<String> lines,
      List<Selection> start,
      List<List<(int, int, int, int)>> expected,
    ) {
      final it = _Test(lines)..editor.selections = start;
      for (final selections in expected) {
        it.run(_kAddNext);
        expect(it.selections, selections);
      }
    }

    const abc = ['abc pizza', 'abc house', 'abc bar'];
    const first = (1, 1, 1, 4);
    const second = (2, 1, 2, 4);
    const third = (3, 1, 3, 4);

    test('AddSelectionToNextFindMatchAction starting with single collapsed selection', () {
      expectSteps(
        abc,
        const [Selection(1, 2, 1, 2)],
        [
          [first],
          [first, second],
          [first, second, third],
          [first, second, third],
        ],
      );
    });

    test('AddSelectionToNextFindMatchAction starting with two selections, one being collapsed 1)', () {
      expectSteps(
        abc,
        const [Selection(1, 1, 1, 4), Selection(2, 2, 2, 2)],
        [
          [first, second],
          [first, second, third],
          [first, second, third],
        ],
      );
    });

    test('AddSelectionToNextFindMatchAction starting with two selections, one being collapsed 2)', () {
      expectSteps(
        abc,
        const [Selection(1, 2, 1, 2), Selection(2, 1, 2, 4)],
        [
          [first, second],
          [first, second, third],
          [first, second, third],
        ],
      );
    });

    test('AddSelectionToNextFindMatchAction starting with all collapsed selections', () {
      expectSteps(
        abc,
        const [
          Selection(1, 2, 1, 2),
          Selection(2, 2, 2, 2),
          Selection(3, 1, 3, 1),
        ],
        [
          [first, second, third],
          [first, second, third],
        ],
      );
    });

    test('AddSelectionToNextFindMatchAction starting with all collapsed selections on different words', () {
      const words = [(1, 5, 1, 10), (2, 5, 2, 10), (3, 5, 3, 8)];
      expectSteps(
        abc,
        const [
          Selection(1, 6, 1, 6),
          Selection(2, 6, 2, 6),
          Selection(3, 6, 3, 6),
        ],
        [words, words],
      );
    });

    test(
      'issue #20651: AddSelectionToNextFindMatchAction case insensitive',
      () {
        final all = [for (var line = 1; line <= 5; line++) (line, 1, line, 5)];
        expectSteps(
          ['test', 'testte', 'Test', 'testte', 'test'],
          const [Selection(1, 1, 1, 5)],
          [
            for (final count in [2, 3, 4, 5, 5]) all.take(count).toList(),
          ],
        );
      },
    );

    group('Selected text occurrence matching', () {
      const text = ['foo', 'FOObar', 'foobar', 'FOO', 'foo'];
      List<(int, int, int, int)> at(List<int> lines) => [
        for (final line in lines) (line, 1, line, 4),
      ];

      test('defaults to Find and reports live option changes', () {
        final CodeEditor editor = _Test(text).editor;
        final values = [editor.getOption(.selectedTextMatchMode)];
        final changes = <bool>[];
        editor.onDidChangeOptions.listen(
          (event) => changes.add(event.hasChanged(.selectedTextMatchMode)),
        );
        for (final mode in const <SelectedTextMatchMode>[
          .caseSensitive,
          .caseInsensitive,
        ]) {
          editor.updateOptions(EditorOptions(selectedTextMatchMode: mode));
          values.add(editor.getOption(.selectedTextMatchMode));
        }
        expect(values, const <SelectedTextMatchMode>[
          .findOptions,
          .caseSensitive,
          .caseInsensitive,
        ]);
        expect(changes, [true, true]);
      });

      test('default selected-text matching uses Find match case and whole word options', () {
        for (final (matchCase, wholeWord, line) in [
          (false, false, 2),
          (false, true, 4),
          (true, false, 3),
          (true, true, 5),
        ]) {
          final it = _Test(text);
          it.state.change(
            matchCase: matchCase,
            wholeWord: wholeWord,
            moveCursor: false,
          );
          it
            ..editor.selection = const Selection(1, 1, 1, 4)
            ..run(_kAddNext);
          expect(it.selections, at([1, line]));
        }
      });

      // The lines that are selected after the command, first without and then with a
      // difference between the cases.
      for (final (command, start, insensitive, sensitive, fromWord) in [
        (_kAddNext, 1, [1, 2], [1, 3], [1, 5]),
        (_kAddPrevious, 5, [5, 4], [5, 3], [5, 1]),
        (_kMoveToNext, 1, [2], [3], [5]),
        (_kMoveToPrevious, 5, [4], [3], [1]),
        (_kSelectAll, 1, [1, 2, 3, 4, 5], [1, 3, 5], [1, 5]),
      ]) {
        for (final (mode, matchCase, expected) in [
          (SelectedTextMatchMode.caseInsensitive, false, insensitive),
          (SelectedTextMatchMode.caseSensitive, true, sensitive),
        ]) {
          for (final isRevealed in [false, true]) {
            test(
              '${command.id}: selected text, match case $matchCase, Find visible $isRevealed',
              () {
                final it = _Test(text, mode: mode);
                it.state.change(
                  searchString: 'FOO.*',
                  matchCase: !matchCase,
                  wholeWord: true,
                  isRegex: true,
                  moveCursor: false,
                );
                if (isRevealed) it.openBox();
                it
                  ..editor.selection = Selection(start, 1, start, 4)
                  ..run(command);
                expect(it.selections, at(expected));
                expect(it.findOptions, [!matchCase, true, true]);
              },
            );
          }

          test(
            '${command.id}: empty selection always starts whole-word and case-sensitive, ${mode.name} setting',
            () {
              final it = _Test(text, mode: mode);
              it.state.change(
                matchCase: false,
                wholeWord: false,
                isRegex: true,
                moveCursor: false,
              );
              it
                ..editor.selection = Selection(start, 2, start, 2)
                ..run(command)
                ..run(command);
              expect(it.selections, at(fromWord));
              expect(it.findOptions, [true, true, false]);
            },
          );
        }
      }

      test('issue #18239: replacing selected prefixes preserves differently cased identifiers', () {
        final it = _Test([
          'accountQryConn *grpc.ClientConn',
          'accountQryClient proto.AccountQueryClient',
        ], mode: .caseSensitive);
        it.state.change(matchCase: false, wholeWord: true, moveCursor: false);
        it
          ..editor.selection = const Selection(1, 1, 1, 8)
          ..run(_kAddNext)
          ..editor.type('voucher');
        expect(
          it.editor.text.getValue(),
          'voucherQryConn *grpc.ClientConn\n'
          'voucherQryClient proto.AccountQueryClient',
        );
      });

      test('select all replaces only selected-text occurrences while regex Find is visible', () {
        final it = _Test(text, mode: .caseSensitive);
        it.state.change(
          searchString: 'FOO.*',
          matchCase: false,
          wholeWord: true,
          isRegex: true,
          moveCursor: false,
        );
        it
          ..openBox()
          ..editor.selection = const Selection(1, 1, 1, 4)
          ..run(_kSelectAll)
          ..editor.type('baz');
        expect(it.editor.text.getValue(), 'baz\nFOObar\nbazbar\nFOO\nbaz');
      });

      test('changing Find options ends caret-started sessions before applying the selected-text matching setting', () {
        for (final (mode, line) in const [
          (SelectedTextMatchMode.caseSensitive, 3),
          (SelectedTextMatchMode.caseInsensitive, 2),
        ]) {
          final it = _Test(text, mode: mode)
            ..editor.selection = const Selection(1, 2, 1, 2)
            ..run(_kAddNext);
          it.state
            ..change(matchCase: true, wholeWord: true, moveCursor: false)
            ..change(matchCase: false, wholeWord: false, moveCursor: false);
          it.run(_kAddNext);
          expect(it.selections, at([1, line]));
        }
      });

      test('mixed-case initial selections are compared using the selection setting, not Find', () {
        final it = _Test(['foo', 'FOO', 'fooBar'], mode: .caseInsensitive);
        it.state.change(matchCase: true, moveCursor: false);
        it
          ..editor.selections = const [
            Selection(1, 1, 1, 4),
            Selection(2, 1, 2, 4),
          ]
          ..run(_kAddNext);
        expect(it.selections, at([1, 2, 3]));
      });

      test('Find-focused mixed-case initial selections respect Find match case false', () {
        final it = _Test(
          ['foo', 'FOO', 'fooBar'],
          hasTextFocus: false,
          mode: .caseSensitive,
        );
        it.state.change(
          searchString: 'foo',
          matchCase: false,
          moveCursor: false,
        );
        it
          ..openBox()
          ..editor.selections = const [
            Selection(1, 1, 1, 4),
            Selection(2, 1, 2, 4),
          ]
          ..run(_kAddNext);
        expect(it.selections, at([1, 2, 3]));
      });

      test('Find-focused mixed-case initial selections respect Find match case true', () {
        final it = _Test(
          ['foo', 'FOO', 'fooBar'],
          hasTextFocus: false,
          mode: .caseInsensitive,
        );
        it.state.change(
          searchString: 'foo',
          matchCase: true,
          moveCursor: false,
        );
        it
          ..openBox()
          ..editor.selections = const [
            Selection(1, 1, 1, 4),
            Selection(2, 1, 2, 4),
          ]
          ..run(_kAddNext);
        expect(it.selections, at([1, 2]));
      });

      test('switching focus transfers matching rules between selection and Find sessions', () {
        final it = _Test([
          'foo',
          'FOO',
          'fooqux',
          'foobar',
          'bar',
          'BAR',
          'barista',
        ], mode: .caseSensitive);
        it
          ..editor.selection = const Selection(1, 1, 1, 4)
          ..run(_kMoveToNext);
        expect(it.selections, at([3]));

        it.state.change(
          searchString: 'bar',
          matchCase: false,
          wholeWord: true,
          moveCursor: false,
        );
        it
          ..openBox()
          ..isInText = false
          ..run(_kMoveToNext);
        expect(it.selections, at([5]));

        it
          ..isInText = true
          ..run(_kMoveToNext);
        expect(it.selections, at([7]));
      });

      test(
        'the default Find session survives returning focus to the editor',
        () {
          final it = _Test(['foo', 'bar', 'bar'], hasTextFocus: false)
            ..editor.selection = const Selection(1, 1, 1, 4);
          it.state.change(searchString: 'bar', moveCursor: false);
          it
            ..openBox()
            ..run(_kAddNext)
            ..isInText = true
            ..run(_kAddNext);
          expect(it.selections, at([1, 2, 3]));
        },
      );

      test(
        'a selection session does not survive replacing the editor model',
        () {
          final it = _Test(text)
            ..editor.selection = const Selection(1, 1, 1, 4)
            ..run(_kAddNext);
          final other = it.editor.services.createText('bar\nBAR\nbarista');
          addTearDown(other.dispose);
          it.editor
            ..setText(other)
            ..selection = const Selection(1, 1, 1, 4)
            ..updateOptions(
              EditorOptions(selectedTextMatchMode: .caseSensitive),
            );
          it.run(_kAddNext);
          expect(it.selections, at([1, 3]));
        },
      );

      void expectCrlf(
        List<(int, int, int, int)> expected, {
        required bool matchCase,
      }) {
        final it = _Test([
          'foo.',
          'bar',
          'FOO.',
          'BAR',
          'xfoo.',
          'bar',
        ], mode: matchCase ? .caseSensitive : .caseInsensitive);
        it.editor.text.setEol(.crlf);
        it.state.change(
          searchString: 'unrelated.*',
          matchCase: !matchCase,
          wholeWord: true,
          isRegex: true,
          moveCursor: false,
        );
        it
          ..openBox()
          ..editor.selection = const Selection(1, 1, 2, 4)
          ..run(_kSelectAll);
        expect(it.selections, expected);
      }

      test('multiline CRLF selections match literal substrings with match case false', () {
        expectCrlf([
          (1, 1, 2, 4),
          (3, 1, 4, 4),
          (5, 2, 6, 4),
        ], matchCase: false);
      });

      test('multiline CRLF selections match literal substrings with match case true', () {
        expectCrlf([(1, 1, 2, 4), (5, 2, 6, 4)], matchCase: true);
      });

      for (final (command, start, expected) in [
        (_kAddNext, 1, [1, 2]),
        (_kAddPrevious, 5, [5, 3]),
        (_kSelectAll, 1, [2, 3]),
      ]) {
        test(
          '${command.id}: Find-focused commands retain Find matching rules',
          () {
            final it = _Test(
              ['foo', 'BAR', 'bar', 'barista', 'foo'],
              hasTextFocus: false,
              mode: .caseSensitive,
            )..editor.selection = Selection(start, 1, start, 4);
            it.state.change(
              searchString: 'bar',
              matchCase: false,
              wholeWord: true,
              moveCursor: false,
            );
            it.openBox();
            it.editor
              ..updateOptions(
                EditorOptions(selectedTextMatchMode: .caseInsensitive),
              )
              ..updateOptions(
                EditorOptions(selectedTextMatchMode: .caseSensitive),
              );
            it.run(command);
            expect(it.selections, at(expected));
          },
        );
      }

      test('Find-focused regex select all follows Find options in both independent matching modes', () {
        for (final (mode, matchCase, expected) in [
          (SelectedTextMatchMode.caseSensitive, false, [1, 4, 5]),
          (SelectedTextMatchMode.caseInsensitive, true, [1, 5]),
        ]) {
          final it = _Test(text, hasTextFocus: false, mode: mode);
          it.state.change(
            searchString: r'^foo$',
            matchCase: matchCase,
            isRegex: true,
            moveCursor: false,
          );
          it
            ..openBox()
            ..editor.selection = const Selection(1, 1, 1, 4)
            ..run(_kSelectAll);
          expect(it.selections, at(expected));
        }
      });

      void expectFeedback(
        EditorCommand<void> command,
        int start,
        List<int> expected, {
        required bool hasTextFocus,
      }) {
        final it = _Test(
          text,
          hasTextFocus: hasTextFocus,
          mode: .caseInsensitive,
        );
        it.state.change(
          searchString: 'foo',
          matchCase: true,
          wholeWord: true,
          isRegex: true,
          moveCursor: false,
        );
        if (!hasTextFocus) it.openBox();
        it
          ..editor.selection = Selection(start, 1, start, 4)
          ..run(command);
        expect(it.selections, at(expected));
        expect(it.findOptions, [true, true, true]);
        expect(it.highlightCount, hasTextFocus ? 0 : 1);
      }

      test('add next occurrence does not highlight unrelated Find options', () {
        expectFeedback(_kAddNext, 1, [1, 2], hasTextFocus: true);
      });

      test(
        'add previous occurrence does not highlight unrelated Find options',
        () {
          expectFeedback(_kAddPrevious, 5, [5, 4], hasTextFocus: true);
        },
      );

      test(
        'select all occurrences does not highlight unrelated Find options',
        () {
          expectFeedback(_kSelectAll, 1, [1, 2, 3, 4, 5], hasTextFocus: true);
        },
      );

      test(
        'Find-focused occurrence selection still highlights Find options',
        () {
          expectFeedback(_kAddNext, 1, [1, 5], hasTextFocus: false);
        },
      );
    });

    group('Selected text occurrence matching highlights', () {
      const text = ['foo', 'FOO', 'fooBar', 'FOOBar'];
      List<(int, int, int, int)> at(List<int> lines) => [
        for (final line in lines) (line, 1, line, 4),
      ];

      void expectHighlights(SelectedTextMatchMode mode, List<int> lines) {
        final it = _Test(text, mode: mode);
        it.state.change(
          searchString: 'f.*',
          matchCase: mode != .caseSensitive,
          wholeWord: true,
          isRegex: true,
          moveCursor: false,
        );
        it
          ..openBox()
          ..editor.selection = const Selection(1, 1, 1, 4);
        expect(it.highlights, at(lines));
      }

      void expectNoDuplicates(
        SelectedTextMatchMode mode,
        List<int> linesWithOtherCase,
      ) {
        final it = _Test(text, mode: mode)
          ..editor.selection = const Selection(1, 1, 1, 4);
        final matchCase = mode == .caseSensitive;
        it.state.change(
          searchString: 'foo',
          matchCase: matchCase,
          wholeWord: false,
          moveCursor: false,
        );
        it.openBox();
        expect(it.highlights, isEmpty);
        it.state.change(matchCase: !matchCase, moveCursor: false);
        expect(it.highlights, at(linesWithOtherCase));
      }

      test(
        'selection highlighting uses match case false, editor focused true',
        () {
          expectHighlights(.caseInsensitive, [2, 3, 4]);
        },
      );

      test('only suppress duplicate Find highlights with the same matching rules, match case false', () {
        expectNoDuplicates(.caseInsensitive, [2, 3, 4]);
      });

      test(
        'selection highlighting uses match case true, editor focused true',
        () {
          expectHighlights(.caseSensitive, [3]);
        },
      );

      test('only suppress duplicate Find highlights with the same matching rules, match case true', () {
        expectNoDuplicates(.caseSensitive, [3]);
      });

      test('selection highlighting refreshes on case-only configuration changes without cursor movement', () {
        final it = _Test(text)..editor.selection = const Selection(1, 1, 1, 4);
        expect(it.highlights, at([2, 3, 4]));
        it.editor.updateOptions(
          EditorOptions(selectedTextMatchMode: .caseSensitive),
        );
        expect(it.highlights, at([3]));
        it.editor.updateOptions(
          EditorOptions(selectedTextMatchMode: .caseInsensitive),
        );
        expect(it.highlights, at([2, 3, 4]));
      });

      test(
        'Find regex select-all discards an existing selection-driven session',
        () {
          final it = _Test([
            'foo',
            'fooBar',
            'bar',
            'barista',
          ], mode: .caseInsensitive);
          it
            ..editor.selection = const Selection(1, 1, 1, 4)
            ..run(_kAddNext);
          it.state.change(
            searchString: r'bar$',
            isRegex: true,
            matchCase: true,
            moveCursor: false,
          );
          it
            ..openBox()
            ..isInText = false
            ..run(_kSelectAll);
          it.state.change(isRevealed: false, moveCursor: false);
          expect(it.highlights, [(2, 4, 2, 7), (4, 1, 4, 4)]);

          it
            ..isInText = true
            ..run(_kAddNext);
          expect(it.selections, at([3, 4]));
        },
      );
    });

    group('Find state disassociation', () {
      const text = ['app', 'apples', 'whatsapp', 'app', 'App', ' app'];

      test('caret-started sessions temporarily override and restore Find options in every matching mode', () {
        final ends = <String, void Function(_Test it)>{
          'selection': (it) =>
              it.editor.selection = const Selection(2, 1, 2, 4),
          'blur': (it) => it.isInText = false,
          'dispose': (it) => MultiCursorController.of(it.editor)!.dispose(),
          'configuration': (it) => it.editor.updateOptions(
            EditorOptions(
              selectedTextMatchMode:
                  it.editor.getOption(.selectedTextMatchMode) == .findOptions
                  ? .caseInsensitive
                  : .findOptions,
            ),
          ),
        };
        for (final mode in [null, ...SelectedTextMatchMode.values]) {
          for (final MapEntry(key: name, value: end) in ends.entries) {
            final it = _Test(text, mode: mode);
            final state = it.state
              ..change(
                matchCase: false,
                wholeWord: false,
                isRegex: true,
                moveCursor: false,
              );
            List<bool> stored() => [
              state.actualMatchCase,
              state.actualWholeWord,
              state.actualIsRegex,
            ];
            it
              ..editor.selection = const Selection(1, 2, 1, 2)
              ..run(_kAddNext);
            final reason = '$mode $name';
            final before = it.highlightCount;
            it.run(_kAddNext);
            expect(before, 0, reason: reason);
            expect(state.searchString, 'app', reason: reason);
            expect(it.findOptions, [true, true, false], reason: reason);
            expect(stored(), [false, false, true], reason: reason);
            expect(it.selections, [(1, 1, 1, 4), (4, 1, 4, 4)], reason: reason);
            expect(it.highlightCount, 1, reason: reason);

            end(it);
            expect(it.findOptions, [false, false, true], reason: reason);
            expect(stored(), [false, false, true], reason: reason);
          }
        }
      });

      test('changing Find options ends a default caret-started session without reverting user preferences', () {
        final it = _Test(text);
        final state = it.state
          ..change(
            matchCase: false,
            wholeWord: false,
            isRegex: true,
            moveCursor: false,
          );
        it
          ..editor.selection = const Selection(1, 2, 1, 2)
          ..run(_kAddNext);
        state.change(matchCase: false, wholeWord: true, moveCursor: false);
        it
          ..run(_kAddNext)
          ..run(_kAddNext);
        expect(it.selections, [(1, 1, 1, 4), (4, 1, 4, 4), (5, 1, 5, 4)]);
        expect(it.findOptions, [false, true, true]);
        expect(
          [state.actualMatchCase, state.actualWholeWord, state.actualIsRegex],
          [false, true, true],
        );
      });

      test('enters mode', () {
        expectSteps(
          text,
          const [Selection(1, 2, 1, 2)],
          const [
            [(1, 1, 1, 4)],
            [(1, 1, 1, 4), (4, 1, 4, 4)],
            [(1, 1, 1, 4), (4, 1, 4, 4), (6, 2, 6, 5)],
          ],
        );
      });

      test('leaves mode when selection changes', () {
        final it = _Test(text)
          ..editor.selection = const Selection(1, 2, 1, 2)
          ..run(_kAddNext);
        expect(it.selections, [(1, 1, 1, 4)]);
        it.run(_kAddNext);
        expect(it.selections, [(1, 1, 1, 4), (4, 1, 4, 4)]);

        it
          ..editor.selection = const Selection(1, 1, 1, 4)
          ..run(_kAddNext);
        expect(it.selections, [(1, 1, 1, 4), (2, 1, 2, 4)]);
      });

      test('Select Highlights respects mode ', () {
        final it = _Test(text)..editor.selection = const Selection(1, 2, 1, 2);
        for (var i = 0; i < 2; i++) {
          it.run(_kSelectAll);
          expect(it.selections, [(1, 1, 1, 4), (4, 1, 4, 4), (6, 2, 6, 5)]);
        }
      });
    });
  });
}
