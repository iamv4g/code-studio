// Upstream: src/vs/editor/test/browser/view/viewController.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view/view_controller.dart';
import 'package:donaco/src/editor/common/cursor_events.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/modes_registry.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../../common/test_tokenization_support.dart';
import '../test_code_editor.dart';

const _kBrackets = LanguageConfiguration(
  brackets: [
    (open: '{', close: '}'),
    (open: '[', close: ']'),
    (open: '(', close: ')'),
  ],
);

typedef _TokenSpan = ({int startIndex, StandardTokenType type});

/// Runs [callback] with the mouse of an editor on [text], whose first line has
/// [tokens].
void _withMouse(
  String text,
  void Function(ViewController controller, TestCodeEditor editor) callback, {
  List<_TokenSpan>? tokens,
  EditorOptions? options,
}) {
  final registration = tokens == null
      ? null
      : tokenizationRegistry.register(
          kPlaintextLanguageId,
          TestTokenizationSupport(
            (_, state) => (
              tokens: [
                for (final (:startIndex, :type) in tokens) ...[
                  startIndex,
                  LanguageId.plainText.value | type.index << kTokenTypeOffset,
                ],
              ],
              endState: state,
            ),
          ),
        );
  try {
    withTestCodeEditor(
      text,
      configuration: _kBrackets,
      options: options,
      (editor) => callback(ViewController(editor), editor),
    );
  } finally {
    registration?.dispose();
  }
}

/// The text that a double click at [position] selects.
String _doubleClick(
  String text,
  Position position, {
  List<_TokenSpan>? tokens,
  EditorOptions? options,
}) {
  late final String selected;
  _withMouse(text, tokens: tokens, options: options, (controller, editor) {
    controller.dispatchMouse(
      MouseDispatchData(
        position: position,
        mouseColumn: position.column,
        mouseDownCount: 2,
      ),
    );
    selected = editor.model.getValueInRange(editor.selection);
  });
  return selected;
}

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  group('ViewController - Bracket content selection', () {
    void testBracketSelection(
      String text,
      Position position,
      String expected,
    ) => expect(_doubleClick(text, position), expected);

    test('Select content after opening curly brace', () {
      testBracketSelection(
        'var x = { hello };',
        const Position(1, 10),
        ' hello ',
      );
    });

    test('Select content before closing curly brace', () {
      testBracketSelection(
        'var x = { hello };',
        const Position(1, 17),
        ' hello ',
      );
    });

    test('Select content after opening parenthesis', () {
      testBracketSelection(
        'function foo(arg1, arg2) {}',
        const Position(1, 14),
        'arg1, arg2',
      );
    });

    test('Select content before closing parenthesis', () {
      testBracketSelection(
        'function foo(arg1, arg2) {}',
        const Position(1, 24),
        'arg1, arg2',
      );
    });

    test('Select content after opening square bracket', () {
      testBracketSelection(
        'const arr = [ 1, 2, 3 ];',
        const Position(1, 14),
        ' 1, 2, 3 ',
      );
    });

    test('Select content before closing square bracket', () {
      testBracketSelection(
        'const arr = [ 1, 2, 3 ];',
        const Position(1, 23),
        ' 1, 2, 3 ',
      );
    });

    test('Select innermost bracket content with nested brackets', () {
      testBracketSelection(
        'var x = { a: { b: 123 }};',
        const Position(1, 15),
        ' b: 123 ',
      );
    });

    test('nothing is in front of the first column', () {
      // Once with a bracket there, once between two that are on other lines
      testBracketSelection('{ one }', const Position(1, 1), '{');
      testBracketSelection('{\none\n}', const Position(2, 1), 'one');
    });

    test('a bracket on another line at the same column is another one', () {
      expect(_doubleClick('{\n}', const Position(2, 2)), isEmpty);
      expect(_doubleClick('(;\n)', const Position(1, 1)), '(;');
    });

    test('Empty brackets create empty selection', () {
      testBracketSelection('var x = {};', const Position(1, 10), '');
    });
  });

  group('ViewController - String content selection', () {
    /// The tokens of `var x = "hello";` and the same with other quotes.
    const hello = <_TokenSpan>[
      (startIndex: 0, type: .other),
      (startIndex: 8, type: .string),
      (startIndex: 15, type: .other),
    ];

    // -- Happy-path: whole string as a single token including quotes --

    test('Select string content clicking right after opening double quote', () {
      expect(
        _doubleClick('var x = "hello";', const Position(1, 10), tokens: hello),
        'hello',
      );
    });

    test('Select string content clicking at closing double quote', () {
      expect(
        _doubleClick('var x = "hello";', const Position(1, 15), tokens: hello),
        'hello',
      );
    });

    test('Select string content with single quotes', () {
      expect(
        _doubleClick("var x = 'hello';", const Position(1, 10), tokens: hello),
        'hello',
      );
    });

    test('Select string content with backtick quotes', () {
      expect(
        _doubleClick('var x = `hello`;', const Position(1, 10), tokens: hello),
        'hello',
      );
    });

    test('Select string content containing escape characters', () {
      const text = r'var x = "hello\"world";';
      const tokens = <_TokenSpan>[
        (startIndex: 0, type: .other),
        (startIndex: 8, type: .string),
        (startIndex: 9, type: .string),
        (startIndex: 14, type: .string),
        (startIndex: 16, type: .string),
        (startIndex: 21, type: .string),
        (startIndex: 22, type: .other),
      ];
      expect(
        _doubleClick(text, const Position(1, 10), tokens: tokens),
        r'hello\"world',
      );
      // From the last of the tokens too
      expect(
        _doubleClick(text, const Position(1, 22), tokens: tokens),
        r'hello\"world',
      );
    });

    test('a string at the start of its line, from its last token', () {
      expect(
        _doubleClick(
          '"hello";',
          const Position(1, 7),
          tokens: const [
            (startIndex: 0, type: .string),
            (startIndex: 6, type: .string),
            (startIndex: 7, type: .other),
          ],
        ),
        'hello',
      );
    });

    test('a string at the end of its line, in one token or more', () {
      for (final tokens in const <List<_TokenSpan>>[
        [(startIndex: 0, type: .other), (startIndex: 8, type: .string)],
        [
          (startIndex: 0, type: .other),
          (startIndex: 8, type: .string),
          (startIndex: 12, type: .string),
        ],
      ]) {
        for (final column in const [10, 15]) {
          expect(
            _doubleClick(
              'var x = "hello"',
              Position(1, column),
              tokens: tokens,
            ),
            'hello',
          );
        }
      }
    });

    // -- Click in middle of string should NOT select the whole string --

    test('Click in middle of string does not select whole string', () {
      expect(
        _doubleClick(
          'var x = "hello world";',
          const Position(1, 16),
          tokens: const [
            (startIndex: 0, type: .other),
            (startIndex: 8, type: .string),
            (startIndex: 21, type: .other),
          ],
        ),
        'world',
      );
    });

    // -- Bail-out: quotes as separate tokens (theme issue #292784) --

    test('Separate quote tokens fall back to word select', () {
      expect(
        _doubleClick(
          'var x = "hello world";',
          const Position(1, 10),
          tokens: const [
            (startIndex: 0, type: .other),
            (startIndex: 8, type: .other), // opening "
            (startIndex: 9, type: .string), // hello world
            (startIndex: 20, type: .other), // closing "
            (startIndex: 21, type: .other),
          ],
        ),
        'hello',
      );
    });

    // -- Bail-out: RTL content in string (#293384) --

    test('RTL content in string falls back to word select', () {
      expect(
        _doubleClick(
          'var x = "שלום עולם";',
          const Position(1, 10),
          tokens: const [
            (startIndex: 0, type: .other),
            (startIndex: 8, type: .string),
            (startIndex: 19, type: .other),
          ],
        ),
        'שלום',
      );
    });

    // -- Bail-out: mismatched quotes (#293203 — string split at braces) --

    test(
      'String token without matching closing quote falls back to word select',
      () {
        expect(
          _doubleClick(
            'var x = "a {} b";',
            const Position(1, 10),
            tokens: const [
              (startIndex: 0, type: .other),
              (startIndex: 8, type: .string), // `"a `
              (startIndex: 11, type: .other), // `{}`
              (startIndex: 13, type: .string), // ` b"`
              (startIndex: 16, type: .other),
            ],
          ),
          'a',
        );
      },
    );
  });

  test('a double click beside a quote alone selects the quote', () {
    for (final (text, column) in const [
      ('x = "', 5), ('x = "', 6), ('foo"', 4), ('foo"', 5), ('"', 2), //
    ]) {
      final tokens = <_TokenSpan>[
        if (text.length > 1) (startIndex: 0, type: .other),
        (startIndex: text.length - 1, type: .string),
      ];
      _withMouse(text, tokens: tokens, (controller, editor) {
        controller.dispatchMouse(
          MouseDispatchData(
            position: Position(1, column),
            mouseColumn: column,
            mouseDownCount: 2,
          ),
        );
        // From the right to the left, as in upstream
        expect(editor.selections, [
          Selection(1, text.length + 1, 1, text.length),
        ], reason: '$text, $column');
      });
    }
    const tokens = <_TokenSpan>[
      (startIndex: 0, type: .other),
      (startIndex: 4, type: .string),
    ];
    // The smallest string that is one
    expect(
      _doubleClick('x = ""', const Position(1, 6), tokens: tokens),
      isEmpty,
    );
  });

  test('a string is only looked for where the tokens cost little', () {
    const start = <_TokenSpan>[(startIndex: 0, type: .string)];
    // Nothing has asked for the tokens before.
    expect(_doubleClick('"a b"', const Position(1, 2), tokens: start), 'a b');
    final longLine = '"a b${' ' * 3000}"';
    expect(_doubleClick(longLine, const Position(1, 2), tokens: start), 'a');
  });

  test('only quotes are around a string', () {
    const tokens = <_TokenSpan>[(startIndex: 0, type: .string)];
    expect(_doubleClick('/a b/', const Position(1, 2), tokens: tokens), 'a');
  });

  test('a token that begins behind the end of the line does no harm', () {
    for (final end in [6, 9]) {
      final tokens = <_TokenSpan>[
        (startIndex: 0, type: .string),
        (startIndex: end, type: .other),
      ];
      expect(_doubleClick('"a b"', const Position(1, 2), tokens: tokens), 'a');
    }
  });

  test('an empty line has no string', () {
    expect(_doubleClick('', const Position(1, 1), tokens: const []), isEmpty);
  });

  test('a double click selects the word if blocks are switched off', () {
    final options = EditorOptions(doubleClickSelectsBlock: false);
    expect(_doubleClick('(a b)', const Position(1, 2)), 'a b');
    expect(_doubleClick('(a b)', const Position(1, 2), options: options), 'a');
  });

  group('the key that adds a cursor', () {
    tearDown(() => operatingSystem = .linux);

    /// Clicks with each of the keys, and tells which of them have added one.
    List<String> adding(MultiCursorModifier modifier) => [
      for (final key in const ['alt', 'ctrl', 'meta'])
        for (final other in const ['', 'alt', 'ctrl', 'meta'])
          if (key != other)
            () {
              late final int count;
              _withMouse(
                'one two three',
                options: EditorOptions(multiCursorModifier: modifier),
                (controller, editor) {
                  editor.position = const Position(1, 9);
                  bool isHeld(String name) => name == key || name == other;
                  controller.dispatchMouse(
                    MouseDispatchData(
                      position: const Position(1, 3),
                      mouseColumn: 3,
                      altKey: isHeld('alt'),
                      ctrlKey: isHeld('ctrl'),
                      metaKey: isHeld('meta'),
                    ),
                  );
                  count = editor.selections.length;
                },
              );
              return count == 2 ? '$key $other'.trim() : null;
            }(),
    ].nonNulls.toList();

    test('is Alt everywhere if nothing else is set', () {
      expect(
        EditorOption.multiCursorModifier.defaultValue,
        MultiCursorModifier.alt,
      );
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        expect(adding(.alt), ['alt'], reason: '$system');
      }
    });

    test('is Command on macOS and Control elsewhere with ctrlCmd', () {
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        expect(adding(.ctrlCmd), [
          if (system == .macintosh) 'meta' else 'ctrl',
        ], reason: '$system');
      }
    });
  });

  test('a click of which nothing else is said holds no key and scrolls', () {
    addTearDown(() => operatingSystem = .linux);
    for (final modifier in MultiCursorModifier.values) {
      for (final system in OperatingSystem.values) {
        operatingSystem = system;
        _withMouse(
          'one two three',
          options: EditorOptions(multiCursorModifier: modifier),
          (controller, editor) {
            controller.dispatchMouse(
              const MouseDispatchData(position: Position(1, 3), mouseColumn: 3),
            );
            expect(editor.selections, const [Selection(1, 3, 1, 3)]);
            expect(editor.viewModel.revealed, hasLength(1));
          },
        );
      }
    }
  });

  test('the middle button selects columns, unless it pastes or scrolls', () {
    /// What is selected after a drag with the middle button from the first line
    /// to the third.
    List<Selection> drag(OperatingSystem system, EditorOptions options) {
      operatingSystem = system;
      addTearDown(() => operatingSystem = .linux);
      late final List<Selection> selections;
      _withMouse('one\ntwo\nthree', options: options, (controller, editor) {
        for (final (line, column) in const [(1, 1), (3, 3)]) {
          controller.dispatchMouse(
            MouseDispatchData(
              position: Position(line, column),
              mouseColumn: column,
              inSelectionMode: line > 1,
              middleButton: true,
            ),
          );
        }
        selections = editor.selections;
      });
      return selections;
    }

    const columns = [
      Selection(1, 1, 1, 3),
      Selection(2, 1, 2, 3),
      Selection(3, 1, 3, 3),
    ];
    expect(drag(.macintosh, EditorOptions()), columns);
    expect(drag(.windows, EditorOptions()), columns);
    // On Linux the button does what the left one does, and then pastes.
    expect(drag(.linux, EditorOptions()), const [Selection(1, 1, 3, 3)]);
    expect(drag(.linux, EditorOptions(selectionClipboard: false)), columns);
    expect(drag(.macintosh, EditorOptions(scrollOnMiddleClick: true)), const [
      Selection(1, 1, 1, 1),
    ]);
  });

  test('the mouse and the keyboard say who they are', () {
    // A double click behind the bracket selects a block.
    _withMouse('one two (x)', (controller, editor) {
      controller.moveTo(const Position(1, 3));
      expect(editor.selection, const Selection(1, 3, 1, 3));
      expect(editor.viewModel.lastChange, (
        'mouse',
        CursorChangeReason.explicit,
      ));
      expect(editor.viewModel.revealed, hasLength(1));

      controller.moveTo(const Position(1, 4), reveals: false);
      expect(editor.selection, const Selection(1, 4, 1, 4));
      expect(editor.viewModel.revealed, hasLength(1));

      for (final (altKey, mouseDownCount) in const [(true, 1), (false, 2)]) {
        controller.dispatchMouse(
          MouseDispatchData(
            position: const Position(1, 10),
            mouseColumn: 10,
            altKey: altKey,
            mouseDownCount: mouseDownCount,
          ),
        );
        expect(editor.viewModel.lastChange, (
          'mouse',
          CursorChangeReason.explicit,
        ));
        controller.setSelection(const Selection(1, 1, 1, 1));
      }

      controller.setSelection(const Selection(1, 5, 1, 2));
      expect(editor.selection, const Selection(1, 5, 1, 2));
      expect(editor.viewModel.lastChange, (
        'keyboard',
        CursorChangeReason.explicit,
      ));
    });
  });

  test('a place in the indentation of a wrapped line is its first one', () {
    _withMouse(
      '    one two',
      options: EditorOptions(
        wordWrap: .wordWrapColumn,
        wordWrapColumn: 9,
        wrappingIndent: .same,
      ),
      (controller, editor) {
        expect(editor.viewModel.getLineMinColumn(2), 5);
        controller.moveTo(const Position(2, 2));
        expect(editor.selection, const Selection(1, 9, 1, 9));
        expect(
          editor.viewModel.primaryCursorState.viewState.position,
          const Position(2, 5),
        );
      },
    );
  });
}
