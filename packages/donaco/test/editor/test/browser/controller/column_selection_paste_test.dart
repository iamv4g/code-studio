// Upstream: src/vs/editor/test/browser/controller/columnSelectionPaste.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/browser/view/view_controller.dart';
import 'package:donaco/src/editor/common/input_mode.dart';
import 'package:test/test.dart';

import '../test_code_editor.dart';

const _kBlock = 'A\nBC\nD';

extension on TestCodeEditor {
  /// Pastes [text] as a block of columns. With [hasRows] the clipboard also
  /// has its rows.
  void paste([
    String text = _kBlock,
    bool isBlock = true,
    bool hasRows = true,
  ]) => viewModel.paste(
    text,
    multicursorText: hasRows ? text.split(RegExp('\r\n|\r|\n')) : null,
    isBlock: isBlock,
  );

  void expectState((List<String>, List<Selection>) expected) {
    expect(model.getLinesContent(), expected.$1);
    expect(selections, expected.$2);
  }

  /// Expects [pasted], and that undo and redo go from there to [before] and
  /// back.
  void expectUndoAndRedo(
    (List<String>, List<Selection>) before,
    (List<String>, List<Selection>) pasted,
  ) {
    expectState(pasted);
    model.undo();
    expectState(before);
    model.redo();
    expectState(pasted);
  }
}

void _withEditor(
  List<String> text,
  void Function(TestCodeEditor editor) callback, {
  MultiCursorPaste mode = .spread,
  int? multiCursorLimit,
  bool? readOnly,
  int? wrappingColumn,
}) => withTestCodeEditor(
  text.join('\n'),
  options: EditorOptions(
    multiCursorPaste: mode,
    multiCursorLimit: multiCursorLimit,
    readOnly: readOnly,
    wordWrap: wrappingColumn == null ? null : .wordWrapColumn,
    wordWrapColumn: wrappingColumn,
  ),
  callback,
);

void _expectPaste({
  required List<String> text,
  required List<Selection> selections,
  required List<String> expected,
  String pastedText = _kBlock,
  int tabSize = 4,
  bool isBlock = true,
  bool hasRows = true,
  MultiCursorPaste mode = .spread,
  int? multiCursorLimit,
  bool? readOnly,
  int? wrappingColumn,
}) => _withEditor(
  text,
  mode: mode,
  multiCursorLimit: multiCursorLimit,
  readOnly: readOnly,
  wrappingColumn: wrappingColumn,
  (editor) {
    editor.model.updateOptions(tabSize: tabSize);
    editor
      ..selections = selections
      ..paste(pastedText, isBlock, hasRows);
    expect(editor.model.getLinesContent(), expected);
  },
);

void main() {
  test(
    'inserts successive rows from a single cursor',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'left--right'],
      selections: const [Selection(1, 5, 1, 5)],
      expected: const ['leftA --right', 'leftBC--right', 'leftD --right'],
    ),
  );

  test(
    'replaces a single-line selection with the first row',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'left--right'],
      selections: const [Selection(1, 5, 1, 7)],
      expected: const ['leftA right', 'leftBC--right', 'leftD --right'],
    ),
  );

  test(
    'uses the start of a reversed selection',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'left--right'],
      selections: const [Selection(1, 7, 1, 5)],
      expected: const ['leftA right', 'leftBC--right', 'leftD --right'],
    ),
  );

  test(
    'replaces an equal-height continuous selection with the first row',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'left--right'],
      selections: const [Selection(1, 5, 3, 7)],
      expected: const ['leftA right', '    BC', '    D '],
    ),
  );

  test(
    'replaces a reversed equal-height continuous selection',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'left--right'],
      selections: const [Selection(3, 7, 1, 5)],
      expected: const ['leftA right', '    BC', '    D '],
    ),
  );

  test(
    'replaces a full-line selection including its final newline',
    () => _expectPaste(
      text: const ['first', 'second', 'third', 'unselected'],
      selections: const [Selection(1, 1, 4, 1)],
      expected: const ['A unselected', 'BC', 'D '],
    ),
  );

  test(
    'preserves the suffix when a reversed selection ends at column one',
    () => _expectPaste(
      text: const ['left--right', 'second', 'third', 'unselected'],
      selections: const [Selection(4, 1, 1, 5)],
      expected: const ['leftA unselected', '    BC', '    D '],
    ),
  );

  test(
    'replaces a shorter continuous selection with the first row',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'last'],
      selections: const [Selection(1, 5, 2, 7)],
      expected: const ['leftA right', 'lastBC', '    D '],
    ),
  );

  test(
    'replaces a taller continuous selection with the first row',
    () => _expectPaste(
      text: const ['left--right', 'middle', 'middle', 'left--right'],
      selections: const [Selection(1, 5, 4, 7)],
      expected: const ['leftA right', '    BC', '    D '],
    ),
  );

  test(
    'pads short and empty lines to the block column',
    () => _expectPaste(
      text: const ['left--right', 'x', ''],
      selections: const [Selection(1, 5, 1, 5)],
      expected: const ['leftA --right', 'x   BC', '    D '],
    ),
  );

  test(
    'appends missing rows without moving the existing suffix',
    () => _expectPaste(
      text: const ['left--right'],
      selections: const [Selection(1, 5, 1, 5)],
      expected: const ['leftA --right', '    BC', '    D '],
    ),
  );

  test(
    'appends rows when the cursor is at the end of the file',
    () => _expectPaste(
      text: const ['left'],
      selections: const [Selection(1, 5, 1, 5)],
      expected: const ['leftA ', '    BC', '    D '],
    ),
  );

  test(
    'pastes into an empty document',
    () => _expectPaste(
      text: const [''],
      selections: const [Selection(1, 1, 1, 1)],
      expected: const ['A ', 'BC', 'D '],
    ),
  );

  test(
    'preserves empty and trailing copied rows',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'left--right', 'left--right'],
      selections: const [Selection(1, 5, 1, 5)],
      pastedText: 'A\n\nD\n',
      expected: const [
        'leftA--right',
        'left --right',
        'leftD--right',
        'left --right',
      ],
    ),
  );

  test(
    'pads short lines for empty and trailing copied rows',
    () => _expectPaste(
      text: const ['left', 'x', '', 'y'],
      selections: const [Selection(1, 5, 1, 5)],
      pastedText: 'A\n\nD\n',
      expected: const ['leftA', 'x    ', '    D', 'y    '],
    ),
  );

  test(
    'appends empty and trailing copied rows',
    () => _expectPaste(
      text: const ['left'],
      selections: const [Selection(1, 5, 1, 5)],
      pastedText: 'A\n\nD\n',
      expected: const ['leftA', '     ', '    D', '     '],
    ),
  );

  test(
    'aligns using visible columns across tabs and spaces',
    () => _expectPaste(
      text: const ['\tleft', '    left', '  \tleft'],
      selections: const [Selection(1, 2, 1, 2)],
      expected: const ['\tA left', '    BCleft', '  \tD left'],
    ),
  );

  test(
    'pads short lines using the configured tab size',
    () => _expectPaste(
      text: const ['\t--left', '\t', ''],
      selections: const [Selection(1, 4, 1, 4)],
      tabSize: 8,
      expected: const ['\t--A left', '\t  BC', '          D '],
    ),
  );

  test(
    'pads using visible widths of graphemes and full-width characters',
    () => _expectPaste(
      text: const ['left--right', 'e\u0301', '\u4E2D', '\u{1F600}'],
      selections: const [Selection(1, 5, 1, 5)],
      pastedText: 'A\nB\nC\nD',
      expected: const [
        'leftA--right',
        'e\u0301   B',
        '\u4E2D  C',
        '\u{1F600}  D',
      ],
    ),
  );

  test(
    'uses grapheme boundaries and full-width character columns',
    () => _expectPaste(
      text: const ['\u{1F600}left', 'e\u0301xleft', '\u4E2Dleft'],
      selections: const [Selection(1, 3, 1, 3)],
      expected: const ['\u{1F600}A left', 'e\u0301xBCleft', '\u4E2DD left'],
    ),
  );

  test(
    'pads copied rows to the same visible width',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'left--right', 'left--right'],
      selections: const [Selection(1, 5, 1, 5)],
      pastedText: '\tX\n\u4E2D\n\u{1F600}\ne\u0301',
      expected: const [
        'left\tX--right',
        'left\u4E2D   --right',
        'left\u{1F600}   --right',
        'lefte\u0301    --right',
      ],
    ),
  );

  test(
    'uses successive model lines when word wrap is enabled',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'left--right'],
      selections: const [Selection(1, 5, 1, 5)],
      wrappingColumn: 6,
      expected: const ['leftA --right', 'leftBC--right', 'leftD --right'],
    ),
  );

  test(
    'does not create cursors or truncate at the multi-cursor limit',
    () => _expectPaste(
      text: const ['left--right', 'left--right', 'left--right'],
      selections: const [Selection(1, 5, 1, 5)],
      multiCursorLimit: 1,
      expected: const ['leftA --right', 'leftBC--right', 'leftD --right'],
    ),
  );

  test(
    'distributes matching cursors in document order',
    () => _expectPaste(
      text: const ['xx', 'yy', 'zz'],
      selections: const [
        Selection(3, 2, 3, 2),
        Selection(1, 2, 1, 2),
        Selection(2, 2, 2, 2),
      ],
      expected: const ['xAx', 'yBCy', 'zDz'],
    ),
  );

  test(
    'distributes matching non-empty selections',
    () => _expectPaste(
      text: const ['[one]', '[two]', '[three]'],
      selections: const [
        Selection(1, 2, 1, 5),
        Selection(2, 2, 2, 5),
        Selection(3, 2, 3, 7),
      ],
      expected: const ['[A]', '[BC]', '[D]'],
    ),
  );

  test(
    'repeats the whole text when multiple cursor counts differ',
    () => _expectPaste(
      text: const ['xx', 'yy', 'zz'],
      selections: const [Selection(1, 2, 1, 2), Selection(3, 2, 3, 2)],
      expected: const ['xA', 'BC', 'Dx', 'yy', 'zA', 'BC', 'Dz'],
    ),
  );

  test(
    'uses normal replacement for multiple destinations including a multiline selection',
    () => _expectPaste(
      text: const ['xx', 'yy', 'zz', '[one]', '[two]'],
      selections: const [Selection(1, 2, 1, 2), Selection(4, 2, 5, 5)],
      expected: const ['xA', 'BC', 'Dx', 'yy', 'zz', '[A', 'BC', 'D]'],
    ),
  );

  test(
    'retains ordinary trailing-newline handling when spreading to multiple cursors',
    () => _expectPaste(
      text: const ['xx', 'yy'],
      selections: const [Selection(1, 2, 1, 2), Selection(2, 2, 2, 2)],
      pastedText: 'A\nB\n',
      expected: const ['xAx', 'yBy'],
    ),
  );

  test(
    'block mode respects multiCursorPaste full for multiple destinations without row metadata',
    () => _expectPaste(
      text: const ['xx', 'yy', 'zz'],
      selections: const [
        Selection(1, 2, 1, 2),
        Selection(2, 2, 2, 2),
        Selection(3, 2, 3, 2),
      ],
      mode: .full,
      hasRows: false,
      expected: const ['xA', 'BC', 'Dx', 'yA', 'BC', 'Dy', 'zA', 'BC', 'Dz'],
    ),
  );

  test(
    'full mode retains single-cursor multiline pasting',
    () => _expectPaste(
      text: const ['left--right', 'last'],
      selections: const [Selection(1, 5, 1, 5)],
      mode: .full,
      expected: const ['leftA', 'BC', 'D--right', 'last'],
    ),
  );

  test(
    'full mode retains existing multi-cursor metadata distribution',
    () => _expectPaste(
      text: const ['xx', 'yy', 'zz'],
      selections: const [
        Selection(1, 2, 1, 2),
        Selection(2, 2, 2, 2),
        Selection(3, 2, 3, 2),
      ],
      mode: .full,
      expected: const ['xAx', 'yBCy', 'zDz'],
    ),
  );

  test(
    'ordinary multiline copies spread into a rectangle at a single cursor',
    () => _expectPaste(
      text: const ['left--right', 'last'],
      selections: const [Selection(1, 5, 1, 5)],
      expected: const ['leftA --right', 'lastBC', '    D '],
    ),
  );

  test(
    'missing block metadata still spreads multiline text at a single cursor',
    () => _expectPaste(
      text: const ['left--right', 'last'],
      selections: const [Selection(1, 5, 1, 5)],
      hasRows: false,
      expected: const ['leftA --right', 'lastBC', '    D '],
    ),
  );

  test(
    'preserves ordinary spread pasting without metadata',
    () => _expectPaste(
      text: const ['xx', 'yy', 'zz'],
      selections: const [
        Selection(1, 2, 1, 2),
        Selection(2, 2, 2, 2),
        Selection(3, 2, 3, 2),
      ],
      isBlock: false,
      hasRows: false,
      expected: const ['xAx', 'yBCy', 'zDz'],
    ),
  );

  test(
    'preserves ordinary full pasting without metadata',
    () => _expectPaste(
      text: const ['xx', 'yy'],
      selections: const [Selection(1, 2, 1, 2), Selection(2, 2, 2, 2)],
      pastedText: 'A\nB',
      mode: .full,
      isBlock: false,
      hasRows: false,
      expected: const ['xA', 'Bx', 'yA', 'By'],
    ),
  );

  test(
    'does not edit a read-only document',
    () => _expectPaste(
      text: const ['left--right', 'last'],
      selections: const [Selection(1, 5, 1, 5)],
      readOnly: true,
      expected: const ['left--right', 'last'],
    ),
  );

  test(
    'preserves multi-cursor distribution through undo and redo in block mode',
    () {
      const text = ['xx', 'yy', 'zz'];
      const selections = [
        Selection(1, 2, 1, 2),
        Selection(2, 2, 2, 2),
        Selection(3, 2, 3, 2),
      ];
      _withEditor(text, (editor) {
        editor
          ..selections = selections
          ..paste()
          ..expectUndoAndRedo(
            (text, selections),
            const (
              ['xAx', 'yBCy', 'zDz'],
              [
                Selection(1, 3, 1, 3),
                Selection(2, 4, 2, 4),
                Selection(3, 3, 3, 3),
              ],
            ),
          );
      });
    },
  );

  test('replaces a multiline selection and aligns later rows through undo and redo', () {
    const text = ['\tfirst', 'middle', 'last--suffix', 'x', ''];
    const selection = Selection(3, 7, 1, 2);
    _withEditor(text, (editor) {
      editor.model.updateOptions(tabSize: 4);
      editor
        ..selection = selection
        ..paste('\nBC\n')
        ..expectUndoAndRedo(
          (text, const [selection]),
          const (['\t  suffix', 'x   BC', '      '], [Selection(3, 7, 3, 7)]),
        );
    });
  });

  test('preserves CRLF line endings', () {
    _withEditor(['left', 'x'], (editor) {
      editor.model.setEol(.crlf);
      editor
        ..position = const Position(1, 5)
        ..paste('A\r\nBC\r\nD');
      expect(editor.value, 'leftA \r\nx   BC\r\n    D ');
    });
  });

  /// Pastes a block whose last row is empty and expects the cursor behind the
  /// spaces that fill it.
  void expectCursorAfterPadding(List<String> text, List<String> expected) =>
      _withEditor(text, (editor) {
        editor
          ..position = const Position(1, 5)
          ..paste('A\nBC\n')
          ..expectState((expected, const [Selection(3, 7, 3, 7)]));
      });

  test(
    'leaves the cursor after rectangular padding on an empty trailing pasted row',
    () => expectCursorAfterPadding(
      ['left', 'left', 'left'],
      ['leftA ', 'leftBC', 'left  '],
    ),
  );

  test(
    'leaves the cursor after padding on an empty trailing pasted row',
    () => expectCursorAfterPadding(
      ['left', 'x', ''],
      ['leftA ', 'x   BC', '      '],
    ),
  );

  test(
    'leaves the cursor after padding on an appended empty row',
    () => expectCursorAfterPadding(['left'], ['leftA ', '    BC', '      ']),
  );

  test('undo and redo preserve text and the original single selection', () {
    const text = ['left--right', 'x'];
    const selection = Selection(1, 7, 1, 5);
    _withEditor(text, (editor) {
      editor
        ..selection = selection
        ..paste()
        ..expectUndoAndRedo(
          (text, const [selection]),
          const (['leftA right', 'x   BC', '    D '], [Selection(3, 7, 3, 7)]),
        );
    });
  });

  test('changes only the row ranges in one content change', () {
    _withEditor(['left--right', 'x', ''], (editor) {
      final changes = <List<(Range, String)>>[];
      final listener = editor.model.onDidChangeContent.listen(
        (event) => changes.add([
          for (final change in event.changes) (change.range, change.text),
        ]),
      );
      editor
        ..position = const Position(1, 5)
        ..paste();
      expect(changes, const [
        [
          (Range(3, 1, 3, 1), '    D '),
          (Range(2, 2, 2, 2), '   BC'),
          (Range(1, 5, 1, 5), 'A '),
        ],
      ]);
      listener.dispose();
    });
  });

  test(
    'reports pasted ranges for cursors and multiline destination selections',
    () {
      _withEditor(['left--right', 'left--right', 'left--right'], (editor) {
        for (final selection in const [
          Selection(1, 5, 1, 5),
          Selection(1, 5, 2, 7),
        ]) {
          // The view reports the range from the start of the selection before
          // to its start afterwards.
          editor.selection = selection;
          final start = editor.selection.startPosition;
          editor.paste();
          expect(
            Range.fromPositions(start, editor.selection.startPosition),
            const Range(1, 5, 3, 7),
          );
          editor.model.undo();
        }
      });
    },
  );

  test('responds to spread, full, and spread configuration transitions', () {
    expect(
      EditorOptions.fromJson(const {'multiCursorPaste': 'invalid'})
          .validate()
          .get(.multiCursorPaste),
      MultiCursorPaste.spread,
    );
    withTestCodeEditor('left\nx\n', (editor) {
      expect(
        editor.viewModel.getEditorOption(.multiCursorPaste),
        MultiCursorPaste.spread,
      );
      for (final (mode, expected) in const <(MultiCursorPaste, List<String>)>[
        (.spread, ['leftA ', 'x   BC', '    D ']),
        (.full, ['leftA', 'BC', 'D', 'x', '']),
        (.spread, ['leftA ', 'x   BC', '    D ']),
      ]) {
        editor
          ..configuration.rawOptions = EditorOptions(multiCursorPaste: mode)
          ..position = const Position(1, 5)
          ..paste();
        expect(editor.model.getLinesContent(), expected);
        editor.model.undo();
      }
    });
  });

  test('respects overtype and pads short rows', () {
    globalInputMode.mode = .overtype;
    addTearDown(() => globalInputMode.mode = .insert);
    _withEditor(['left--right', 'left--right', 'x', ''], (editor) {
      editor
        ..position = const Position(1, 5)
        ..paste('A\nBC\nD\nE');
      expect(editor.model.getLinesContent(), [
        'leftA right',
        'leftBCright',
        'x   D ',
        '    E ',
      ]);
    });
  });

  group('clipboard metadata', () {
    /// Selects a block of columns as the mouse does.
    void selectColumn(TestCodeEditor editor, Position from, Position to) {
      editor.selection = .fromPositions(from);
      CoreNavigationCommands.columnSelect.execute(
        editor,
        ColumnSelectArguments(
          position: to,
          viewPosition: to,
          mouseColumn: to.column,
          continues: true,
        ),
      );
    }

    /// What is pasted after it was in a clipboard with the format of VS Code.
    ClipboardContent copy(TestCodeEditor editor) {
      final (:text, :metadata, html: _) = textToCopy(editor.viewModel)!;
      return ClipboardContent(text: text, metadata: .parse(metadata.toJson()));
    }

    void expectRectangle({required bool isCut}) =>
        withTestCodeEditor('<AA>\n<BB>\n<CC>', (editor) {
          selectColumn(editor, const Position(1, 2), const Position(3, 4));
          final ClipboardContent(:text, :metadata!) = copy(editor);
          if (isCut) {
            editor.viewModel.cut('keyboard');
          }
          expect(text, 'AA\nBB\nCC');
          expect(metadata.isBlock, isTrue);
          expect(metadata.multicursorText, ['AA', 'BB', 'CC']);
          expect(metadata.isFromEmptySelection, isFalse);
          expect(
            editor.model.getLinesContent(),
            isCut ? ['<>', '<>', '<>'] : ['<AA>', '<BB>', '<CC>'],
          );
        });

    test(
      'copy retains rectangular identity through clipboard serialization',
      () {
        expectRectangle(isCut: false);
      },
    );

    test(
      'cut retains rectangular identity through clipboard serialization',
      () {
        expectRectangle(isCut: true);
      },
    );

    test('copies reversed rectangles in document order', () {
      withTestCodeEditor('<AA>\n<BB>\n<CC>', (editor) {
        selectColumn(editor, const Position(3, 4), const Position(1, 2));
        final ClipboardContent(:text, :metadata!) = copy(editor);
        expect(text, 'AA\nBB\nCC');
        expect(metadata.isBlock, isTrue);
      });
    });

    test(
      'single-row column copies preserve the single-selection clipboard shape',
      () {
        withTestCodeEditor('<AA>', (editor) {
          selectColumn(editor, const Position(1, 2), const Position(1, 4));
          final ClipboardContent(:text, :metadata!) = copy(editor);
          expect(text, 'AA');
          expect(metadata.multicursorText, isNull);
          expect(metadata.isBlock, isTrue);
        });
      },
    );

    test('aligned ordinary multi-selections are not rectangular copies', () {
      withTestCodeEditor('<AA>\n<BB>\n<CC>', (editor) {
        editor.selections = const [
          Selection(1, 2, 1, 4),
          Selection(2, 2, 2, 4),
          Selection(3, 2, 3, 4),
        ];
        final ClipboardContent(:text, :metadata!) = copy(editor);
        expect(text, 'AA\nBB\nCC');
        expect(metadata.isBlock, isFalse);
      });
    });

    for (final (os, eol) in <(OperatingSystem, String)>[
      (.linux, '\n'),
      (.windows, '\r\n'),
    ]) {
      test('zero-width column selections retain ordinary whole-line copying'
          '${os == .windows ? ' (windows)' : ''}', () {
        final previous = operatingSystem;
        operatingSystem = os;
        addTearDown(() => operatingSystem = previous);
        withTestCodeEditor(
          'AA\nBB\nCC',
          options: EditorOptions(emptySelectionClipboard: true),
          (editor) {
            selectColumn(editor, const Position(1, 2), const Position(3, 2));
            final metadata = copy(editor).metadata!;
            expect(metadata.multicursorText, [
              for (final line in ['AA', 'BB', 'CC']) '$line$eol',
            ]);
            expect(metadata.isBlock, isTrue);
          },
        );
      });
    }

    test('changing the selection clears rectangular identity', () {
      withTestCodeEditor('<AA>\n<BB>\n<CC>', (editor) {
        selectColumn(editor, const Position(1, 2), const Position(3, 4));
        editor.selection = const Selection(1, 2, 3, 4);
        expect(copy(editor).metadata!.isBlock, isFalse);
      });
    });

    test('in-memory clipboard fallback retains rectangular identity only for matching text', () async {
      var system = '';
      final clipboard = PlainTextClipboard(
        read: () async => system,
        write: (text) async => system = text,
      );
      late final ({String text, ClipboardMetadata metadata, String? html})
      copied;
      withTestCodeEditor('<AA>\n<BB>\n<CC>', (editor) {
        selectColumn(editor, const Position(1, 2), const Position(3, 4));
        copied = textToCopy(editor.viewModel)!;
      });
      await clipboard.write(copied.text, copied.metadata);
      expect((await clipboard.read()).metadata?.isBlock, isTrue);
      system = 'external text';
      expect((await clipboard.read()).metadata, isNull);
      // It is gone for good.
      system = copied.text;
      expect((await clipboard.read()).metadata, isNull);
    });

    test(
      'pastes a copied rectangle into another editor using serialized metadata',
      () {
        late final ClipboardContent content;
        withTestCodeEditor('<AA>\n<BB>\n<CC>', (editor) {
          selectColumn(editor, const Position(1, 2), const Position(3, 4));
          content = copy(editor);
        });
        _withEditor(['left--right', 'left--right', 'left--right'], (editor) {
          editor.position = const Position(1, 5);
          pasteContent(content, editor.viewModel, _Delegate(editor));
          expect(editor.model.getLinesContent(), [
            'leftAA--right',
            'leftBB--right',
            'leftCC--right',
          ]);
        });
      },
    );

    test('older clipboard metadata without a block flag uses normal paste', () {
      _withEditor(['left--right'], (editor) {
        editor.position = const Position(1, 5);
        pasteContent(
          ClipboardContent(
            text: _kBlock,
            metadata: .parse(
              '{"version": 1, "isFromEmptySelection": false, '
              '"multicursorText": ["A", "BC", "D"], "mode": null}',
            ),
          ),
          editor.viewModel,
          _Delegate(editor),
        );
        expect(editor.model.getLinesContent(), ['leftA', 'BC', 'D--right']);
      });
    });
  });
}

class _Delegate(final TestCodeEditor _editor) implements ICommandDelegate {
  @override
  void paste(
    String text, {
    required bool pasteOnNewLine,
    List<String>? multicursorText,
    String? mode,
    bool isBlock = false,
  }) => _editor.viewModel.paste(
    text,
    pasteOnNewLine: pasteOnNewLine,
    multicursorText: multicursorText,
    isBlock: isBlock,
    source: 'keyboard',
  );

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
