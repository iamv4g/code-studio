// Upstream: src/vs/editor/test/browser/controller/cursor.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/input_mode.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../common/core/test_language_id_codec.dart';
import '../../common/modes/test_language_configuration_service.dart';
import '../../common/test_text_model.dart';
import '../../common/test_tokenization_support.dart';
import '../test_code_editor.dart';

// --------- utils

extension on TestCodeEditor {
  void _run(
    EditorCommand<Object?> command,
    EditorCommand<Object?> selectCommand, {
    required bool select,
  }) => (select ? selectCommand : command).executeJson(this);

  void moveTo(int lineNumber, int column, {bool select = false}) =>
      (select
              ? CoreNavigationCommands.moveToSelect
              : CoreNavigationCommands.moveTo)
          .execute(
            this,
            MoveToArguments(position: Position(lineNumber, column)),
          );

  void moveLeft({bool select = false}) => _run(
    CoreNavigationCommands.cursorLeft,
    CoreNavigationCommands.cursorLeftSelect,
    select: select,
  );

  void moveRight({bool select = false}) => _run(
    CoreNavigationCommands.cursorRight,
    CoreNavigationCommands.cursorRightSelect,
    select: select,
  );

  void moveDown({bool select = false}) => _run(
    CoreNavigationCommands.cursorDown,
    CoreNavigationCommands.cursorDownSelect,
    select: select,
  );

  void moveUp({bool select = false}) => _run(
    CoreNavigationCommands.cursorUp,
    CoreNavigationCommands.cursorUpSelect,
    select: select,
  );

  void moveToBeginningOfLine({bool select = false}) => _run(
    CoreNavigationCommands.cursorHome,
    CoreNavigationCommands.cursorHomeSelect,
    select: select,
  );

  void moveToEndOfLine({bool select = false}) => _run(
    CoreNavigationCommands.cursorEnd,
    CoreNavigationCommands.cursorEndSelect,
    select: select,
  );

  void moveToBeginningOfBuffer({bool select = false}) => _run(
    CoreNavigationCommands.cursorTop,
    CoreNavigationCommands.cursorTopSelect,
    select: select,
  );

  void moveToEndOfBuffer({bool select = false}) => _run(
    CoreNavigationCommands.cursorBottom,
    CoreNavigationCommands.cursorBottomSelect,
    select: select,
  );

  void type(String text, [String source = kKeyboardSource]) =>
      viewModel.type(text, source);

  /// Types each character of [text] on its own.
  void typeEach(String text) => text.split('').forEach(type);

  void compositionType(
    String text,
    int replacePrevCharCount,
    int replaceNextCharCount,
    int positionDelta,
  ) => viewModel.compositionType(
    text,
    replacePrevCharCount: replacePrevCharCount,
    replaceNextCharCount: replaceNextCharCount,
    positionDelta: positionDelta,
  );

  void expectSelections(List<Selection> expected) =>
      expect(selections, expected);

  void expectSelection(
    int startLineNumber,
    int startColumn,
    int positionLineNumber,
    int positionColumn,
  ) => expectSelections([
    Selection(startLineNumber, startColumn, positionLineNumber, positionColumn),
  ]);

  void expectPosition(int lineNumber, int column) =>
      expectSelection(lineNumber, column, lineNumber, column);

  /// Types [character] at a place, expects [inserted] there and takes it back.
  void expectType(
    int lineNumber,
    int column,
    String character,
    String inserted,
    String reason,
  ) {
    final line = model.getLineContent(lineNumber);
    moveTo(lineNumber, column);
    type(character);
    expect(
      model.getLineContent(lineNumber),
      line.replaceRange(column - 1, column - 1, inserted),
      reason: reason,
    );
    model.undo();
  }
}

const _kLines = [
  '    \tMy First Line\t ',
  '\tMy Second Line',
  '    Third Line🐶',
  '',
  '1',
];

void _withText(void Function(TestCodeEditor editor) callback) =>
    withTestCodeEditor(
      '${_kLines[0]}\r\n${_kLines[1]}\n${_kLines[2]}\n${_kLines[3]}\r\n'
      '${_kLines[4]}',
      callback,
    );

const _kLanguage = 'modelModeTest1';
const _kSurrounding = 'surroundingLanguage';
const _kEmptyClosing = 'emptyClosingSurroundLanguage';
const _kIndentRules = 'indentRulesLanguage';
const _kElectric = 'electricCharLanguage';
const _kAutoClosing = 'autoClosingLanguage';

const _kAutoClosingPairs = [
  AutoClosingPairConditional(open: '{', close: '}'),
  AutoClosingPairConditional(open: '[', close: ']'),
  AutoClosingPairConditional(open: '(', close: ')'),
  AutoClosingPairConditional(
    open: "'",
    close: "'",
    notIn: ['string', 'comment'],
  ),
  AutoClosingPairConditional(open: '"', close: '"', notIn: ['string']),
  AutoClosingPairConditional(
    open: '`',
    close: '`',
    notIn: ['string', 'comment'],
  ),
  AutoClosingPairConditional(open: '/**', close: ' */', notIn: ['string']),
];

/// The columns of a line, with the mark `|` or `!` that stands before each of
/// them in [annotated], or '' if there is none.
Iterable<(int column, String mark)> _marksOf(String annotated) sync* {
  var column = 1;
  var mark = '';
  for (final character in annotated.split('')) {
    if (character == '|' || character == '!') {
      mark = character;
    } else {
      yield (column++, mark);
      mark = '';
    }
  }
  yield (column, mark);
}

/// Deletes a character and keeps [_selection] where it is.
class _DeleteSpaceCommand(final Selection _selection) implements ICommand {
  @override
  bool get insertsAutoWhitespace => false;

  late final String _selectionId;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    builder.addEditOperation(const Range(1, 13, 1, 14), '');
    _selectionId = builder.trackSelection(_selection);
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => helper.getTrackedSelection(_selectionId);
}

/// A tokenizer for strings with expressions in them and for comments.
sealed class const _State(final _State? parent) implements IState {
  @override
  IState clone() => this;

  /// The length and the type of the token at the start of [line], and the state
  /// after it.
  (int, StandardTokenType, _State) advance(String line);

  static bool _equal(_State? a, _State? b) =>
      a == null || b == null ? a == b : a.equals(b);

  static int? _match(String line, RegExp start) =>
      start.matchAsPrefix(line)?.end;

  static ({List<int> tokens, IState endState}) tokenize(
    String line,
    IState state,
    LanguageId languageId,
  ) {
    var current = state as _State;
    final tokens = <int>[];
    var offset = 0;
    while (offset < line.length) {
      final (length, type, next) = current.advance(line.substring(offset));
      tokens.addAll([
        offset,
        languageId.value | type.index << kTokenTypeOffset,
      ]);
      offset += length;
      current = next;
    }
    return (tokens: tokens, endState: current);
  }
}

class const _BaseState([super.parent]) extends _State {
  static final _plain = RegExp(r'''[^'"`{}/]+''');

  @override
  (int, StandardTokenType, _State) advance(String line) {
    if (_State._match(line, _plain) case final length?) {
      return (length, .other, this);
    }
    return switch (line[0]) {
      "'" || '"' || '`' => (1, .string, _StringState(line[0], this)),
      '{' => (1, .other, _BaseState(this)),
      '}' => (1, .other, parent ?? const _BaseState()),
      _ when line.startsWith('//') => (line.length, .comment, this),
      _ when line.startsWith('/*') => (2, .comment, _BlockCommentState(this)),
      _ => (1, .other, this),
    };
  }

  @override
  bool equals(IState other) =>
      other is _BaseState && _State._equal(parent, other.parent);
}

class const _StringState(final String quote, super.parent) extends _State {
  static final _plain = RegExp(r'''[^\\'"`$]+''');

  @override
  (int, StandardTokenType, _State) advance(String line) {
    if (_State._match(line, _plain) case final length?) {
      return (length, .string, this);
    }
    if (line.startsWith(r'\')) return (2, .string, this);
    if (line[0] == quote) return (1, .string, parent!);
    if (line.startsWith(r'${')) return (2, .other, _BaseState(this));
    return (1, .other, this);
  }

  @override
  bool equals(IState other) =>
      other is _StringState &&
      quote == other.quote &&
      _State._equal(parent, other.parent);
}

class const _BlockCommentState(super.parent) extends _State {
  static final _plain = RegExp('[^*]+');

  @override
  (int, StandardTokenType, _State) advance(String line) {
    if (_State._match(line, _plain) case final length?) {
      return (length, .string, this);
    }
    if (line.startsWith('*/')) return (2, .comment, parent!);
    return (1, .other, this);
  }

  @override
  bool equals(IState other) =>
      other is _BlockCommentState && _State._equal(parent, other.parent);
}

void main() {
  late TestLanguageConfigurationService configurations;
  late TestLanguageIdCodec codec;

  String registerIndentRules(String languageId, IndentationRule rules) {
    configurations.register(
      languageId,
      LanguageConfiguration(indentationRules: rules),
    );
    return languageId;
  }

  setUp(() {
    codec = TestLanguageIdCodec();
    configurations = TestLanguageConfigurationService()
      ..register(
        _kSurrounding,
        const LanguageConfiguration(
          autoClosingPairs: [AutoClosingPairConditional(open: '(', close: ')')],
        ),
      )
      ..register(
        _kEmptyClosing,
        const LanguageConfiguration(
          surroundingPairs: [AutoClosingPair(open: '<', close: '')],
        ),
      )
      ..register(
        _kElectric,
        const LanguageConfiguration(
          docComment: DocComment(open: '/**', close: ' */'),
          brackets: [
            (open: '{', close: '}'),
            (open: '[', close: ']'),
            (open: '(', close: ')'),
          ],
        ),
      )
      ..register(
        _kAutoClosing,
        const LanguageConfiguration(
          comments: CommentRule(blockComment: (open: '/*', close: '*/')),
          autoClosingPairs: [
            ..._kAutoClosingPairs,
            AutoClosingPairConditional(
              open: 'begin',
              close: 'end',
              notIn: ['string'],
            ),
          ],
          docComment: DocComment(open: '/**', close: ' */'),
        ),
      );
    addTearDown(configurations.dispose);
    registerIndentRules(
      _kIndentRules,
      IndentationRule(
        decreaseIndentPattern: RegExp(
          r'^\s*((?!\S.*/[*]).*[*]/\s*)?[})\]]|^\s*(case\b.*|default):\s*(//.*|/[*].*[*]/\s*)?$',
        ),
        increaseIndentPattern: RegExp(
          r'''^((?!//).)*(\{[^}"'`]*|\([^)"']*|\[[^\]"']*|^\s*(\{\}|\(\)|\[\]|(case\b.*|default):))\s*(//.*|/[*].*[*]/\s*)?$''',
        ),
        indentNextLinePattern: RegExp(
          r'^\s*(for|while|if|else)\b(?!.*[;{}]\s*(//.*|/[*].*[*]/\s*)?$)',
        ),
        unIndentedLinePattern: RegExp(
          r'''^(?!.*([;{}]|\S:)\s*(//.*|/[*].*[*]/\s*)?$)(?!.*(\{[^}"']*|\([^)"']*|\[[^\]"']*|^\s*(\{\}|\(\)|\[\]|(case\b.*|default):))\s*(//.*|/[*].*[*]/\s*)?$)(?!^\s*((?!\S.*/[*]).*[*]/\s*)?[})\]]|^\s*(case\b.*|default):\s*(//.*|/[*].*[*]/\s*)?$)(?!^\s*(for|while|if|else)\b(?!.*[;{}]\s*(//.*|/[*].*[*]/\s*)?$))''',
        ),
      ),
    );
  });

  String registerOnEnter(IndentAction indentAction) {
    const languageId = 'onEnterMode';
    configurations.register(
      languageId,
      LanguageConfiguration(
        onEnterRules: [
          OnEnterRule(
            beforeText: RegExp('.*'),
            action: EnterAction(indentAction: indentAction),
          ),
        ],
      ),
    );
    return languageId;
  }

  void registerAutoClosingTokenizer() {
    final languageId = codec.encodeLanguageId(_kAutoClosing);
    addTearDown(
      tokenizationRegistry
          .register(
            _kAutoClosing,
            TestTokenizationSupport(
              (line, state) => _State.tokenize(line, state, languageId),
              initialState: const _BaseState(),
            ),
          )
          .dispose,
    );
  }

  void setAutoClosingLanguageEnabledSet(String characters) =>
      configurations.register(
        _kAutoClosing,
        LanguageConfiguration(
          autoCloseBefore: characters,
          autoClosingPairs: _kAutoClosingPairs,
        ),
      );

  TextModel createModel(
    List<String> lines, {
    String? languageId,
    int? tabSize,
    int? indentSize,
    bool? insertSpaces,
    bool? detectIndentation,
    bool? trimAutoWhitespace,
  }) {
    final model = createTextModel(
      lines.join('\n'),
      languageId: languageId ?? kPlaintextLanguageId,
      languageConfigurationService: configurations,
      languageIdCodec: codec,
      tabSize: tabSize,
      indentSize: indentSize == null ? null : .new(indentSize),
      insertSpaces: insertSpaces,
      detectIndentation: detectIndentation,
      trimAutoWhitespace: trimAutoWhitespace,
    );
    addTearDown(model.dispose);
    return model;
  }

  void withEditor(
    TextModel model,
    void Function(TestCodeEditor editor) callback, {
    EditorOptions? options,
  }) {
    final editor = TestCodeEditor(model, configurations, options: options);
    addTearDown(editor.dispose);
    callback(editor);
  }

  void usingCursor(
    List<String> lines,
    void Function(TestCodeEditor editor, TextModel model) callback, {
    String? languageId,
    int? tabSize,
    int? indentSize,
    bool? insertSpaces,
    bool? detectIndentation,
    bool? trimAutoWhitespace,
    EditorOptions? options,
  }) {
    final model = createModel(
      lines,
      languageId: languageId,
      tabSize: tabSize,
      indentSize: indentSize,
      insertSpaces: insertSpaces,
      detectIndentation: detectIndentation,
      trimAutoWhitespace: trimAutoWhitespace,
    );
    withEditor(model, options: options, (editor) => callback(editor, model));
  }

  /// Types [character] in a line, which is [expected] afterwards.
  void testElectricCharacter(
    List<String> text,
    int lineNumber,
    int column,
    String character,
    String expected,
  ) => usingCursor(text, languageId: _kElectric, (editor, model) {
    editor
      ..moveTo(lineNumber, column)
      ..type(character);
    expect(model.getLineContent(lineNumber), expected);
  });

  group('Editor Controller - Cursor', () {
    test('cursor initialized', () {
      _withText((editor) {
        editor.expectPosition(1, 1);
      });
    });

    // --------- absolute move

    for (final (name, line, column, select, expected) in [
      ('no move', 1, 1, false, const Selection(1, 1, 1, 1)),
      ('move', 1, 2, false, const Selection(1, 2, 1, 2)),
      ('move in selection mode', 1, 2, true, const Selection(1, 1, 1, 2)),
      (
        'move beyond line end',
        1,
        25,
        false,
        Selection(1, _kLines[0].length + 1, 1, _kLines[0].length + 1),
      ),
      ('move empty line', 4, 20, false, const Selection(4, 1, 4, 1)),
      ('move one char line', 5, 20, false, const Selection(5, 2, 5, 2)),
      ('selection down', 2, 1, true, const Selection(1, 1, 2, 1)),
    ]) {
      test(name, () {
        _withText((editor) {
          editor.moveTo(line, column, select: select);
          editor.expectSelections([expected]);
        });
      });
    }

    test('move and then select', () {
      _withText((editor) {
        editor.moveTo(2, 3);
        editor.expectPosition(2, 3);

        editor.moveTo(2, 15, select: true);
        editor.expectSelection(2, 3, 2, 15);

        editor.moveTo(1, 2, select: true);
        editor.expectSelection(2, 3, 1, 2);
      });
    });

    // --------- move left

    test('move left on top left position', () {
      _withText((editor) {
        editor.moveLeft();
        editor.expectPosition(1, 1);
      });
    });

    for (final (name, line, column, select, expected) in [
      ('move left', 1, 3, false, const Selection(1, 2, 1, 2)),
      (
        'move left with surrogate pair',
        3,
        17,
        false,
        const Selection(3, 15, 3, 15),
      ),
      (
        'move left goes to previous row',
        2,
        1,
        false,
        const Selection(1, 21, 1, 21),
      ),
      ('move left selection', 2, 1, true, const Selection(2, 1, 1, 21)),
    ]) {
      test(name, () {
        _withText((editor) {
          editor.moveTo(line, column);
          editor.expectPosition(line, column);
          editor.moveLeft(select: select);
          editor.expectSelections([expected]);
        });
      });
    }

    // --------- move right

    for (final (name, line, column, select, expected) in [
      (
        'move right on bottom right position',
        5,
        2,
        false,
        const Selection(5, 2, 5, 2),
      ),
      ('move right', 1, 3, false, const Selection(1, 4, 1, 4)),
      (
        'move right with surrogate pair',
        3,
        15,
        false,
        const Selection(3, 17, 3, 17),
      ),
      (
        'move right goes to next row',
        1,
        21,
        false,
        const Selection(2, 1, 2, 1),
      ),
      ('move right selection', 1, 21, true, const Selection(1, 21, 2, 1)),
    ]) {
      test(name, () {
        _withText((editor) {
          editor.moveTo(line, column);
          editor.expectPosition(line, column);
          editor.moveRight(select: select);
          editor.expectSelections([expected]);
        });
      });
    }

    // --------- move down

    test('move down', () {
      _withText((editor) {
        editor.moveDown();
        editor.expectPosition(2, 1);
        editor.moveDown();
        editor.expectPosition(3, 1);
        editor.moveDown();
        editor.expectPosition(4, 1);
        editor.moveDown();
        editor.expectPosition(5, 1);
        editor.moveDown();
        editor.expectPosition(5, 2);
      });
    });

    test('move down with selection', () {
      _withText((editor) {
        editor.moveDown(select: true);
        editor.expectSelection(1, 1, 2, 1);
        editor.moveDown(select: true);
        editor.expectSelection(1, 1, 3, 1);
        editor.moveDown(select: true);
        editor.expectSelection(1, 1, 4, 1);
        editor.moveDown(select: true);
        editor.expectSelection(1, 1, 5, 1);
        editor.moveDown(select: true);
        editor.expectSelection(1, 1, 5, 2);
      });
    });

    test('move down with tabs', () {
      _withText((editor) {
        editor.moveTo(1, 5);
        editor.expectPosition(1, 5);
        editor.moveDown();
        editor.expectPosition(2, 2);
        editor.moveDown();
        editor.expectPosition(3, 5);
        editor.moveDown();
        editor.expectPosition(4, 1);
        editor.moveDown();
        editor.expectPosition(5, 2);
      });
    });

    // --------- move up

    test('move up', () {
      _withText((editor) {
        editor.moveTo(3, 5);
        editor.expectPosition(3, 5);

        editor.moveUp();
        editor.expectPosition(2, 2);

        editor.moveUp();
        editor.expectPosition(1, 5);
      });
    });

    test('move up with selection', () {
      _withText((editor) {
        editor.moveTo(3, 5);
        editor.expectPosition(3, 5);

        editor.moveUp(select: true);
        editor.expectSelection(3, 5, 2, 2);

        editor.moveUp(select: true);
        editor.expectSelection(3, 5, 1, 5);
      });
    });

    test('move up and down with tabs', () {
      _withText((editor) {
        editor.moveTo(1, 5);
        editor.expectPosition(1, 5);
        editor.moveDown();
        editor.moveDown();
        editor.moveDown();
        editor.moveDown();
        editor.expectPosition(5, 2);
        editor.moveUp();
        editor.expectPosition(4, 1);
        editor.moveUp();
        editor.expectPosition(3, 5);
        editor.moveUp();
        editor.expectPosition(2, 2);
        editor.moveUp();
        editor.expectPosition(1, 5);
      });
    });

    test('move up and down with end of lines starting from a long one', () {
      _withText((editor) {
        editor.moveToEndOfLine();
        editor.expectPosition(1, _kLines[0].length + 1);
        editor.moveToEndOfLine();
        editor.expectPosition(1, _kLines[0].length + 1);
        editor.moveDown();
        editor.expectPosition(2, _kLines[1].length + 1);
        editor.moveDown();
        editor.expectPosition(3, _kLines[2].length + 1);
        editor.moveDown();
        editor.expectPosition(4, _kLines[3].length + 1);
        editor.moveDown();
        editor.expectPosition(5, _kLines[4].length + 1);
        editor.moveUp();
        editor.moveUp();
        editor.moveUp();
        editor.moveUp();
        editor.expectPosition(1, _kLines[0].length + 1);
      });
    });

    test('issue #44465: cursor position not correct when move', () {
      _withText((editor) {
        editor.selections = const [Selection(1, 5, 1, 5)];
        // going once up on the first line remembers the offset visual columns
        editor.moveUp();
        editor.expectPosition(1, 1);
        editor.moveDown();
        editor.expectPosition(2, 2);
        editor.moveUp();
        editor.expectPosition(1, 5);

        // going twice up on the first line discards the offset visual columns
        editor.moveUp();
        editor.expectPosition(1, 1);
        editor.moveUp();
        editor.expectPosition(1, 1);
        editor.moveDown();
        editor.expectPosition(2, 1);
      });
    });

    // --------- move to beginning of line

    /// What the cursor says in the view after going down and up again.
    List<String> goDownAndUp(TestCodeEditor editor) {
      Position position() =>
          editor.viewModel.primaryCursorState.viewState.position;
      editor.selection = const Selection(1, 1, 1, 1);
      final result = ['${position()}'];
      for (final move in [
        for (var i = 0; i < 4; i++) editor.moveDown,
        for (var i = 0; i < 4; i++) editor.moveUp,
      ]) {
        move();
        result.add('${position()}');
      }
      return result;
    }

    const words = 'Word1 Word2 Word3 Word4\nWord5 Word6 Word7 Word8';
    final wrapAt20 = EditorOptions(
      wrappingIndent: .indent,
      wordWrap: .wordWrapColumn,
      wordWrapColumn: 20,
    );

    test('issue #144041: Cursor up/down works', () {
      withTestCodeEditor(words, options: wrapAt20, (editor) {
        expect(goDownAndUp(editor), [
          '(1,1)',
          '(2,5)',
          '(3,1)',
          '(4,5)',
          '(4,10)',
          '(3,1)',
          '(2,5)',
          '(1,1)',
          '(1,1)',
        ]);
      });
    });

    test('issue #140195: Cursor up/down makes progress', () {
      withTestCodeEditor(words, options: wrapAt20, (editor) {
        editor.model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 22, 1, 22),
            options: ModelDecorationOptions(
              showIfCollapsed: true,
              description: 'test',
              after: const InjectedTextOptions(
                content:
                    'some very very very very very very very very long text',
              ),
            ),
          ),
        ]);
        expect(goDownAndUp(editor), [
          '(1,1)',
          '(2,5)',
          '(5,19)',
          '(6,1)',
          '(7,5)',
          '(6,1)',
          '(2,8)',
          '(1,1)',
          '(1,1)',
        ]);
      });
    });

    test('move to beginning of line', () {
      _withText((editor) {
        editor.moveToBeginningOfLine();
        editor.expectPosition(1, 6);
        editor.moveToBeginningOfLine();
        editor.expectPosition(1, 1);
      });
    });

    for (final (name, column, select, first, second) in [
      (
        'move to beginning of line from within line',
        8,
        false,
        const Selection(1, 6, 1, 6),
        const Selection(1, 1, 1, 1),
      ),
      (
        'move to beginning of line from whitespace at beginning of line',
        2,
        false,
        const Selection(1, 6, 1, 6),
        const Selection(1, 1, 1, 1),
      ),
      (
        'move to beginning of line from within line selection',
        8,
        true,
        const Selection(1, 8, 1, 6),
        const Selection(1, 8, 1, 1),
      ),
    ]) {
      test(name, () {
        _withText((editor) {
          editor.moveTo(1, column);
          editor.moveToBeginningOfLine(select: select);
          editor.expectSelections([first]);
          editor.moveToBeginningOfLine(select: select);
          editor.expectSelections([second]);
        });
      });
    }

    for (final (name, fromLine, fromColumn, toLine, toColumn, select, expected)
        in [
          (
            'move to beginning of line with selection multiline forward',
            1,
            8,
            3,
            9,
            false,
            const Selection(3, 5, 3, 5),
          ),
          (
            'move to beginning of line with selection multiline backward',
            3,
            9,
            1,
            8,
            false,
            const Selection(1, 6, 1, 6),
          ),
          (
            'move to beginning of line with selection single line forward',
            3,
            2,
            3,
            9,
            false,
            const Selection(3, 5, 3, 5),
          ),
          (
            'move to beginning of line with selection single line backward',
            3,
            9,
            3,
            2,
            false,
            const Selection(3, 5, 3, 5),
          ),
          (
            'issue #15401: "End" key is behaving weird when text is selected part 1',
            1,
            8,
            3,
            9,
            false,
            const Selection(3, 5, 3, 5),
          ),
          (
            "issue #17011: Shift+home/end now go to the end of the selection start's line, not the selection's end",
            1,
            8,
            3,
            9,
            true,
            const Selection(1, 8, 3, 5),
          ),
        ]) {
      test(name, () {
        _withText((editor) {
          editor.moveTo(fromLine, fromColumn);
          editor.moveTo(toLine, toColumn, select: true);
          editor.moveToBeginningOfLine(select: select);
          editor.expectSelections([expected]);
        });
      });
    }

    // --------- move to end of line

    test('move to end of line', () {
      _withText((editor) {
        editor.moveToEndOfLine();
        editor.expectPosition(1, _kLines[0].length + 1);
        editor.moveToEndOfLine();
        editor.expectPosition(1, _kLines[0].length + 1);
      });
    });

    for (final (name, column, select, expected) in [
      (
        'move to end of line from within line',
        6,
        false,
        Selection(1, _kLines[0].length + 1, 1, _kLines[0].length + 1),
      ),
      (
        'move to end of line from whitespace at end of line',
        20,
        false,
        Selection(1, _kLines[0].length + 1, 1, _kLines[0].length + 1),
      ),
      (
        'move to end of line from within line selection',
        6,
        true,
        Selection(1, 6, 1, _kLines[0].length + 1),
      ),
    ]) {
      test(name, () {
        _withText((editor) {
          editor.moveTo(1, column);
          editor.moveToEndOfLine(select: select);
          editor.expectSelections([expected]);
          editor.moveToEndOfLine(select: select);
          editor.expectSelections([expected]);
        });
      });
    }

    for (final (name, fromLine, fromColumn, toLine, toColumn, expected) in [
      (
        'move to end of line with selection multiline forward',
        1,
        1,
        3,
        9,
        const Selection(3, 17, 3, 17),
      ),
      (
        'move to end of line with selection multiline backward',
        3,
        9,
        1,
        1,
        const Selection(1, 21, 1, 21),
      ),
      (
        'move to end of line with selection single line forward',
        3,
        1,
        3,
        9,
        const Selection(3, 17, 3, 17),
      ),
      (
        'move to end of line with selection single line backward',
        3,
        9,
        3,
        1,
        const Selection(3, 17, 3, 17),
      ),
      (
        'issue #15401: "End" key is behaving weird when text is selected part 2',
        1,
        1,
        3,
        9,
        const Selection(3, 17, 3, 17),
      ),
    ]) {
      test(name, () {
        _withText((editor) {
          editor.moveTo(fromLine, fromColumn);
          editor.moveTo(toLine, toColumn, select: true);
          editor.moveToEndOfLine();
          editor.expectSelections([expected]);
        });
      });
    }

    // --------- move to beginning of buffer

    test('move to beginning of buffer', () {
      _withText((editor) {
        editor.moveToBeginningOfBuffer();
        editor.expectPosition(1, 1);
      });
    });

    for (final (name, line, column, select, expected) in [
      (
        'move to beginning of buffer from within first line',
        1,
        3,
        false,
        const Selection(1, 1, 1, 1),
      ),
      (
        'move to beginning of buffer from within another line',
        3,
        3,
        false,
        const Selection(1, 1, 1, 1),
      ),
      (
        'move to beginning of buffer from within first line selection',
        1,
        3,
        true,
        const Selection(1, 3, 1, 1),
      ),
      (
        'move to beginning of buffer from within another line selection',
        3,
        3,
        true,
        const Selection(3, 3, 1, 1),
      ),
    ]) {
      test(name, () {
        _withText((editor) {
          editor.moveTo(line, column);
          editor.moveToBeginningOfBuffer(select: select);
          editor.expectSelections([expected]);
        });
      });
    }

    // --------- move to end of buffer

    test('move to end of buffer', () {
      _withText((editor) {
        editor.moveToEndOfBuffer();
        editor.expectPosition(5, _kLines[4].length + 1);
      });
    });

    for (final (name, line, column, select, expected) in [
      (
        'move to end of buffer from within last line',
        5,
        1,
        false,
        Selection(5, _kLines[4].length + 1, 5, _kLines[4].length + 1),
      ),
      (
        'move to end of buffer from within another line',
        3,
        3,
        false,
        Selection(5, _kLines[4].length + 1, 5, _kLines[4].length + 1),
      ),
      (
        'move to end of buffer from within last line selection',
        5,
        1,
        true,
        Selection(5, 1, 5, _kLines[4].length + 1),
      ),
      (
        'move to end of buffer from within another line selection',
        3,
        3,
        true,
        Selection(3, 3, 5, _kLines[4].length + 1),
      ),
    ]) {
      test(name, () {
        _withText((editor) {
          editor.moveTo(line, column);
          editor.moveToEndOfBuffer(select: select);
          editor.expectSelections([expected]);
        });
      });
    }

    // --------- misc

    test('select all', () {
      _withText((editor) {
        CoreNavigationCommands.selectAll.execute(editor);
        editor.expectSelection(1, 1, 5, _kLines[4].length + 1);
      });
    });

    // --------- eventing

    test("no move doesn't trigger event", () {
      _withText((editor) {
        final disposable = editor.viewModel.onEvent.listen(
          (_) => fail('was not expecting event'),
        );
        editor.moveTo(1, 1);
        disposable.dispose();
      });
    });

    /// Expects one event with [expected] from a move to the second column.
    void expectMoveEvent(Selection expected, {bool select = false}) =>
        _withText((editor) {
          var events = 0;
          final disposable = editor.viewModel.onEvent.listen((event) {
            if (event is CursorStateChangedEvent) {
              events++;
              expect(event.selections, [expected]);
            }
          });
          editor.moveTo(1, 2, select: select);
          expect(events, 1, reason: 'receives 1 event');
          disposable.dispose();
        });

    test('move eventing', () => expectMoveEvent(const Selection(1, 2, 1, 2)));

    test(
      'move in selection mode eventing',
      () => expectMoveEvent(const Selection(1, 1, 1, 2), select: true),
    );

    // --------- state save & restore

    test('saveState & restoreState', () {
      _withText((editor) {
        editor
          ..moveTo(2, 1, select: true)
          ..expectSelection(1, 1, 2, 1);
        final saved = editor.selections;

        editor
          ..moveTo(1, 1)
          ..expectPosition(1, 1)
          ..viewModel.restoreSelections(saved)
          ..expectSelection(1, 1, 2, 1);
      });
    });

    // --------- updating cursor

    test('Independent model edit 1', () {
      _withText((editor) {
        editor.moveTo(2, 16, select: true);

        editor.model.applyEdits([
          const SingleEditOperation.delete(Range(2, 1, 2, 2)),
        ]);
        editor.expectSelection(1, 1, 2, 15);
      });
    });

    test('column select 1', () {
      withTestCodeEditor(
        [
          '\tprivate compute(a:number): boolean {',
          '\t\tif (a + 3 === 0 || a + 5 === 0) {',
          '\t\t\treturn false;',
          '\t\t}',
          '\t}',
        ].join('\n'),
        (editor) {
          editor.moveTo(1, 7);
          editor.expectPosition(1, 7);

          CoreNavigationCommands.columnSelect.execute(
            editor,
            const ColumnSelectArguments(
              position: Position(4, 4),
              viewPosition: Position(4, 4),
              mouseColumn: 15,
              continues: true,
            ),
          );

          final expectedSelections = const [
            Selection(1, 7, 1, 12),
            Selection(2, 4, 2, 9),
            Selection(3, 3, 3, 6),
            Selection(4, 4, 4, 4),
          ];

          editor.expectSelections(expectedSelections);
        },
      );
    });

    test('grapheme breaking', () {
      withTestCodeEditor(
        ['abcabc', 'ãããããã', '辻󠄀辻󠄀辻󠄀', 'பு'].join('\n'),
        (editor) {
          editor.selections = const [Selection(2, 1, 2, 1)];
          editor.moveRight();
          editor.expectPosition(2, 3);
          editor.moveLeft();
          editor.expectPosition(2, 1);

          editor.selections = const [Selection(3, 1, 3, 1)];
          editor.moveRight();
          editor.expectPosition(3, 4);
          editor.moveLeft();
          editor.expectPosition(3, 1);

          editor.selections = const [Selection(4, 1, 4, 1)];
          editor.moveRight();
          editor.expectPosition(4, 3);
          editor.moveLeft();
          editor.expectPosition(4, 1);

          editor.selections = const [Selection(1, 3, 1, 3)];
          editor.moveDown();
          editor.expectPosition(2, 5);
          editor.moveDown();
          editor.expectPosition(3, 4);
          editor.moveUp();
          editor.expectPosition(2, 5);
          editor.moveUp();
          editor.expectPosition(1, 3);
        },
      );
    });

    test('issue #4905 - column select is biased to the right', () {
      withTestCodeEditor(
        [
          'var gulp = require("gulp");',
          'var path = require("path");',
          'var rimraf = require("rimraf");',
          'var isarray = require("isarray");',
          'var merge = require("merge-stream");',
          'var concat = require("gulp-concat");',
          'var newer = require("gulp-newer");',
        ].join('\n'),
        (editor) {
          editor.moveTo(1, 4);
          editor.expectPosition(1, 4);

          CoreNavigationCommands.columnSelect.execute(
            editor,
            const ColumnSelectArguments(
              position: Position(4, 1),
              viewPosition: Position(4, 1),
              mouseColumn: 1,
              continues: true,
            ),
          );

          editor.expectSelections(const [
            Selection(1, 4, 1, 1),
            Selection(2, 4, 2, 1),
            Selection(3, 4, 3, 1),
            Selection(4, 4, 4, 1),
          ]);
        },
      );
    });

    test('issue #20087: column select with mouse', () {
      withTestCodeEditor(
        [
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" Key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SoMEKEy" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" valuE="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="00X"/>',
        ].join('\n'),
        (editor) {
          editor.moveTo(10, 10);
          editor.expectPosition(10, 10);

          CoreNavigationCommands.columnSelect.execute(
            editor,
            const ColumnSelectArguments(
              position: Position(1, 1),
              viewPosition: Position(1, 1),
              mouseColumn: 1,
              continues: true,
            ),
          );
          editor.expectSelections(const [
            Selection(10, 10, 10, 1),
            Selection(9, 10, 9, 1),
            Selection(8, 10, 8, 1),
            Selection(7, 10, 7, 1),
            Selection(6, 10, 6, 1),
            Selection(5, 10, 5, 1),
            Selection(4, 10, 4, 1),
            Selection(3, 10, 3, 1),
            Selection(2, 10, 2, 1),
            Selection(1, 10, 1, 1),
          ]);

          CoreNavigationCommands.columnSelect.execute(
            editor,
            const ColumnSelectArguments(
              position: Position(1, 1),
              viewPosition: Position(1, 1),
              mouseColumn: 1,
              continues: true,
            ),
          );
          editor.expectSelections(const [
            Selection(10, 10, 10, 1),
            Selection(9, 10, 9, 1),
            Selection(8, 10, 8, 1),
            Selection(7, 10, 7, 1),
            Selection(6, 10, 6, 1),
            Selection(5, 10, 5, 1),
            Selection(4, 10, 4, 1),
            Selection(3, 10, 3, 1),
            Selection(2, 10, 2, 1),
            Selection(1, 10, 1, 1),
          ]);
        },
      );
    });

    test('issue #20087: column select with keyboard', () {
      withTestCodeEditor(
        [
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" Key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SoMEKEy" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" valuE="000"/>',
          '<property id="SomeThing" key="SomeKey" value="000"/>',
          '<property id="SomeThing" key="SomeKey" value="00X"/>',
        ].join('\n'),
        (editor) {
          editor.moveTo(10, 10);
          editor.expectPosition(10, 10);

          CoreNavigationCommands.cursorColumnSelectLeft.execute(editor);
          editor.expectSelections(const [Selection(10, 10, 10, 9)]);

          CoreNavigationCommands.cursorColumnSelectLeft.execute(editor);
          editor.expectSelections(const [Selection(10, 10, 10, 8)]);

          CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          editor.expectSelections(const [Selection(10, 10, 10, 9)]);

          CoreNavigationCommands.cursorColumnSelectUp.execute(editor);
          editor.expectSelections(const [
            Selection(10, 10, 10, 9),
            Selection(9, 10, 9, 9),
          ]);

          CoreNavigationCommands.cursorColumnSelectDown.execute(editor);
          editor.expectSelections(const [Selection(10, 10, 10, 9)]);
        },
      );
    });

    test(
      'issue #118062: Column selection cannot select first position of a line',
      () {
        withTestCodeEditor(['hello world'].join('\n'), (editor) {
          editor.moveTo(1, 2);
          editor.expectPosition(1, 2);

          CoreNavigationCommands.cursorColumnSelectLeft.execute(editor);
          editor.expectSelections(const [Selection(1, 2, 1, 1)]);
        });
      },
    );

    test('column select with keyboard', () {
      withTestCodeEditor(
        [
          'var gulp = require("gulp");',
          'var path = require("path");',
          'var rimraf = require("rimraf");',
          'var isarray = require("isarray");',
          'var merge = require("merge-stream");',
          'var concat = require("gulp-concat");',
          'var newer = require("gulp-newer");',
        ].join('\n'),
        (editor) {
          editor.moveTo(1, 4);
          editor.expectPosition(1, 4);

          CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          editor.expectSelections(const [Selection(1, 4, 1, 5)]);

          CoreNavigationCommands.cursorColumnSelectDown.execute(editor);
          editor.expectSelections(const [
            Selection(1, 4, 1, 5),
            Selection(2, 4, 2, 5),
          ]);

          CoreNavigationCommands.cursorColumnSelectDown.execute(editor);
          editor.expectSelections(const [
            Selection(1, 4, 1, 5),
            Selection(2, 4, 2, 5),
            Selection(3, 4, 3, 5),
          ]);

          for (var i = 0; i < 4; i++) {
            CoreNavigationCommands.cursorColumnSelectDown.execute(editor);
          }
          editor.expectSelections(const [
            Selection(1, 4, 1, 5),
            Selection(2, 4, 2, 5),
            Selection(3, 4, 3, 5),
            Selection(4, 4, 4, 5),
            Selection(5, 4, 5, 5),
            Selection(6, 4, 6, 5),
            Selection(7, 4, 7, 5),
          ]);

          CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          editor.expectSelections(const [
            Selection(1, 4, 1, 6),
            Selection(2, 4, 2, 6),
            Selection(3, 4, 3, 6),
            Selection(4, 4, 4, 6),
            Selection(5, 4, 5, 6),
            Selection(6, 4, 6, 6),
            Selection(7, 4, 7, 6),
          ]);

          // 10 times
          for (var i = 0; i < 10; i++) {
            CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          }
          editor.expectSelections(const [
            Selection(1, 4, 1, 16),
            Selection(2, 4, 2, 16),
            Selection(3, 4, 3, 16),
            Selection(4, 4, 4, 16),
            Selection(5, 4, 5, 16),
            Selection(6, 4, 6, 16),
            Selection(7, 4, 7, 16),
          ]);

          // 10 times
          for (var i = 0; i < 10; i++) {
            CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          }
          editor.expectSelections(const [
            Selection(1, 4, 1, 26),
            Selection(2, 4, 2, 26),
            Selection(3, 4, 3, 26),
            Selection(4, 4, 4, 26),
            Selection(5, 4, 5, 26),
            Selection(6, 4, 6, 26),
            Selection(7, 4, 7, 26),
          ]);

          // 2 times => reaching the ending of lines 1 and 2
          for (var i = 0; i < 2; i++) {
            CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          }
          editor.expectSelections(const [
            Selection(1, 4, 1, 28),
            Selection(2, 4, 2, 28),
            Selection(3, 4, 3, 28),
            Selection(4, 4, 4, 28),
            Selection(5, 4, 5, 28),
            Selection(6, 4, 6, 28),
            Selection(7, 4, 7, 28),
          ]);

          // 4 times => reaching the ending of line 3
          for (var i = 0; i < 4; i++) {
            CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          }
          editor.expectSelections(const [
            Selection(1, 4, 1, 28),
            Selection(2, 4, 2, 28),
            Selection(3, 4, 3, 32),
            Selection(4, 4, 4, 32),
            Selection(5, 4, 5, 32),
            Selection(6, 4, 6, 32),
            Selection(7, 4, 7, 32),
          ]);

          // 2 times => reaching the ending of line 4
          for (var i = 0; i < 2; i++) {
            CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          }
          editor.expectSelections(const [
            Selection(1, 4, 1, 28),
            Selection(2, 4, 2, 28),
            Selection(3, 4, 3, 32),
            Selection(4, 4, 4, 34),
            Selection(5, 4, 5, 34),
            Selection(6, 4, 6, 34),
            Selection(7, 4, 7, 34),
          ]);

          // 1 time => reaching the ending of line 7
          CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          editor.expectSelections(const [
            Selection(1, 4, 1, 28),
            Selection(2, 4, 2, 28),
            Selection(3, 4, 3, 32),
            Selection(4, 4, 4, 34),
            Selection(5, 4, 5, 35),
            Selection(6, 4, 6, 35),
            Selection(7, 4, 7, 35),
          ]);

          // 3 times => reaching the ending of lines 5 & 6
          for (var i = 0; i < 3; i++) {
            CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          }
          editor.expectSelections(const [
            Selection(1, 4, 1, 28),
            Selection(2, 4, 2, 28),
            Selection(3, 4, 3, 32),
            Selection(4, 4, 4, 34),
            Selection(5, 4, 5, 37),
            Selection(6, 4, 6, 37),
            Selection(7, 4, 7, 35),
          ]);

          // cannot go anywhere anymore
          CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          editor.expectSelections(const [
            Selection(1, 4, 1, 28),
            Selection(2, 4, 2, 28),
            Selection(3, 4, 3, 32),
            Selection(4, 4, 4, 34),
            Selection(5, 4, 5, 37),
            Selection(6, 4, 6, 37),
            Selection(7, 4, 7, 35),
          ]);

          // cannot go anywhere anymore even if we insist
          for (var i = 0; i < 4; i++) {
            CoreNavigationCommands.cursorColumnSelectRight.execute(editor);
          }
          editor.expectSelections(const [
            Selection(1, 4, 1, 28),
            Selection(2, 4, 2, 28),
            Selection(3, 4, 3, 32),
            Selection(4, 4, 4, 34),
            Selection(5, 4, 5, 37),
            Selection(6, 4, 6, 37),
            Selection(7, 4, 7, 35),
          ]);

          // can easily go back
          CoreNavigationCommands.cursorColumnSelectLeft.execute(editor);
          editor.expectSelections(const [
            Selection(1, 4, 1, 28),
            Selection(2, 4, 2, 28),
            Selection(3, 4, 3, 32),
            Selection(4, 4, 4, 34),
            Selection(5, 4, 5, 36),
            Selection(6, 4, 6, 36),
            Selection(7, 4, 7, 35),
          ]);
        },
      );
    });

    test('setSelection / setPosition with source', () {
      // Upstream has a tokenizer without tokens here, which changes nothing.
      withTestCodeEditor('Just text', (editor) {
        final sources = <String>[];
        final disposable = editor.viewModel.onEvent.listen((event) {
          if (event is CursorStateChangedEvent) sources.add(event.source);
        });
        editor.viewModel.setSelections('navigation', const [
          Selection(1, 2, 1, 3),
        ]);
        expect(sources, ['navigation']);

        editor.viewModel.setSelections('navigation', const [
          Selection(1, 2, 1, 2),
        ]);
        expect(sources, ['navigation', 'navigation']);
        disposable.dispose();
      });
    });
  });

  group('Editor Controller', () {
    test('issue microsoft/monaco-editor#443: Indentation of a single row deletes selected text in some cases', () {
      usingCursor(['Hello world!', 'another line'], insertSpaces: false, (
        editor,
        model,
      ) {
        editor.selections = const [Selection(1, 1, 1, 13)];

        // Check that indenting maintains the selection start at column 1
        CoreEditingCommands.tab.execute(editor);
        expect(editor.selection, const Selection(1, 1, 1, 14));
      });
    });

    test('Bug 9121: Auto indent + undo + redo is funky', () {
      usingCursor([''], insertSpaces: false, trimAutoWhitespace: false, (
        editor,
        model,
      ) {
        editor.type('\n');
        expect(model.getValue(eol: .lf), '\n');

        CoreEditingCommands.tab.execute(editor);
        expect(model.getValue(eol: .lf), '\n\t');

        editor.type('\n');
        expect(model.getValue(eol: .lf), '\n\t\n\t');

        editor.type('x', kProgramSource);
        expect(model.getValue(eol: .lf), '\n\t\n\tx');

        CoreNavigationCommands.cursorLeft.execute(editor);
        expect(model.getValue(eol: .lf), '\n\t\n\tx');

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), '\n\t\nx');

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), '\n\tx');

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), '\nx');

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), 'x');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), '\nx');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), '\n\t\nx');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), '\n\t\n\tx');

        CoreEditingCommands.redo.execute(editor);
        expect(model.getValue(eol: .lf), '\n\t\nx');

        CoreEditingCommands.redo.execute(editor);
        expect(model.getValue(eol: .lf), '\nx');

        CoreEditingCommands.redo.execute(editor);
        expect(model.getValue(eol: .lf), 'x');
      });
    });

    test("issue #23539: Setting model EOL isn't undoable", () {
      usingCursor(['Hello', 'world'], (editor, model) {
        editor.expectPosition(1, 1);
        model.setEol(.lf);
        expect(model.getValue(), 'Hello\nworld');

        model.pushEol(.crlf);
        expect(model.getValue(), 'Hello\r\nworld');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(), 'Hello\nworld');
      });
    });

    test('issue #47733: Undo mangles unicode characters', () {
      const languageId = 'myMode';
      configurations.register(
        languageId,
        const LanguageConfiguration(
          surroundingPairs: [AutoClosingPair(open: '%', close: '%')],
        ),
      );

      final model = createModel(["'👁'"], languageId: languageId);

      withEditor(model, (editor) {
        editor.selection = const Selection(1, 1, 1, 2);

        editor.type('%');
        expect(model.getValue(eol: .lf), "%'%👁'");

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), "'👁'");
      });
    });

    test('issue #46208: Allow empty selections in the undo/redo stack', () {
      usingCursor([''], (editor, model) {
        editor.type('Hello');
        editor.type(' ');
        editor.type('world');
        editor.type(' ');
        expect(model.getLineContent(1), 'Hello world ');
        editor.expectPosition(1, 13);

        editor.moveLeft();
        editor.moveRight();

        model.pushEditOperations([], [
          const SingleEditOperation.replaceMove(Range(1, 12, 1, 13), ''),
        ], (_) => []);
        expect(model.getLineContent(1), 'Hello world');
        editor.expectPosition(1, 12);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(1), 'Hello world ');
        editor.expectSelection(1, 13, 1, 13);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(1), 'Hello world');
        editor.expectPosition(1, 12);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(1), 'Hello');
        editor.expectPosition(1, 6);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(1), '');
        editor.expectPosition(1, 1);

        CoreEditingCommands.redo.execute(editor);
        expect(model.getLineContent(1), 'Hello');
        editor.expectPosition(1, 6);

        CoreEditingCommands.redo.execute(editor);
        expect(model.getLineContent(1), 'Hello world');
        editor.expectPosition(1, 12);

        CoreEditingCommands.redo.execute(editor);
        expect(model.getLineContent(1), 'Hello world ');
        editor.expectPosition(1, 13);

        CoreEditingCommands.redo.execute(editor);
        expect(model.getLineContent(1), 'Hello world');
        editor.expectPosition(1, 12);

        CoreEditingCommands.redo.execute(editor);
        expect(model.getLineContent(1), 'Hello world');
        editor.expectPosition(1, 12);
      });
    });

    test("bug #16815:Shift+Tab doesn't go back to tabstop", () {
      final languageId = registerOnEnter(.indentOutdent);
      final model = createModel([
        '     function baz() {',
      ], languageId: languageId);

      withEditor(model, (editor) {
        editor.moveTo(1, 6);
        editor.expectSelection(1, 6, 1, 6);

        CoreEditingCommands.outdent.execute(editor);
        expect(model.getLineContent(1), '    function baz() {');
        editor.expectSelection(1, 5, 1, 5);
      });
    });

    test("Bug #18293:[regression][editor] Can't outdent whitespace line", () {
      usingCursor(['      '], (editor, model) {
        editor.moveTo(1, 7);
        editor.expectSelection(1, 7, 1, 7);

        CoreEditingCommands.outdent.execute(editor);
        expect(model.getLineContent(1), '    ');
        editor.expectSelection(1, 5, 1, 5);
      });
    });

    test('issue #95591: Unindenting moves cursor to beginning of line', () {
      usingCursor(['        '], options: EditorOptions(useTabStops: false), (
        editor,
        model,
      ) {
        editor.moveTo(1, 9);
        editor.expectSelection(1, 9, 1, 9);

        CoreEditingCommands.outdent.execute(editor);
        expect(model.getLineContent(1), '    ');
        editor.expectSelection(1, 5, 1, 5);
      });
    });

    test('Bug #16657: [editor] Tab on empty line of zero indentation moves cursor to position (1,1)', () {
      usingCursor(
        [
          'function baz() {',
          '\tfunction hello() { // something here',
          '\t',
          '',
          '\t}',
          '}',
          '',
        ],
        insertSpaces: false,
        (editor, model) {
          editor.moveTo(7, 1);
          editor.expectSelection(7, 1, 7, 1);

          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(7), '\t');
          editor.expectSelection(7, 2, 7, 2);
        },
      );
    });

    test("bug #16740: [editor] Cut line doesn't quite cut the last line", () {
      // Part 1 => there is text on the last line
      usingCursor(['asdasd', 'qwerty'], (editor, model) {
        editor.moveTo(2, 1);
        editor.expectSelection(2, 1, 2, 1);

        editor.viewModel.cut();
        expect(model.lineCount, 1);
        expect(model.getLineContent(1), 'asdasd');
      });

      // Part 2 => there is no text on the last line
      usingCursor(['asdasd', ''], (editor, model) {
        editor.moveTo(2, 1);
        editor.expectSelection(2, 1, 2, 1);

        editor.viewModel.cut();
        expect(model.lineCount, 1);
        expect(model.getLineContent(1), 'asdasd');

        editor.viewModel.cut();
        expect(model.lineCount, 1);
        expect(model.getLineContent(1), '');
      });
    });

    test('issue #128602: When cutting multiple lines (ctrl x), the last line will not be erased', () {
      usingCursor(['a1', 'a2', 'a3'], (editor, model) {
        editor.selections = const [
          Selection(1, 1, 1, 1),
          Selection(2, 1, 2, 1),
          Selection(3, 1, 3, 1),
        ];

        editor.viewModel.cut();
        expect(model.lineCount, 1);
        expect(model.getLineContent(1), '');
      });
    });

    test('Bug #11476: Double bracket surrounding + undo is broken', () {
      usingCursor(['hello'], languageId: _kSurrounding, (editor, model) {
        editor.moveTo(1, 3);
        editor.moveTo(1, 5, select: true);
        editor.expectSelection(1, 3, 1, 5);

        editor.type('(');
        editor.expectSelection(1, 4, 1, 6);

        editor.type('(');
        editor.expectSelection(1, 5, 1, 7);
      });
    });

    test('issue #206774: SurroundSelectionCommand with empty charAfterSelection should not throw', () {
      // This test reproduces the issue where SurroundSelectionCommand throws when charAfterSelection is empty
      // The problem is that addTrackedEditOperation ignores empty strings, causing computeCursorState to fail
      // when trying to access inverseEditOperations[1].range (which is undefined)

      usingCursor(['hello world'], languageId: _kEmptyClosing, (editor, model) {
        // Select "hello"
        editor.moveTo(1, 1);
        editor.moveTo(1, 6, select: true);
        editor.expectSelection(1, 1, 1, 6);

        // Type < which should surround with '<' and empty string
        // This reproduces the crash where charAfterSelection is empty
        editor.type('<');

        // Test passes if we don't crash - the exact cursor position depends on the fix
        // The main issue is that computeCursorState fails when charAfterSelection is empty
        expect(model.getValue(), '<hello world');
      });
    });

    test('issue #1140: Backspace stops prematurely', () {
      usingCursor(['function baz() {', '  return 1;', '};'], (editor, model) {
        editor.moveTo(3, 2);
        editor.moveTo(1, 14, select: true);
        editor.expectSelection(3, 2, 1, 14);

        CoreEditingCommands.deleteLeft.execute(editor);
        editor.expectSelection(1, 14, 1, 14);
        expect(model.lineCount, 1);
        expect(model.getLineContent(1), 'function baz(;');
      });
    });

    test('issue #10212: Pasting entire line does not replace selection', () {
      usingCursor(['line1', 'line2'], (editor, model) {
        editor.moveTo(2, 1);
        editor.moveTo(2, 6, select: true);

        editor.viewModel.paste('line1\n', pasteOnNewLine: true);

        expect(model.getLineContent(1), 'line1');
        expect(model.getLineContent(2), 'line1');
        expect(model.getLineContent(3), '');
      });
    });

    test('issue #74722: Pasting whole line does not replace selection', () {
      usingCursor(['line1', 'line sel 2', 'line3'], (editor, model) {
        editor.selections = const [Selection(2, 6, 2, 9)];

        editor.viewModel.paste('line1\n', pasteOnNewLine: true);

        expect(model.getLineContent(1), 'line1');
        expect(model.getLineContent(2), 'line line1');
        expect(model.getLineContent(3), ' 2');
        expect(model.getLineContent(4), 'line3');
      });
    });

    test(
      'issue #4996: Multiple cursor paste pastes contents of all cursors',
      () {
        usingCursor(['line1', 'line2', 'line3'], (editor, model) {
          editor.selections = const [
            Selection(1, 1, 1, 1),
            Selection(2, 1, 2, 1),
          ];

          editor.viewModel.paste(
            'a\nb\nc\nd',
            multicursorText: ['a\nb', 'c\nd'],
          );

          expect(
            model.getValue(),
            ['a', 'bline1', 'c', 'dline2', 'line3'].join('\n'),
          );
        });
      },
    );

    for (final (name, text, selections, pastedText, expected) in const [
      (
        'issue #16155: Paste into multiple cursors has edge case when number of lines equals number of cursors - 1',
        ['test', 'test', 'test', 'test'],
        [
          Selection(1, 1, 1, 5),
          Selection(2, 1, 2, 5),
          Selection(3, 1, 3, 5),
          Selection(4, 1, 4, 5),
        ],
        'aaa\nbbb\nccc\n',
        [
          'aaa',
          'bbb',
          'ccc',
          '',
          'aaa',
          'bbb',
          'ccc',
          '',
          'aaa',
          'bbb',
          'ccc',
          '',
          'aaa',
          'bbb',
          'ccc',
          '',
        ],
      ),
      (
        "issue #43722: Multiline paste doesn't work anymore",
        ['test', 'test', 'test', 'test'],
        [
          Selection(1, 1, 1, 5),
          Selection(2, 1, 2, 5),
          Selection(3, 1, 3, 5),
          Selection(4, 1, 4, 5),
        ],
        'aaa\r\nbbb\r\nccc\r\nddd\r\n',
        ['aaa', 'bbb', 'ccc', 'ddd'],
      ),
      (
        'issue #46440: (1) Pasting a multi-line selection pastes entire selection into every insertion point',
        ['line1', 'line2', 'line3'],
        [Selection(1, 1, 1, 1), Selection(2, 1, 2, 1), Selection(3, 1, 3, 1)],
        'a\nb\nc',
        ['aline1', 'bline2', 'cline3'],
      ),
      (
        'issue #46440: (2) Pasting a multi-line selection pastes entire selection into every insertion point',
        ['line1', 'line2', 'line3'],
        [Selection(1, 1, 1, 1), Selection(2, 1, 2, 1), Selection(3, 1, 3, 1)],
        'a\nb\nc\n',
        ['aline1', 'bline2', 'cline3'],
      ),
    ]) {
      test(name, () {
        usingCursor(text, (editor, model) {
          editor.selections = selections;

          editor.viewModel.paste(pastedText);

          expect(model.getValue(), expected.join('\n'));
        });
      });
    }

    test('issue #256039: paste from multiple cursors with empty selections and multiCursorPaste full', () {
      usingCursor(
        ['line1', 'line2', 'line3'],
        options: EditorOptions(multiCursorPaste: .full),
        (editor, model) {
          // 2 cursors on lines 1 and 2
          editor.selections = const [
            Selection(1, 1, 1, 1),
            Selection(2, 1, 2, 1),
          ];

          editor.viewModel.paste(
            'line1\nline2\n',
            pasteOnNewLine: true,
            multicursorText: ['line1\n', 'line2\n'],
          );

          // Each cursor gets its respective line
          expect(
            model.getValue(),
            ['line1', 'line1', 'line2', 'line2', 'line3'].join('\n'),
          );
        },
      );
    });

    test('issue #3071: Investigate why undo stack gets corrupted', () {
      usingCursor(['some lines', 'and more lines', 'just some text'], (
        editor,
        model,
      ) {
        editor.moveTo(1, 1);
        editor.moveTo(3, 4, select: true);

        var isFirst = true;
        final disposable = model.onDidChangeContent.listen((_) {
          if (isFirst) {
            isFirst = false;
            editor.type('\t');
          }
        });

        CoreEditingCommands.tab.execute(editor);
        expect(model.getValue(), ['\t just some text'].join('\n'));

        CoreEditingCommands.undo.execute(editor);
        expect(
          model.getValue(),
          [
            '    some lines',
            '    and more lines',
            '    just some text',
          ].join('\n'),
        );

        CoreEditingCommands.undo.execute(editor);
        expect(
          model.getValue(),
          ['some lines', 'and more lines', 'just some text'].join('\n'),
        );

        CoreEditingCommands.undo.execute(editor);
        expect(
          model.getValue(),
          ['some lines', 'and more lines', 'just some text'].join('\n'),
        );

        disposable.dispose();
      });
    });

    test(
      'issue #12950: Cannot Double Click To Insert Emoji Using OSX Emoji Panel',
      () {
        usingCursor(['some lines', 'and more lines', 'just some text'], (
          editor,
          model,
        ) {
          editor.moveTo(3, 1);

          editor.type('😍');

          expect(
            model.getValue(),
            ['some lines', 'and more lines', '😍just some text'].join('\n'),
          );
        });
      },
    );

    test(
      'issue #3463: pressing tab adds spaces, but not as many as for a tab',
      () {
        usingCursor(
          ['function a() {', '\tvar a = {', '\t\tx: 3', '\t};', '}'],
          (editor, model) {
            editor.moveTo(3, 2);
            CoreEditingCommands.tab.execute(editor);
            expect(model.getLineContent(3), '\t    \tx: 3');
          },
        );
      },
    );

    test('issue #4312: trying to type a tab character over a sequence of spaces results in unexpected behaviour', () {
      usingCursor(
        [
          'var foo = 123;       // this is a comment',
          'var bar = 4;       // another comment',
        ],
        insertSpaces: false,
        (editor, model) {
          editor.moveTo(1, 15);
          editor.moveTo(1, 22, select: true);
          CoreEditingCommands.tab.execute(editor);
          expect(
            model.getLineContent(1),
            'var foo = 123;\t// this is a comment',
          );
        },
      );
    });

    test('issue #832: word right', () {
      usingCursor(['   /* Just some   more   text a+= 3 +5-3 + 7 */  '], (
        editor,
        model,
      ) {
        editor.moveTo(1, 1);

        void assertWordRight(int column, int expectedColumn) {
          final command = column == 1
              ? CoreNavigationCommands.wordSelect
              : CoreNavigationCommands.wordSelectDrag;
          command.execute(
            editor,
            MoveToArguments(position: Position(1, column)),
          );
          expect(editor.selection.startColumn, 1, reason: 'TEST FOR $column');
          expect(
            editor.selection.endColumn,
            expectedColumn,
            reason: 'TEST FOR $column',
          );
        }

        assertWordRight(1, '   '.length + 1);
        assertWordRight(2, '   '.length + 1);
        assertWordRight(3, '   '.length + 1);
        assertWordRight(4, '   '.length + 1);
        assertWordRight(5, '   /'.length + 1);
        assertWordRight(6, '   /*'.length + 1);
        assertWordRight(7, '   /* '.length + 1);
        assertWordRight(8, '   /* Just'.length + 1);
        assertWordRight(9, '   /* Just'.length + 1);
        assertWordRight(10, '   /* Just'.length + 1);
        assertWordRight(11, '   /* Just'.length + 1);
        assertWordRight(12, '   /* Just '.length + 1);
        assertWordRight(13, '   /* Just some'.length + 1);
        assertWordRight(14, '   /* Just some'.length + 1);
        assertWordRight(15, '   /* Just some'.length + 1);
        assertWordRight(16, '   /* Just some'.length + 1);
        assertWordRight(17, '   /* Just some '.length + 1);
        assertWordRight(18, '   /* Just some  '.length + 1);
        assertWordRight(19, '   /* Just some   '.length + 1);
        assertWordRight(20, '   /* Just some   more'.length + 1);
        assertWordRight(21, '   /* Just some   more'.length + 1);
        assertWordRight(22, '   /* Just some   more'.length + 1);
        assertWordRight(23, '   /* Just some   more'.length + 1);
        assertWordRight(24, '   /* Just some   more '.length + 1);
        assertWordRight(25, '   /* Just some   more  '.length + 1);
        assertWordRight(26, '   /* Just some   more   '.length + 1);
        assertWordRight(27, '   /* Just some   more   text'.length + 1);
        assertWordRight(28, '   /* Just some   more   text'.length + 1);
        assertWordRight(29, '   /* Just some   more   text'.length + 1);
        assertWordRight(30, '   /* Just some   more   text'.length + 1);
        assertWordRight(31, '   /* Just some   more   text '.length + 1);
        assertWordRight(32, '   /* Just some   more   text a'.length + 1);
        assertWordRight(33, '   /* Just some   more   text a+'.length + 1);
        assertWordRight(34, '   /* Just some   more   text a+='.length + 1);
        assertWordRight(35, '   /* Just some   more   text a+= '.length + 1);
        assertWordRight(36, '   /* Just some   more   text a+= 3'.length + 1);
        assertWordRight(37, '   /* Just some   more   text a+= 3 '.length + 1);
        assertWordRight(38, '   /* Just some   more   text a+= 3 +'.length + 1);
        assertWordRight(
          39,
          '   /* Just some   more   text a+= 3 +5'.length + 1,
        );
        assertWordRight(
          40,
          '   /* Just some   more   text a+= 3 +5-'.length + 1,
        );
        assertWordRight(
          41,
          '   /* Just some   more   text a+= 3 +5-3'.length + 1,
        );
        assertWordRight(
          42,
          '   /* Just some   more   text a+= 3 +5-3 '.length + 1,
        );
        assertWordRight(
          43,
          '   /* Just some   more   text a+= 3 +5-3 +'.length + 1,
        );
        assertWordRight(
          44,
          '   /* Just some   more   text a+= 3 +5-3 + '.length + 1,
        );
        assertWordRight(
          45,
          '   /* Just some   more   text a+= 3 +5-3 + 7'.length + 1,
        );
        assertWordRight(
          46,
          '   /* Just some   more   text a+= 3 +5-3 + 7 '.length + 1,
        );
        assertWordRight(
          47,
          '   /* Just some   more   text a+= 3 +5-3 + 7 *'.length + 1,
        );
        assertWordRight(
          48,
          '   /* Just some   more   text a+= 3 +5-3 + 7 */'.length + 1,
        );
        assertWordRight(
          49,
          '   /* Just some   more   text a+= 3 +5-3 + 7 */ '.length + 1,
        );
        assertWordRight(
          50,
          '   /* Just some   more   text a+= 3 +5-3 + 7 */  '.length + 1,
        );
      });
    });

    test(
      'issue #33788: Wrong cursor position when double click to select a word',
      () {
        usingCursor(['Just some text'], (editor, model) {
          CoreNavigationCommands.wordSelect.execute(
            editor,
            const MoveToArguments(position: Position(1, 8)),
          );
          expect(editor.selection, const Selection(1, 6, 1, 10));

          CoreNavigationCommands.wordSelectDrag.execute(
            editor,
            const MoveToArguments(position: Position(1, 8)),
          );
          expect(editor.selection, const Selection(1, 6, 1, 10));
        });
      },
    );

    test('issue #12887: Double-click highlighting separating white space', () {
      usingCursor(['abc def'], (editor, model) {
        CoreNavigationCommands.wordSelect.execute(
          editor,
          const MoveToArguments(position: Position(1, 5)),
        );
        expect(editor.selection, const Selection(1, 5, 1, 8));
      });
    });

    test('Double-click on punctuation should select the character, not adjacent space', () {
      usingCursor(['// a b c 1 2 3 ~ ! @ # \$ % ^ & * ( ) _ + \\ /'], (
        editor,
        model,
      ) {
        // Test double-click on '@' at position 20
        CoreNavigationCommands.wordSelect.execute(
          editor,
          const MoveToArguments(position: Position(1, 20)),
        );
        expect(
          editor.selection,
          const Selection(1, 20, 1, 21),
          reason: 'Should select @ character',
        );

        // Test double-click on '#' at position 22
        CoreNavigationCommands.wordSelect.execute(
          editor,
          const MoveToArguments(position: Position(1, 22)),
        );
        expect(
          editor.selection,
          const Selection(1, 22, 1, 23),
          reason: 'Should select # character',
        );

        // Test double-click on '!' at position 18
        CoreNavigationCommands.wordSelect.execute(
          editor,
          const MoveToArguments(position: Position(1, 18)),
        );
        expect(
          editor.selection,
          const Selection(1, 18, 1, 19),
          reason: 'Should select ! character',
        );

        // Test double-click on first '/' in '//' at position 1
        CoreNavigationCommands.wordSelect.execute(
          editor,
          const MoveToArguments(position: Position(1, 1)),
        );
        expect(
          editor.selection,
          const Selection(1, 1, 1, 3),
          reason: 'Should select // token',
        );

        // Test double-click on second '/' in '//' at position 2
        CoreNavigationCommands.wordSelect.execute(
          editor,
          const MoveToArguments(position: Position(1, 2)),
        );
        expect(
          editor.selection,
          const Selection(1, 1, 1, 3),
          reason: 'Should select // token',
        );

        // Test double-click on '\' at position 42
        CoreNavigationCommands.wordSelect.execute(
          editor,
          const MoveToArguments(position: Position(1, 42)),
        );
        expect(
          editor.selection,
          const Selection(1, 42, 1, 43),
          reason: 'Should select \\ character',
        );
      });
    });

    test('issue #9675: Undo/Redo adds a stop in between CHN Characters', () {
      usingCursor([], (editor, model) {
        editor.expectPosition(1, 1);

        // Typing sennsei in Japanese - Hiragana
        editor.type('ｓ');
        editor.compositionType('せ', 1, 0, 0);
        editor.compositionType('せｎ', 1, 0, 0);
        editor.compositionType('せん', 2, 0, 0);
        editor.compositionType('せんｓ', 2, 0, 0);
        editor.compositionType('せんせ', 3, 0, 0);
        editor.compositionType('せんせ', 3, 0, 0);
        editor.compositionType('せんせい', 3, 0, 0);
        editor.compositionType('せんせい', 4, 0, 0);
        editor.compositionType('せんせい', 4, 0, 0);
        editor.compositionType('せんせい', 4, 0, 0);

        expect(model.getLineContent(1), 'せんせい');
        editor.expectPosition(1, 5);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(1), '');
        editor.expectPosition(1, 1);
      });
    });

    test(
      'issue #23983: Calling model.setEOL does not reset cursor position',
      () {
        usingCursor(['first line', 'second line'], (editor, model) {
          model.setEol(.crlf);

          editor.selections = const [Selection(2, 2, 2, 2)];
          model.setEol(.lf);

          editor.expectSelection(2, 2, 2, 2);
        });
      },
    );

    test('issue #23983: Calling model.setValue() resets cursor position', () {
      usingCursor(['first line', 'second line'], (editor, model) {
        model.setEol(.crlf);

        editor.selections = const [Selection(2, 2, 2, 2)];
        model.setValue(
          [
            'different first line',
            'different second line',
            'new third line',
          ].join('\n'),
        );

        editor.expectSelection(1, 1, 1, 1);
      });
    });

    EditorOptions wrapAt(int column, {bool stickyTabStops = false}) =>
        EditorOptions(
          wordWrap: .wordWrapColumn,
          wordWrapColumn: column,
          stickyTabStops: stickyTabStops,
        );

    test('issue #36740: wordwrap creates an extra step / character at the wrapping point', () {
      // a single model line => 4 view lines
      withTestCodeEditor(
        'Lorem ipsum dolor sit amet consectetur adipiscing elit',
        options: wrapAt(16),
        (editor) {
          editor.selection = const Selection(1, 7, 1, 7);
          // The last one moves to view line 2.
          for (var column = 8; column <= 14; column++) {
            editor
              ..moveRight()
              ..expectPosition(1, column);
          }
          // moving back to view line 1
          editor
            ..moveLeft()
            ..expectPosition(1, 13)
            ..moveLeft()
            ..expectPosition(1, 12);
        },
      );
    });

    test(
      'issue #110376: multiple selections with wordwrap behave differently',
      () {
        // a single model line => 4 view lines
        withTestCodeEditor(
          'just a sentence. just a sentence. just a sentence.',
          options: wrapAt(25),
          (editor) {
            const selections = [
              Selection(1, 1, 1, 16),
              Selection(1, 18, 1, 33),
              Selection(1, 35, 1, 50),
            ];
            editor
              ..selections = selections
              ..moveLeft()
              ..expectSelections(const [
                Selection(1, 1, 1, 1),
                Selection(1, 18, 1, 18),
                Selection(1, 35, 1, 35),
              ])
              ..selections = selections
              ..moveRight()
              ..expectSelections(const [
                Selection(1, 16, 1, 16),
                Selection(1, 33, 1, 33),
                Selection(1, 50, 1, 50),
              ]);
          },
        );
      },
    );

    test('issue #98320: Multi-Cursor, Wrap lines and cursorSelectRight ==> cursors out of sync', () {
      withTestCodeEditor(
        'lorem_ipsum-1993x11x13\n'
        'dolor_sit_amet-1998x04x27\n'
        'consectetur-2007x10x08\n'
        'adipiscing-2012x07x27\n'
        'elit-2015x02x27',
        options: wrapAt(16),
        (editor) {
          const columns = [13, 16, 13, 12, 6];
          List<Selection> selected(int count) => [
            for (final (i, column) in columns.indexed)
              Selection(i + 1, column, i + 1, column + count),
          ];
          editor
            ..selections = selected(0)
            ..expectSelections(selected(0));
          for (var count = 1; count <= 4; count++) {
            editor
              ..moveRight(select: true)
              ..expectSelections(selected(count));
          }
        },
      );
    });

    test('issue #41573 - delete across multiple lines does not shrink the selection when word wraps', () {
      withTestCodeEditor(
        "Authorization: 'Bearer pHKRfCTFSnGxs6akKlb9ddIXcca0sIUSZJutPHYqz7vEeHdMTMh0SGN0IGU3a0n59DXjTLRsj5EJ2u33qLNIFi9fk5XF8pK39PndLYUZhPt4QvHGLScgSkK0L4gwzkzMloTQPpKhqiikiIOvyNNSpd2o8j29NnOmdTUOKi9DVt74PD2ohKxyOrWZ6oZprTkb3eKajcpnS0LABKfaw2rmv4',",
        options: wrapAt(100),
        (editor) {
          editor
            ..moveTo(1, 43)
            ..moveTo(1, 147, select: true)
            ..expectSelection(1, 43, 1, 147)
            ..model.applyEdits(const [
              SingleEditOperation(range: Range(1, 1, 1, 43), text: ''),
            ])
            ..expectSelection(1, 1, 1, 105);
        },
      );
    });

    test(
      'issue #22717: Moving text cursor cause an incorrect position in Chinese',
      () {
        // a single model line => 4 view lines
        usingCursor(
          [
            ['一二三四五六七八九十', '12345678901234567890'].join('\n'),
          ],
          (editor, model) {
            editor.selections = const [Selection(1, 5, 1, 5)];

            editor.moveDown();
            editor.expectSelection(2, 9, 2, 9);

            editor.moveRight();
            editor.expectSelection(2, 10, 2, 10);

            editor.moveRight();
            editor.expectSelection(2, 11, 2, 11);

            editor.moveUp();
            editor.expectSelection(1, 6, 1, 6);
          },
        );
      },
    );

    test(
      'issue #112301: new stickyTabStops feature interferes with word wrap',
      () {
        withTestCodeEditor(
          'function hello() {\n'
          '        console.log(`this is a long console message`)\n'
          '}',
          options: wrapAt(32, stickyTabStops: true),
          (editor) => editor
            ..selection = const Selection(2, 31, 2, 31)
            ..moveRight()
            ..expectPosition(2, 32)
            ..moveRight()
            ..expectPosition(2, 33)
            ..moveRight()
            ..expectPosition(2, 34)
            ..moveLeft()
            ..expectPosition(2, 33)
            ..moveLeft()
            ..expectPosition(2, 32)
            ..moveLeft()
            ..expectPosition(2, 31),
        );
      },
    );

    test('issue #44805: Should not be able to undo in readonly editor', () {
      usingCursor([''], options: EditorOptions(readOnly: true), (
        editor,
        model,
      ) {
        model.pushEditOperations(
          const [Selection(1, 1, 1, 1)],
          const [
            SingleEditOperation(range: Range(1, 1, 1, 1), text: 'Hello world!'),
          ],
          (_) => const [Selection(1, 1, 1, 1)],
        );
        expect(model.getValue(eol: .lf), 'Hello world!');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), 'Hello world!');
      });
    });

    test('issue #46314: ViewModel is out of sync with Model!', () {
      final tokenizer = tokenizationRegistry.register(
        _kLanguage,
        TestTokenizationSupport(
          (_, state) => (tokens: const [], endState: state),
        ),
      );
      addTearDown(tokenizer.dispose);
      final model = createModel(['Just text'], languageId: _kLanguage);
      withEditor(model, (editor) {
        withEditor(model, (_) {
          final disposable = editor.viewModel.onEvent.listen((event) {
            if (event is CursorStateChangedEvent) {
              model.tokenization.tokenizeIfCheap(1);
            }
          });
          model.applyEdits(const [
            SingleEditOperation(range: Range(1, 1, 1, 1), text: '-'),
          ]);
          disposable.dispose();
        });
      });
    });

    test('issue #37967: problem replacing consecutive characters', () {
      usingCursor(
        ['const a = "foo";', 'const b = ""'],
        options: EditorOptions(multiCursorMergeOverlapping: false),
        (editor, model) {
          editor.selections = const [
            Selection(1, 12, 1, 12),
            Selection(1, 16, 1, 16),
            Selection(2, 12, 2, 12),
            Selection(2, 13, 2, 13),
          ];

          CoreEditingCommands.deleteLeft.execute(editor);

          editor.expectSelections(const [
            Selection(1, 11, 1, 11),
            Selection(1, 14, 1, 14),
            Selection(2, 11, 2, 11),
            Selection(2, 11, 2, 11),
          ]);

          editor.type("'");

          expect(model.getLineContent(1), "const a = 'foo';");
          expect(model.getLineContent(2), "const b = ''");
        },
      );
    });

    test("issue #15761: Cursor doesn't move in a redo operation", () {
      usingCursor(['hello'], (editor, model) {
        editor.selections = const [Selection(1, 4, 1, 4)];

        editor.executeEdits('test', const [
          SingleEditOperation(
            range: Range(1, 1, 1, 1),
            text: '*',
            forceMoveMarkers: true,
          ),
        ]);
        editor.expectSelections(const [Selection(1, 5, 1, 5)]);

        CoreEditingCommands.undo.execute(editor);
        editor.expectSelections(const [Selection(1, 4, 1, 4)]);

        CoreEditingCommands.redo.execute(editor);
        editor.expectSelections(const [Selection(1, 5, 1, 5)]);
      });
    });

    test(
      'issue #42783: API Calls with Undo Leave Cursor in Wrong Position',
      () {
        usingCursor(['ab'], (editor, model) {
          editor.selections = const [Selection(1, 1, 1, 1)];

          editor.executeEdits('test', const [
            SingleEditOperation(range: Range(1, 1, 1, 3), text: ''),
          ]);
          editor.expectSelections(const [Selection(1, 1, 1, 1)]);

          CoreEditingCommands.undo.execute(editor);
          editor.expectSelections(const [Selection(1, 1, 1, 1)]);

          editor.executeEdits('test', const [
            SingleEditOperation(range: Range(1, 1, 1, 2), text: ''),
          ]);
          editor.expectSelections(const [Selection(1, 1, 1, 1)]);
        });
      },
    );

    test('issue #85712: Paste line moves cursor to start of current line rather than start of next line', () {
      usingCursor(['abc123', ''], (editor, model) {
        editor.selections = const [Selection(2, 1, 2, 1)];
        editor.viewModel.paste('something\n', pasteOnNewLine: true);
        expect(model.getValue(), ['abc123', 'something', ''].join('\n'));
        editor.expectPosition(3, 1);
      });
    });

    for (final (name, options) in [
      ('issue #84897: Left delete behavior in some languages is changed', null),
      (
        'issue #122914: Left delete behavior in some languages is changed (useTabStops: false)',
        EditorOptions(useTabStops: false),
      ),
    ]) {
      test(name, () {
        usingCursor(['สวัสดี'], options: options, (editor, model) {
          editor.selections = const [Selection(1, 7, 1, 7)];

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), 'สวัสด');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), 'สวัส');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), 'สวั');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), 'สว');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), 'ส');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), '');
        });
      });
    }

    test('issue #99629: Emoji modifiers in text treated separately when using backspace', () {
      usingCursor(['👶🏾'], options: EditorOptions(useTabStops: false), (
        editor,
        model,
      ) {
        final len = model.getValueLength();
        editor.selections = [Selection(1, 1 + len, 1, 1 + len)];

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), '');
      });
    });

    test('issue #99629: Emoji modifiers in text treated separately when using backspace (ZWJ sequence)', () {
      usingCursor(
        ['👨‍👩🏽‍👧‍👦'],
        options: EditorOptions(useTabStops: false),
        (editor, model) {
          final len = model.getValueLength();
          editor.selections = [Selection(1, 1 + len, 1, 1 + len)];

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), '👨‍👩🏽‍👧');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), '👨‍👩🏽');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), '👨');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), '');
        },
      );
    });

    test(
      'issue #105730: move left behaves differently for multiple cursors',
      () {
        withTestCodeEditor(
          'asdfghjkl, asdfghjkl, asdfghjkl, ',
          options: wrapAt(24),
          (editor) {
            const selections = [
              Selection(1, 10, 1, 12),
              Selection(1, 21, 1, 23),
              Selection(1, 32, 1, 34),
            ];
            editor
              ..selections = selections
              ..moveLeft()
              ..expectSelections(const [
                Selection(1, 10, 1, 10),
                Selection(1, 21, 1, 21),
                Selection(1, 32, 1, 32),
              ])
              ..selections = selections
              ..moveLeft(select: true)
              ..expectSelections(const [
                Selection(1, 10, 1, 11),
                Selection(1, 21, 1, 22),
                Selection(1, 32, 1, 33),
              ]);
          },
        );
      },
    );

    test('issue #105730: move right should always skip wrap point', () {
      withTestCodeEditor(
        'asdfghjkl, asdfghjkl, asdfghjkl, \nasdfghjkl,',
        options: wrapAt(24),
        (editor) => editor
          ..selection = const Selection(1, 22, 1, 22)
          ..moveRight()
          ..moveRight()
          ..expectPosition(1, 24)
          ..selection = const Selection(1, 22, 1, 22)
          ..moveRight(select: true)
          ..moveRight(select: true)
          ..expectSelection(1, 22, 1, 24),
      );
    });

    test('move right normalizes the cursor to the next wrapped line', () {
      withTestCodeEditor(
        'text edit',
        options: EditorOptions(
          wordWrap: .wordWrapColumn,
          wordWrapColumn: 5,
          wrappingIndent: .none,
        ),
        (editor) {
          editor
            ..selection = const Selection(1, 5, 1, 5)
            ..moveRight();
          expect(
            editor.viewModel.primaryCursorState.viewState.position,
            const Position(2, 1),
          );
        },
      );
    });

    test('issue #123178: sticky tab in consecutive wrapped lines', () {
      withTestCodeEditor(
        '    aaaa        aaaa',
        options: wrapAt(8, stickyTabStops: true),
        (editor) => editor
          ..selection = const Selection(1, 9, 1, 9)
          ..moveRight()
          ..expectPosition(1, 10)
          ..moveLeft()
          ..expectPosition(1, 9),
      );
    });

    test('Cursor honors insertSpaces configuration on new line', () {
      usingCursor(
        [
          '    \tMy First Line\t ',
          '\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        (editor, model) {
          editor.moveTo(1, 21);
          editor.type('\n');
          expect(model.getLineContent(1), '    \tMy First Line\t ');
          expect(model.getLineContent(2), '        ');
        },
      );
    });

    test('Cursor honors insertSpaces configuration on tab', () {
      usingCursor(
        [
          '    \tMy First Line\t ',
          'My Second Line123',
          '    Third Line',
          '',
          '1',
        ],
        tabSize: 13,
        indentSize: 13,
        (editor, model) {
          // Tab on column 1
          CoreNavigationCommands.moveTo.execute(
            editor,
            const MoveToArguments(position: Position(2, 1)),
          );
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(2), '             My Second Line123');
          CoreEditingCommands.undo.execute(editor);

          // Tab on column 2
          expect(model.getLineContent(2), 'My Second Line123');
          CoreNavigationCommands.moveTo.execute(
            editor,
            const MoveToArguments(position: Position(2, 2)),
          );
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(2), 'M            y Second Line123');
          CoreEditingCommands.undo.execute(editor);

          // Tab on column 3
          expect(model.getLineContent(2), 'My Second Line123');
          CoreNavigationCommands.moveTo.execute(
            editor,
            const MoveToArguments(position: Position(2, 3)),
          );
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(2), 'My            Second Line123');
          CoreEditingCommands.undo.execute(editor);

          // Tab on column 4
          expect(model.getLineContent(2), 'My Second Line123');
          CoreNavigationCommands.moveTo.execute(
            editor,
            const MoveToArguments(position: Position(2, 4)),
          );
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(2), 'My           Second Line123');
          CoreEditingCommands.undo.execute(editor);

          // Tab on column 5
          expect(model.getLineContent(2), 'My Second Line123');
          CoreNavigationCommands.moveTo.execute(
            editor,
            const MoveToArguments(position: Position(2, 5)),
          );
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(2), 'My S         econd Line123');
          CoreEditingCommands.undo.execute(editor);

          // Tab on column 5
          expect(model.getLineContent(2), 'My Second Line123');
          CoreNavigationCommands.moveTo.execute(
            editor,
            const MoveToArguments(position: Position(2, 5)),
          );
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(2), 'My S         econd Line123');
          CoreEditingCommands.undo.execute(editor);

          // Tab on column 13
          expect(model.getLineContent(2), 'My Second Line123');
          CoreNavigationCommands.moveTo.execute(
            editor,
            const MoveToArguments(position: Position(2, 13)),
          );
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(2), 'My Second Li ne123');
          CoreEditingCommands.undo.execute(editor);

          // Tab on column 14
          expect(model.getLineContent(2), 'My Second Line123');
          CoreNavigationCommands.moveTo.execute(
            editor,
            const MoveToArguments(position: Position(2, 14)),
          );
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(2), 'My Second Lin             e123');
        },
      );
    });

    for (final (name, indentAction, text, expected) in const [
      (
        'Enter auto-indents with insertSpaces setting 1',
        IndentAction.indent,
        '\thello',
        '\thello\r\n        ',
      ),
      (
        'Enter auto-indents with insertSpaces setting 2',
        IndentAction.none,
        '\thello',
        '\thello\r\n    ',
      ),
      (
        'Enter auto-indents with insertSpaces setting 3',
        IndentAction.indentOutdent,
        '\thell()',
        '\thell(\r\n        \r\n    )',
      ),
    ]) {
      test(name, () {
        final languageId = registerOnEnter(indentAction);
        usingCursor([text], languageId: languageId, (editor, model) {
          editor.moveTo(1, 7);
          editor.expectSelection(1, 7, 1, 7);

          editor.type('\n');
          expect(model.getValue(eol: .crlf), expected);
        });
      });
    }

    test('issue #148256: Pressing Enter creates line with bad indent with insertSpaces: true', () {
      usingCursor(['  \t'], (editor, model) {
        editor.moveTo(1, 4);
        editor.type('\n');
        expect(model.getValue(), '  \t\n    ');
      });
    });

    test('issue #148256: Pressing Enter creates line with bad indent with insertSpaces: false', () {
      usingCursor(['  \t'], (editor, model) {
        model.updateOptions(insertSpaces: false);
        editor.moveTo(1, 4);
        editor.type('\n');
        expect(model.getValue(), '  \t\n\t');
      });
    });

    test('removeAutoWhitespace off', () {
      usingCursor(['    some  line abc  '], trimAutoWhitespace: false, (
        editor,
        model,
      ) {
        // Move cursor to the end, verify that we do not trim whitespaces if line has values
        editor.moveTo(1, model.getLineContent(1).length + 1);
        editor.type('\n');
        expect(model.getLineContent(1), '    some  line abc  ');
        expect(model.getLineContent(2), '    ');

        // Try to enter again, we should trimmed previous line
        editor.type('\n');
        expect(model.getLineContent(1), '    some  line abc  ');
        expect(model.getLineContent(2), '    ');
        expect(model.getLineContent(3), '    ');
      });
    });

    test(
      'removeAutoWhitespace on: removes only whitespace the cursor added 1',
      () {
        usingCursor(['    '], (editor, model) {
          editor.moveTo(1, model.getLineContent(1).length + 1);
          editor.type('\n');
          expect(model.getLineContent(1), '    ');
          expect(model.getLineContent(2), '    ');

          editor.type('\n');
          expect(model.getLineContent(1), '    ');
          expect(model.getLineContent(2), '');
          expect(model.getLineContent(3), '    ');
        });
      },
    );

    test('issue #115033: indent and appendText', () {
      const languageId = 'onEnterMode';
      configurations.register(
        languageId,
        LanguageConfiguration(
          onEnterRules: [
            OnEnterRule(
              beforeText: RegExp(r'.*'),
              action: const EnterAction(indentAction: .indent, appendText: 'x'),
            ),
          ],
        ),
      );
      usingCursor(['text'], languageId: languageId, (editor, model) {
        editor.moveTo(1, 5);
        editor.type('\n');
        expect(model.getLineContent(1), 'text');
        expect(model.getLineContent(2), '    x');
        editor.expectPosition(2, 6);
      });
    });

    test('issue #6862: Editor removes auto inserted indentation when formatting on type', () {
      final languageId = registerOnEnter(.indentOutdent);
      usingCursor(
        ['function foo (params: string) {}'],
        languageId: languageId,
        (editor, model) {
          editor.moveTo(1, 32);
          editor.type('\n');
          expect(model.getLineContent(1), 'function foo (params: string) {');
          expect(model.getLineContent(2), '    ');
          expect(model.getLineContent(3), '}');

          editor.viewModel.executeCommand(
            _DeleteSpaceCommand(editor.selection),
            'autoFormat',
          );
          expect(model.getLineContent(1), 'function foo(params: string) {');
          expect(model.getLineContent(2), '    ');
          expect(model.getLineContent(3), '}');
        },
      );
    });

    test(
      'removeAutoWhitespace on: removes only whitespace the cursor added 2',
      () {
        const languageId = 'testLang';
        final model = createModel([
          '    if (a) {',
          '        ',
          '',
          '',
          '    }',
        ], languageId: languageId);

        withEditor(model, (editor) {
          editor.moveTo(3, 1);
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(1), '    if (a) {');
          expect(model.getLineContent(2), '        ');
          expect(model.getLineContent(3), '    ');
          expect(model.getLineContent(4), '');
          expect(model.getLineContent(5), '    }');

          editor.moveTo(4, 1);
          CoreEditingCommands.tab.execute(editor);
          expect(model.getLineContent(1), '    if (a) {');
          expect(model.getLineContent(2), '        ');
          expect(model.getLineContent(3), '');
          expect(model.getLineContent(4), '    ');
          expect(model.getLineContent(5), '    }');

          editor.moveTo(5, model.getLineMaxColumn(5));
          editor.type('something');
          expect(model.getLineContent(1), '    if (a) {');
          expect(model.getLineContent(2), '        ');
          expect(model.getLineContent(3), '');
          expect(model.getLineContent(4), '');
          expect(model.getLineContent(5), '    }something');
        });
      },
    );

    test('removeAutoWhitespace on: test 1', () {
      usingCursor(['    some  line abc  '], (editor, model) {
        // Move cursor to the end, verify that we do not trim whitespaces if line has values
        editor.moveTo(1, model.getLineContent(1).length + 1);
        editor.type('\n');
        expect(model.getLineContent(1), '    some  line abc  ');
        expect(model.getLineContent(2), '    ');

        // Try to enter again, we should trimmed previous line
        editor.type('\n');
        expect(model.getLineContent(1), '    some  line abc  ');
        expect(model.getLineContent(2), '');
        expect(model.getLineContent(3), '    ');

        // More whitespaces
        CoreEditingCommands.tab.execute(editor);
        expect(model.getLineContent(1), '    some  line abc  ');
        expect(model.getLineContent(2), '');
        expect(model.getLineContent(3), '        ');

        // Enter and verify that trimmed again
        editor.type('\n');
        expect(model.getLineContent(1), '    some  line abc  ');
        expect(model.getLineContent(2), '');
        expect(model.getLineContent(3), '');
        expect(model.getLineContent(4), '        ');

        // Trimmed if we will keep only text
        editor.moveTo(1, 5);
        editor.type('\n');
        expect(model.getLineContent(1), '    ');
        expect(model.getLineContent(2), '    some  line abc  ');
        expect(model.getLineContent(3), '');
        expect(model.getLineContent(4), '');
        expect(model.getLineContent(5), '');

        // Trimmed if we will keep only text by selection
        editor.moveTo(2, 5);
        editor.moveTo(3, 1, select: true);
        editor.type('\n');
        expect(model.getLineContent(1), '    ');
        expect(model.getLineContent(2), '    ');
        expect(model.getLineContent(3), '    ');
        expect(model.getLineContent(4), '');
        expect(model.getLineContent(5), '');
      });
    });

    test('issue #15118: remove auto whitespace when pasting entire line', () {
      usingCursor(
        [
          '    function f() {',
          "        // I'm gonna copy this line",
          '        return 3;',
          '    }',
        ],
        (editor, model) {
          editor.moveTo(3, model.getLineMaxColumn(3));
          editor.type('\n');

          expect(
            model.getValue(),
            [
              '    function f() {',
              "        // I'm gonna copy this line",
              '        return 3;',
              '        ',
              '    }',
            ].join('\n'),
          );
          editor.expectPosition(4, model.getLineMaxColumn(4));

          editor.viewModel.paste(
            "        // I'm gonna copy this line\n",
            pasteOnNewLine: true,
          );
          expect(
            model.getValue(),
            [
              '    function f() {',
              "        // I'm gonna copy this line",
              '        return 3;',
              "        // I'm gonna copy this line",
              '',
              '    }',
            ].join('\n'),
          );
          editor.expectPosition(5, 1);
        },
      );
    });

    test('issue #40695: maintain cursor position when copying lines using ctrl+c, ctrl+v', () {
      usingCursor(
        [
          '    function f() {',
          "        // I'm gonna copy this line",
          '        // Another line',
          '        return 3;',
          '    }',
        ],
        (editor, model) {
          editor.selections = const [Selection(4, 10, 4, 10)];
          editor.viewModel.paste(
            "        // I'm gonna copy this line\n",
            pasteOnNewLine: true,
          );

          expect(
            model.getValue(),
            [
              '    function f() {',
              "        // I'm gonna copy this line",
              '        // Another line',
              "        // I'm gonna copy this line",
              '        return 3;',
              '    }',
            ].join('\n'),
          );
          editor.expectPosition(5, 10);
        },
      );
    });

    test('UseTabStops is off', () {
      usingCursor(
        ['    x', '        a    ', '    '],
        options: EditorOptions(useTabStops: false),
        (editor, model) {
          // DeleteLeft removes just one whitespace
          editor.moveTo(2, 9);
          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(2), '       a    ');
        },
      );
    });

    test('Backspace removes whitespaces with tab size', () {
      usingCursor(
        [' \t \t     x', '        a    ', '    '],
        options: EditorOptions(useTabStops: true),
        (editor, model) {
          // DeleteLeft does not remove tab size, because some text exists before
          editor.moveTo(2, model.getLineContent(2).length + 1);
          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(2), '        a   ');

          // DeleteLeft removes tab size = 4
          editor.moveTo(2, 9);
          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(2), '    a   ');

          // DeleteLeft removes tab size = 4
          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(2), 'a   ');

          // Undo DeleteLeft - get us back to original indentation
          CoreEditingCommands.undo.execute(editor);
          expect(model.getLineContent(2), '        a   ');

          // Nothing is broken when cursor is in (1,1)
          editor.moveTo(1, 1);
          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(1), ' \t \t     x');

          // DeleteLeft stops at tab stops even in mixed whitespace case
          editor.moveTo(1, 10);
          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(1), ' \t \t    x');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(1), ' \t \tx');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(1), ' \tx');

          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(1), 'x');

          // DeleteLeft on last line
          editor.moveTo(3, model.getLineContent(3).length + 1);
          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(3), '');

          // DeleteLeft with removing new line symbol
          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getValue(eol: .lf), 'x\n        a   ');

          // In case of selection DeleteLeft only deletes selected text
          editor.moveTo(2, 3);
          editor.moveTo(2, 4, select: true);
          CoreEditingCommands.deleteLeft.execute(editor);
          expect(model.getLineContent(2), '       a   ');
        },
      );
    });

    test('PR #5423: Auto indent + undo + redo is funky', () {
      usingCursor([''], insertSpaces: false, (editor, model) {
        editor.type('\n');
        expect(model.getValue(eol: .lf), '\n');

        CoreEditingCommands.tab.execute(editor);
        expect(model.getValue(eol: .lf), '\n\t');

        editor.type('y');
        expect(model.getValue(eol: .lf), '\n\ty');

        editor.type('\n');
        expect(model.getValue(eol: .lf), '\n\ty\n\t');

        editor.type('x', kProgramSource);
        expect(model.getValue(eol: .lf), '\n\ty\n\tx');

        CoreNavigationCommands.cursorLeft.execute(editor);
        expect(model.getValue(eol: .lf), '\n\ty\n\tx');

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), '\n\ty\nx');

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), '\n\tyx');

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), '\n\tx');

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), '\nx');

        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getValue(eol: .lf), 'x');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), '\nx');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), '\n\ty\nx');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), '\n\ty\n\tx');

        CoreEditingCommands.redo.execute(editor);
        expect(model.getValue(eol: .lf), '\n\ty\nx');

        CoreEditingCommands.redo.execute(editor);
        expect(model.getValue(eol: .lf), '\nx');

        CoreEditingCommands.redo.execute(editor);
        expect(model.getValue(eol: .lf), 'x');
      });
    });

    test('issue #90973: Undo brings back model alternative version', () {
      usingCursor([''], insertSpaces: false, (editor, model) {
        final beforeVersion = model.versionId;
        final beforeAltVersion = model.alternativeVersionId;
        editor.type('Hello');
        CoreEditingCommands.undo.execute(editor);
        final afterVersion = model.versionId;
        final afterAltVersion = model.alternativeVersionId;

        expect(afterVersion, isNot(beforeVersion));
        expect(beforeAltVersion, afterAltVersion);
      });
    });

    test('Enter honors increaseIndentPattern', () {
      usingCursor(
        ['if (true) {', '\tif (true) {'],
        languageId: _kIndentRules,
        insertSpaces: false,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          editor.moveTo(1, 12);
          editor.expectSelection(1, 12, 1, 12);

          editor.type('\n');
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectSelection(2, 2, 2, 2);

          editor.moveTo(3, 13);
          editor.expectSelection(3, 13, 3, 13);

          editor.type('\n');
          editor.expectSelection(4, 3, 4, 3);
        },
      );
    });

    test('Type honors decreaseIndentPattern', () {
      usingCursor(
        ['if (true) {', '\t'],
        languageId: _kIndentRules,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          editor.moveTo(2, 2);
          editor.expectSelection(2, 2, 2, 2);

          editor.type('}');
          editor.expectSelection(2, 2, 2, 2);
          expect(model.getLineContent(2), '}');
        },
      );
    });

    test('Enter honors unIndentedLinePattern', () {
      usingCursor(
        ['if (true) {', '\t\t\treturn true'],
        languageId: _kIndentRules,
        insertSpaces: false,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          editor.moveTo(2, 15);
          editor.expectSelection(2, 15, 2, 15);

          editor.type('\n');
          editor.expectSelection(3, 2, 3, 2);
        },
      );
    });

    test('Enter honors indentNextLinePattern', () {
      usingCursor(
        ['if (true)', '\treturn true;', 'if (true)', '\t\t\t\treturn true'],
        languageId: _kIndentRules,
        insertSpaces: false,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          editor.moveTo(2, 14);
          editor.expectSelection(2, 14, 2, 14);

          editor.type('\n');
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectSelection(3, 1, 3, 1);

          editor.moveTo(5, 16);
          editor.expectSelection(5, 16, 5, 16);

          editor.type('\n');
          editor.expectSelection(6, 2, 6, 2);
        },
      );
    });

    test('Enter honors indentNextLinePattern 2', () {
      usingCursor(
        ['if (true)', '\tif (true)'],
        languageId: _kIndentRules,
        insertSpaces: false,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          editor.moveTo(2, 11);
          editor.expectSelection(2, 11, 2, 11);

          editor.type('\n');
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectSelection(3, 3, 3, 3);

          editor.type('console.log();');
          editor.type('\n');
          editor.expectSelection(4, 1, 4, 1);
        },
      );
    });

    test('Enter honors intential indent', () {
      usingCursor(
        ['if (true) {', '\tif (true) {', 'return true;', '}}'],
        languageId: _kIndentRules,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          editor.moveTo(3, 13);
          editor.expectSelection(3, 13, 3, 13);

          editor.type('\n');
          editor.expectSelection(4, 1, 4, 1);
          expect(model.getLineContent(3), 'return true;');
        },
      );
    });

    test('Enter supports selection 1', () {
      usingCursor(
        ['if (true) {', '\tif (true) {', '\t\treturn true;', '\t}a}'],
        languageId: _kIndentRules,
        insertSpaces: false,
        (editor, model) {
          editor.moveTo(4, 3);
          editor.moveTo(4, 4, select: true);
          editor.expectSelection(4, 3, 4, 4);

          editor.type('\n');
          editor.expectSelection(5, 1, 5, 1);
          expect(model.getLineContent(4), '\t}');
        },
      );
    });

    test('Enter supports selection 2', () {
      usingCursor(
        ['if (true) {', '\tif (true) {'],
        languageId: _kIndentRules,
        insertSpaces: false,
        (editor, model) {
          editor.moveTo(2, 12);
          editor.moveTo(2, 13, select: true);
          editor.expectSelection(2, 12, 2, 13);

          editor.type('\n');
          editor.expectSelection(3, 3, 3, 3);

          editor.type('\n');
          editor.expectSelection(4, 3, 4, 3);
        },
      );
    });

    test('Enter honors tabSize and insertSpaces 1', () {
      usingCursor(['if (true) {', '\tif (true) {'], languageId: _kIndentRules, (
        editor,
        model,
      ) {
        editor.moveTo(1, 12);
        editor.expectSelection(1, 12, 1, 12);

        editor.type('\n');
        editor.expectSelection(2, 5, 2, 5);

        model.tokenization.forceTokenization(model.lineCount);

        editor.moveTo(3, 13);
        editor.expectSelection(3, 13, 3, 13);

        editor.type('\n');
        editor.expectSelection(4, 9, 4, 9);
      });
    });

    for (final (name, insertSpaces, firstExpected, secondExpected) in const [
      (
        'Enter honors tabSize and insertSpaces 2',
        null,
        Selection(2, 5, 2, 5),
        Selection(4, 9, 4, 9),
      ),
      (
        'Enter honors tabSize and insertSpaces 3',
        false,
        Selection(2, 2, 2, 2),
        Selection(4, 3, 4, 3),
      ),
    ]) {
      test(name, () {
        usingCursor(
          ['if (true) {', '    if (true) {'],
          languageId: _kIndentRules,
          insertSpaces: insertSpaces,
          (editor, model) {
            editor.moveTo(1, 12);
            editor.expectSelection(1, 12, 1, 12);

            editor.type('\n');
            model.tokenization.forceTokenization(model.lineCount);
            editor.expectSelections([firstExpected]);

            editor.moveTo(3, 16);
            editor.expectSelection(3, 16, 3, 16);

            editor.type('\n');
            expect(model.getLineContent(3), '    if (true) {');
            editor.expectSelections([secondExpected]);
          },
        );
      });
    }

    test('Enter supports intentional indentation', () {
      usingCursor(
        [
          '\tif (true) {',
          '\t\tswitch(true) {',
          '\t\t\tcase true:',
          '\t\t\t\tbreak;',
          '\t\t}',
          '\t}',
        ],
        languageId: _kIndentRules,
        insertSpaces: false,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          editor.moveTo(5, 4);
          editor.expectSelection(5, 4, 5, 4);

          editor.type('\n');
          expect(model.getLineContent(5), '\t\t}');
          editor.expectSelection(6, 3, 6, 3);
        },
      );
    });

    for (final (
          name,
          text,
          insertSpaces,
          column,
          expectedSelection,
          expectedLine,
        )
        in const [
          (
            'Enter should not adjust cursor position when press enter in the middle of a line 1',
            ['if (true) {', '\tif (true) {', '\t\treturn true;', '\t}a}'],
            false,
            9,
            Selection(4, 3, 4, 3),
            '\t\t true;',
          ),
          (
            'Enter should not adjust cursor position when press enter in the middle of a line 2',
            ['if (true) {', '\tif (true) {', '\t\treturn true;', '\t}a}'],
            false,
            3,
            Selection(4, 3, 4, 3),
            '\t\treturn true;',
          ),
          (
            'Enter should not adjust cursor position when press enter in the middle of a line 3',
            ['if (true) {', '  if (true) {', '    return true;', '  }a}'],
            null,
            11,
            Selection(4, 5, 4, 5),
            '     true;',
          ),
        ]) {
      test(name, () {
        usingCursor(
          text,
          languageId: _kIndentRules,
          insertSpaces: insertSpaces,
          (editor, model) {
            editor.moveTo(3, column);
            editor.expectSelection(3, column, 3, column);

            editor.type('\n');
            editor.expectSelections([expectedSelection]);
            expect(model.getLineContent(4), expectedLine);
          },
        );
      });
    }

    for (final (name, text, column, expectedSelection, expectedLine) in const [
      (
        'Enter should adjust cursor position when press enter in the middle of leading whitespaces 1',
        ['if (true) {', '\tif (true) {', '\t\treturn true;', '\t}a}'],
        2,
        Selection(4, 2, 4, 2),
        '\t\treturn true;',
      ),
      (
        'Enter should adjust cursor position when press enter in the middle of leading whitespaces 2',
        ['\tif (true) {', '\t\tif (true) {', '\t    \treturn true;', '\t\t}a}'],
        4,
        Selection(4, 3, 4, 3),
        '\t\t\treturn true;',
      ),
    ]) {
      test(name, () {
        usingCursor(text, languageId: _kIndentRules, insertSpaces: false, (
          editor,
          model,
        ) {
          editor.moveTo(3, column);
          editor.expectSelection(3, column, 3, column);

          editor.type('\n');
          editor.expectSelections([expectedSelection]);
          expect(model.getLineContent(4), expectedLine);

          editor.moveTo(4, 1);
          editor.expectSelection(4, 1, 4, 1);

          editor.type('\n');
          editor.expectSelection(5, 1, 5, 1);
          expect(model.getLineContent(5), expectedLine);
        });
      });
    }

    test('Enter should adjust cursor position when press enter in the middle of leading whitespaces 3', () {
      usingCursor(
        ['if (true) {', '  if (true) {', '    return true;', '}a}'],
        languageId: _kIndentRules,
        (editor, model) {
          editor.moveTo(3, 2);
          editor.expectSelection(3, 2, 3, 2);

          editor.type('\n');
          editor.expectSelection(4, 2, 4, 2);
          expect(model.getLineContent(4), '    return true;');

          editor.moveTo(4, 3);
          editor.type('\n');
          editor.expectSelection(5, 3, 5, 3);
          expect(model.getLineContent(5), '    return true;');
        },
      );
    });

    test('Enter should adjust cursor position when press enter in the middle of leading whitespaces 4', () {
      usingCursor(
        [
          'if (true) {',
          '  if (true) {',
          '\t  return true;',
          '}a}',
          '',
          'if (true) {',
          '  if (true) {',
          '\t  return true;',
          '}a}',
        ],
        languageId: _kIndentRules,
        tabSize: 2,
        indentSize: 2,
        (editor, model) {
          editor.moveTo(3, 3);
          editor.expectSelection(3, 3, 3, 3);

          editor.type('\n');
          editor.expectSelection(4, 4, 4, 4);
          expect(model.getLineContent(4), '    return true;');

          editor.moveTo(9, 4);
          editor.type('\n');
          editor.expectSelection(10, 5, 10, 5);
          expect(model.getLineContent(10), '    return true;');
        },
      );
    });

    test('Enter should adjust cursor position when press enter in the middle of leading whitespaces 5', () {
      usingCursor(
        [
          'if (true) {',
          '  if (true) {',
          '    return true;',
          '    return true;',
          '',
        ],
        languageId: _kIndentRules,
        tabSize: 2,
        (editor, model) {
          editor.moveTo(3, 5);
          editor.moveTo(4, 3, select: true);
          editor.expectSelection(3, 5, 4, 3);

          editor.type('\n');
          editor.expectSelection(4, 3, 4, 3);
          expect(model.getLineContent(4), '    return true;');
        },
      );
    });

    for (final (name, fromLineNumber, fromColumn, toLineNumber, toColumn)
        in const [
          (
            'issue microsoft/monaco-editor#108 part 1/2: Auto indentation on Enter with selection is half broken',
            3,
            8,
            2,
            12,
          ),
          (
            'issue microsoft/monaco-editor#108 part 2/2: Auto indentation on Enter with selection is half broken',
            2,
            12,
            3,
            8,
          ),
        ]) {
      test(name, () {
        usingCursor(
          ['function baz() {', '\tvar x = 1;', '\t\t\t\t\t\t\treturn x;', '}'],
          languageId: _kIndentRules,
          insertSpaces: false,
          (editor, model) {
            editor.moveTo(fromLineNumber, fromColumn);
            editor.moveTo(toLineNumber, toColumn, select: true);
            editor.expectSelection(
              fromLineNumber,
              fromColumn,
              toLineNumber,
              toColumn,
            );

            editor.type('\n');
            expect(model.getLineContent(3), '\treturn x;');
            editor.expectPosition(3, 2);
          },
        );
      });
    }

    test('onEnter works if there are no indentation rules', () {
      usingCursor(
        [
          '<?',
          '\tif (true) {',
          '\t\techo \$hi;',
          '\t\techo \$bye;',
          '\t}',
          '?>',
        ],
        insertSpaces: false,
        (editor, model) {
          editor.moveTo(5, 3);
          editor.expectSelection(5, 3, 5, 3);

          editor.type('\n');
          expect(model.getLineContent(6), '\t');
          editor.expectSelection(6, 2, 6, 2);
          expect(model.getLineContent(5), '\t}');
        },
      );
    });

    test('onEnter works if there are no indentation rules 2', () {
      usingCursor(['	if (5)', '		return 5;', '	'], insertSpaces: false, (
        editor,
        model,
      ) {
        editor.moveTo(3, 2);
        editor.expectSelection(3, 2, 3, 2);

        editor.type('\n');
        editor.expectSelection(4, 2, 4, 2);
        expect(model.getLineContent(4), '\t');
      });
    });

    test(
      'bug #16543: Tab should indent to correct indentation spot immediately',
      () {
        usingCursor(
          [
            'function baz() {',
            '\tfunction hello() { // something here',
            '\t',
            '',
            '\t}',
            '}',
          ],
          languageId: _kIndentRules,
          insertSpaces: false,
          (editor, model) {
            editor.moveTo(4, 1);
            editor.expectSelection(4, 1, 4, 1);

            CoreEditingCommands.tab.execute(editor);
            expect(model.getLineContent(4), '\t\t');
          },
        );
      },
    );

    for (final (name, whitespaceLine, column, expected) in const [
      (
        'bug #2938 (1): When pressing Tab on white-space only lines, indent straight to the right spot (similar to empty lines)',
        '\t',
        2,
        '\t\t\t',
      ),
      (
        'bug #2938 (2): When pressing Tab on white-space only lines, indent straight to the right spot (similar to empty lines)',
        '    ',
        1,
        '\t\t\t',
      ),
      (
        'bug #2938 (3): When pressing Tab on white-space only lines, indent straight to the right spot (similar to empty lines)',
        '\t\t\t',
        3,
        '\t\t\t\t',
      ),
      (
        'bug #2938 (4): When pressing Tab on white-space only lines, indent straight to the right spot (similar to empty lines)',
        '\t\t\t\t',
        4,
        '\t\t\t\t\t',
      ),
    ]) {
      test(name, () {
        usingCursor(
          [
            '\tfunction baz() {',
            '\t\tfunction hello() { // something here',
            '\t\t',
            whitespaceLine,
            '\t\t}',
            '\t}',
          ],
          languageId: _kIndentRules,
          insertSpaces: false,
          (editor, model) {
            editor.moveTo(4, column);
            editor.expectSelection(4, column, 4, column);

            CoreEditingCommands.tab.execute(editor);
            expect(model.getLineContent(4), expected);
          },
        );
      });
    }

    test('bug #31015: When pressing Tab on lines and Enter rules are avail, indent straight to the right spotTab', () {
      final onEnterLanguageId = registerOnEnter(.indent);
      final model = createModel([
        '    if (a) {',
        '        ',
        '',
        '',
        '    }',
      ], languageId: onEnterLanguageId);

      withEditor(model, (editor) {
        editor.moveTo(3, 1);
        CoreEditingCommands.tab.execute(editor);
        expect(model.getLineContent(1), '    if (a) {');
        expect(model.getLineContent(2), '        ');
        expect(model.getLineContent(3), '        ');
        expect(model.getLineContent(4), '');
        expect(model.getLineContent(5), '    }');
      });
    });

    test('type honors indentation rules: ruby keywords', () {
      final rubyLanguageId = registerIndentRules(
        'ruby',
        IndentationRule(
          increaseIndentPattern: RegExp(
            r'^\s*((begin|class|def|else|elsif|ensure|for|if|module|rescue|unless|until|when|while)|(.*\sdo\b))\b[^\{;]*$',
          ),
          decreaseIndentPattern: RegExp(
            r'^\s*([}\]]([,)]?\s*(#|$)|\.[a-zA-Z_]\w*\b)|(end|rescue|ensure|else|elsif|when)\b)',
          ),
        ),
      );
      final model = createModel([
        'class Greeter',
        '  def initialize(name)',
        '    @name = name',
        '    en',
      ], languageId: rubyLanguageId);

      withEditor(model, options: EditorOptions(autoIndent: .full), (editor) {
        editor.moveTo(4, 7);
        editor.expectSelection(4, 7, 4, 7);

        editor.type('d');
        expect(model.getLineContent(4), '  end');
      });
    });

    test('Auto indent on type: increaseIndentPattern has higher priority than decreaseIndent when inheriting', () {
      usingCursor(
        [
          '\tif (true) {',
          '\t\tconsole.log();',
          '\t} else if {',
          '\t\tconsole.log()',
          '\t}',
        ],
        languageId: _kIndentRules,
        (editor, model) {
          editor.moveTo(5, 3);
          editor.expectSelection(5, 3, 5, 3);

          editor.type('e');
          editor.expectSelection(5, 4, 5, 4);
          expect(
            model.getLineContent(5),
            '\t}e',
            reason: 'This line should not decrease indent',
          );
        },
      );
    });

    test('type honors users indentation adjustment', () {
      usingCursor(
        ['\tif (true ||', '\t ) {', '\t}', 'if (true ||', ') {', '}'],
        languageId: _kIndentRules,
        (editor, model) {
          editor.moveTo(2, 3);
          editor.expectSelection(2, 3, 2, 3);

          editor.type(' ');
          editor.expectSelection(2, 4, 2, 4);
          expect(
            model.getLineContent(2),
            '\t  ) {',
            reason: 'This line should not decrease indent',
          );
        },
      );
    });

    test('bug 29972: if a line is line comment, open bracket should not indent next line', () {
      usingCursor(
        ['if (true) {', '\t// {', '\t\t'],
        languageId: _kIndentRules,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          editor.moveTo(3, 3);
          editor.expectSelection(3, 3, 3, 3);

          editor.type('}');
          editor.expectSelection(3, 2, 3, 2);
          expect(model.getLineContent(3), '}');
        },
      );
    });

    test(
      'issue #38261: TAB key results in bizarre indentation in C++ mode ',
      () {
        const languageId = 'indentRulesMode';
        configurations.register(
          languageId,
          LanguageConfiguration(
            brackets: [
              (open: '{', close: '}'),
              (open: '[', close: ']'),
              (open: '(', close: ')'),
            ],
            indentationRules: IndentationRule(
              increaseIndentPattern: RegExp('(^.*\\{[^}]*\$)'),
              decreaseIndentPattern: RegExp('^\\s*\\}'),
            ),
          ),
        );

        final model = createModel(
          [
            'int main() {',
            '  return 0;',
            '}',
            '',
            'bool Foo::bar(const string &a,',
            '              const string &b) {',
            '  foo();',
            '',
            ')',
          ],
          languageId: languageId,
          tabSize: 2,
          indentSize: 2,
        );

        withEditor(model, options: EditorOptions(autoIndent: .advanced), (
          editor,
        ) {
          editor.moveTo(8, 1);
          editor.expectSelection(8, 1, 8, 1);

          CoreEditingCommands.tab.execute(editor);
          expect(
            model.getValue(),
            [
              'int main() {',
              '  return 0;',
              '}',
              '',
              'bool Foo::bar(const string &a,',
              '              const string &b) {',
              '  foo();',
              '  ',
              ')',
            ].join('\n'),
          );
          expect(editor.selection, const Selection(8, 3, 8, 3));
        });
      },
    );

    test('issue #57197: indent rules regex should be stateless', () {
      final languageId = registerIndentRules(
        'lang',
        IndentationRule(
          decreaseIndentPattern: RegExp(r'^\s*}$'),
          increaseIndentPattern: RegExp(
            r'^(?![^\S\n]*(?!--|––|——)(?:[-❍❑■⬜□☐▪▫–—≡→›✘xX✔✓☑+]|\[[ xX+-]?\])\s[^\n]*)[^\S\n]*(.+:)[^\S\n]*(?:(?=@[^\s*~(]+(?:://[^\s*~(:]+)?(?:\([^)]*\))?)|$)',
          ),
        ),
      );
      usingCursor(
        ['Project:'],
        languageId: languageId,
        insertSpaces: false,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          editor.moveTo(1, 9);
          editor.expectSelection(1, 9, 1, 9);

          editor.type('\n');
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectSelection(2, 2, 2, 2);

          editor.moveTo(1, 9);
          editor.expectSelection(1, 9, 1, 9);
          editor.type('\n');
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectSelection(2, 2, 2, 2);
        },
      );
    });

    test('typing in json', () {
      const languageId = 'indentRulesMode';
      configurations.register(
        languageId,
        LanguageConfiguration(
          brackets: [
            (open: '{', close: '}'),
            (open: '[', close: ']'),
            (open: '(', close: ')'),
          ],
          indentationRules: IndentationRule(
            increaseIndentPattern: RegExp(
              '({+(?=([^"]*"[^"]*")*[^"}]*\$))|(\\[+(?=([^"]*"[^"]*")*[^"\\]]*\$))',
            ),
            decreaseIndentPattern: RegExp('^\\s*[}\\]],?\\s*\$'),
          ),
        ),
      );

      final model = createModel(
        [
          '{',
          '  "scripts: {"',
          '    "watch": "a {"',
          '    "build{": "b"',
          '    "tasks": []',
          '    "tasks": ["a"]',
          '  "}"',
          '"}"',
        ],
        languageId: languageId,
        tabSize: 2,
        indentSize: 2,
      );

      withEditor(model, options: EditorOptions(autoIndent: .full), (editor) {
        editor.moveTo(3, 19);
        editor.expectSelection(3, 19, 3, 19);

        editor.type('\n');
        expect(model.getLineContent(4), '    ');

        editor.moveTo(5, 18);
        editor.expectSelection(5, 18, 5, 18);

        editor.type('\n');
        expect(model.getLineContent(6), '    ');

        editor.moveTo(7, 15);
        editor.expectSelection(7, 15, 7, 15);

        editor.type('\n');
        expect(model.getLineContent(8), '      ');
        expect(model.getLineContent(9), '    ]');

        editor.moveTo(10, 18);
        editor.expectSelection(10, 18, 10, 18);

        editor.type('\n');
        expect(model.getLineContent(11), '    ]');
      });
    });

    test('issue #111128: Multicursor `Enter` issue with indentation', () {
      usingCursor(
        ['    let a, b, c;'],
        languageId: _kIndentRules,
        detectIndentation: false,
        insertSpaces: false,
        tabSize: 4,
        (editor, model) {
          editor.selections = const [
            Selection(1, 11, 1, 11),
            Selection(1, 14, 1, 14),
          ];
          editor.type('\n');
          expect(model.getValue(), '    let a,\n\t b,\n\t c;');
        },
      );
    });

    test('issue #122714: tabSize=1 prevent typing a string matching decreaseIndentPattern in an empty file', () {
      final latextLanguageId = registerIndentRules(
        'latex',
        IndentationRule(
          increaseIndentPattern: RegExp(
            '\\\\begin{(?!document)([^}]*)}(?!.*\\\\end{\\1})',
          ),
          decreaseIndentPattern: RegExp('^\\s*\\\\end{(?!document)'),
        ),
      );
      final model = createModel(
        ['\\end'],
        languageId: latextLanguageId,
        tabSize: 1,
      );

      withEditor(model, options: EditorOptions(autoIndent: .full), (editor) {
        editor.moveTo(1, 5);
        editor.expectSelection(1, 5, 1, 5);

        editor.type('{');
        expect(model.getLineContent(1), '\\end{}');
      });
    });

    for (final (autoIndent, preservesIndentation)
        in const <(EditorAutoIndentStrategy, bool)>[
          (.none, true),
          (.keep, true),
          (.brackets, false),
          (.advanced, false),
          (.full, false),
        ]) {
      test(
        'issue #125261: closing brackets respect autoIndent ${autoIndent.name}',
        () {
          for (final languageId in [null, _kElectric]) {
            for (final (open, close) in const [('{', '}'), ('(', ')')]) {
              usingCursor(
                ['foo $open', '  '],
                languageId: languageId,
                options: EditorOptions(
                  autoIndent: autoIndent,
                  autoClosingBrackets: .never,
                ),
                (editor, model) {
                  editor.moveTo(2, 3);
                  editor.type(close);
                  final indentation = preservesIndentation ? '  ' : '';
                  expect(model.getValue(), 'foo $open\n$indentation$close');
                  editor.expectPosition(2, indentation.length + 2);
                },
              );
            }
          }
        },
      );
    }

    test(
      'issue #125261: changing autoIndent updates closing bracket behavior',
      () {
        usingCursor(
          ['foo {', '  '],
          options: EditorOptions(
            autoIndent: .brackets,
            autoClosingBrackets: .never,
          ),
          (editor, model) {
            editor.configuration.rawOptions = EditorOptions(
              autoIndent: .keep,
              autoClosingBrackets: .never,
            );
            editor.moveTo(2, 3);
            editor.type('}');
            expect(model.getValue(), 'foo {\n  }');

            model.setValue('foo {\n  ');
            editor.configuration.rawOptions = EditorOptions(
              autoIndent: .brackets,
              autoClosingBrackets: .never,
            );
            editor.moveTo(2, 3);
            editor.type('}');
            expect(model.getValue(), 'foo {\n}');
          },
        );
      },
    );

    for (final (name, text, lineNumber, column, character, expected) in const [
      (
        'ElectricCharacter - does nothing if no electric char',
        ['  if (a) {', ''],
        2,
        1,
        '*',
        '*',
      ),
      (
        'ElectricCharacter - indents in order to match bracket',
        ['  if (a) {', ''],
        2,
        1,
        '}',
        '  }',
      ),
      (
        'ElectricCharacter - unindents in order to match bracket',
        ['  if (a) {', '    '],
        2,
        5,
        '}',
        '  }',
      ),
      (
        'ElectricCharacter - matches with correct bracket',
        ['  if (a) {', '    if (b) {', '    }', '    '],
        4,
        1,
        '}',
        '  }    ',
      ),
      (
        'ElectricCharacter - does nothing if bracket does not match',
        ['  if (a) {', '    if (b) {', '    }', '  }  '],
        4,
        6,
        '}',
        '  }  }',
      ),
      (
        'ElectricCharacter - matches bracket even in line with content',
        ['  if (a) {', '// hello'],
        2,
        1,
        '}',
        '  }// hello',
      ),
      (
        'ElectricCharacter - is no-op if bracket is lined up',
        ['  if (a) {', '  '],
        2,
        3,
        '}',
        '  }',
      ),
      (
        'ElectricCharacter - is no-op if there is non-whitespace text before',
        ['  if (a) {', 'a'],
        2,
        2,
        '}',
        'a}',
      ),
      (
        'ElectricCharacter - is no-op if pairs are all matched before',
        ['foo(() => {', '  ( 1 + 2 ) ', '})'],
        2,
        13,
        '*',
        '  ( 1 + 2 ) *',
      ),
    ]) {
      test(name, () {
        testElectricCharacter(text, lineNumber, column, character, expected);
      });
    }

    test(
      'ElectricCharacter - is no-op if matching bracket is on the same line',
      () {
        usingCursor(['(div'], languageId: _kElectric, (editor, model) {
          editor.moveTo(1, 5);
          String? changeText;
          final disposable = model.onDidChangeContent.listen((e) {
            changeText = e.changes.first.text;
          });
          editor.type(')');
          expect(model.getLineContent(1), '(div)');
          expect(changeText, ')');
          disposable.dispose();
        });
      },
    );

    for (final (name, text, lineNumber, column, character, expected) in const [
      (
        'ElectricCharacter - is no-op if the line has other content',
        ['Math.max(', '\t2', '\t3'],
        3,
        3,
        ')',
        '\t3)',
      ),
      (
        'ElectricCharacter - appends text',
        ['  if (a) {', '/*'],
        2,
        3,
        '*',
        '/** */',
      ),
      (
        'ElectricCharacter - appends text 2',
        ['  if (a) {', '  /*'],
        2,
        5,
        '*',
        '  /** */',
      ),
    ]) {
      test(name, () {
        testElectricCharacter(text, lineNumber, column, character, expected);
      });
    }

    test('ElectricCharacter - issue #23711: Replacing selected text with )]} fails to delete old text with backwards-dragged selection', () {
      usingCursor(['{', 'word'], languageId: _kElectric, (editor, model) {
        editor.moveTo(2, 5);
        editor.moveTo(2, 1, select: true);
        editor.type('}');
        expect(model.getLineContent(2), '}');
      });
    });

    test(
      'issue #61070: backtick (`) should auto-close after a word character',
      () {
        usingCursor(['const markup = highlight'], languageId: _kAutoClosing, (
          editor,
          model,
        ) {
          model.tokenization.forceTokenization(1);
          editor.expectType(1, 25, '`', '``', 'auto closes ` @ (1, 25)');
        });
      },
    );

    test('issue #132912: quotes should not auto-close if they are closing a string', () {
      registerAutoClosingTokenizer();
      final model = createModel([
        'const t2 = `something \${t1}',
      ], languageId: _kAutoClosing);
      withEditor(model, (editor) {
        model.tokenization.forceTokenization(1);
        editor.expectType(1, 28, '`', '`', 'does not auto close ` @ (1, 28)');
      });
    });

    test('autoClosingPairs - open parens: default', () {
      usingCursor(
        [
          'var a = [];',
          'var b = `asd`;',
          "var c = 'asd';",
          'var d = "asd";',
          'var e = /*3*/	3;',
          'var f = /** 3 */3;',
          'var g = (3+5);',
          "var h = { a: 'value' };",
        ],
        languageId: _kAutoClosing,
        (editor, model) {
          final autoClosePositions = [
            'var| a| |=| [|]|;|',
            'var| b| |=| |`asd|`|;|',
            "var| c| |=| |'asd|'|;|",
            'var| d| |=| |"asd|"|;|',
            'var| e| |=| /*3*/|	3|;|',
            'var| f| |=| /**| 3| */3|;|',
            'var| g| |=| (3+5|)|;|',
            "var| h| |=| {| a|:| |'value|'| |}|;|",
          ];
          for (final (i, line) in autoClosePositions.indexed) {
            final lineNumber = i + 1;
            for (final (column, mark) in _marksOf(line)) {
              model.tokenization.forceTokenization(lineNumber);
              if (mark == '|') {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '()',
                  'auto closes @ ($lineNumber, $column)',
                );
              } else {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '(',
                  'does not auto close @ ($lineNumber, $column)',
                );
              }
            }
          }
        },
      );
    });

    test('autoClosingPairs - open parens: whitespace', () {
      usingCursor(
        [
          'var a = [];',
          'var b = `asd`;',
          "var c = 'asd';",
          'var d = "asd";',
          'var e = /*3*/	3;',
          'var f = /** 3 */3;',
          'var g = (3+5);',
          "var h = { a: 'value' };",
        ],
        languageId: _kAutoClosing,
        options: EditorOptions(autoClosingBrackets: .beforeWhitespace),
        (editor, model) {
          final autoClosePositions = [
            'var| a| =| [|];|',
            'var| b| =| `asd`;|',
            "var| c| =| 'asd';|",
            'var| d| =| "asd";|',
            'var| e| =| /*3*/|	3;|',
            'var| f| =| /**| 3| */3;|',
            'var| g| =| (3+5|);|',
            "var| h| =| {| a:| 'value'| |};|",
          ];
          for (final (i, line) in autoClosePositions.indexed) {
            final lineNumber = i + 1;
            for (final (column, mark) in _marksOf(line)) {
              model.tokenization.forceTokenization(lineNumber);
              if (mark == '|') {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '()',
                  'auto closes @ ($lineNumber, $column)',
                );
              } else {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '(',
                  'does not auto close @ ($lineNumber, $column)',
                );
              }
            }
          }
        },
      );
    });

    test('autoClosingPairs - open parens disabled/enabled open quotes enabled/disabled', () {
      usingCursor(
        ['var a = [];'],
        languageId: _kAutoClosing,
        options: EditorOptions(
          autoClosingBrackets: .beforeWhitespace,
          autoClosingQuotes: .never,
        ),
        (editor, model) {
          final autoClosePositions = ['var| a| =| [|];|'];
          for (final (i, line) in autoClosePositions.indexed) {
            final lineNumber = i + 1;
            for (final (column, mark) in _marksOf(line)) {
              model.tokenization.forceTokenization(lineNumber);
              if (mark == '|') {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '()',
                  'auto closes @ ($lineNumber, $column)',
                );
              } else {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '(',
                  'does not auto close @ ($lineNumber, $column)',
                );
              }
              editor.expectType(
                lineNumber,
                column,
                "'",
                "'",
                'does not auto close @ ($lineNumber, $column)',
              );
            }
          }
        },
      );

      usingCursor(
        ['var b = [];'],
        languageId: _kAutoClosing,
        options: EditorOptions(
          autoClosingBrackets: .never,
          autoClosingQuotes: .beforeWhitespace,
        ),
        (editor, model) {
          final autoClosePositions = ['var b =| [|];|'];
          for (final (i, line) in autoClosePositions.indexed) {
            final lineNumber = i + 1;
            for (final (column, mark) in _marksOf(line)) {
              model.tokenization.forceTokenization(lineNumber);
              if (mark == '|') {
                editor.expectType(
                  lineNumber,
                  column,
                  "'",
                  "''",
                  'auto closes @ ($lineNumber, $column)',
                );
              } else {
                editor.expectType(
                  lineNumber,
                  column,
                  "'",
                  "'",
                  'does not auto close @ ($lineNumber, $column)',
                );
              }
              editor.expectType(
                lineNumber,
                column,
                '(',
                '(',
                'does not auto close @ ($lineNumber, $column)',
              );
            }
          }
        },
      );
    });

    test('autoClosingPairs - configurable open parens', () {
      setAutoClosingLanguageEnabledSet('abc');
      usingCursor(
        [
          'var a = [];',
          'var b = `asd`;',
          "var c = 'asd';",
          'var d = "asd";',
          'var e = /*3*/	3;',
          'var f = /** 3 */3;',
          'var g = (3+5);',
          "var h = { a: 'value' };",
        ],
        languageId: _kAutoClosing,
        options: EditorOptions(autoClosingBrackets: .languageDefined),
        (editor, model) {
          final autoClosePositions = [
            'v|ar |a = [|];|',
            'v|ar |b = `|asd`;|',
            "v|ar |c = '|asd';|",
            'v|ar d = "|asd";|',
            'v|ar e = /*3*/	3;|',
            'v|ar f = /** 3| */3;|',
            'v|ar g = (3+5|);|',
            "v|ar h = { |a: 'v|alue' |};|",
          ];
          for (final (i, line) in autoClosePositions.indexed) {
            final lineNumber = i + 1;
            for (final (column, mark) in _marksOf(line)) {
              model.tokenization.forceTokenization(lineNumber);
              if (mark == '|') {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '()',
                  'auto closes @ ($lineNumber, $column)',
                );
              } else {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '(',
                  'does not auto close @ ($lineNumber, $column)',
                );
              }
            }
          }
        },
      );
    });

    test('autoClosingPairs - auto-pairing can be disabled', () {
      usingCursor(
        [
          'var a = [];',
          'var b = `asd`;',
          "var c = 'asd';",
          'var d = "asd";',
          'var e = /*3*/	3;',
          'var f = /** 3 */3;',
          'var g = (3+5);',
          "var h = { a: 'value' };",
        ],
        languageId: _kAutoClosing,
        options: EditorOptions(
          autoClosingBrackets: .never,
          autoClosingQuotes: .never,
        ),
        (editor, model) {
          final autoClosePositions = [
            'var a = [];',
            'var b = `asd`;',
            "var c = 'asd';",
            'var d = "asd";',
            'var e = /*3*/	3;',
            'var f = /** 3 */3;',
            'var g = (3+5);',
            "var h = { a: 'value' };",
          ];
          for (final (i, line) in autoClosePositions.indexed) {
            final lineNumber = i + 1;
            for (final (column, mark) in _marksOf(line)) {
              model.tokenization.forceTokenization(lineNumber);
              if (mark == '|') {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '()',
                  'auto closes @ ($lineNumber, $column)',
                );
                editor.expectType(
                  lineNumber,
                  column,
                  '"',
                  '""',
                  'auto closes @ ($lineNumber, $column)',
                );
              } else {
                editor.expectType(
                  lineNumber,
                  column,
                  '(',
                  '(',
                  'does not auto close @ ($lineNumber, $column)',
                );
                editor.expectType(
                  lineNumber,
                  column,
                  '"',
                  '"',
                  'does not auto close @ ($lineNumber, $column)',
                );
              }
            }
          }
        },
      );
    });

    test('autoClosingPairs - auto wrapping is configurable', () {
      usingCursor(['var a = asd'], languageId: _kAutoClosing, (editor, model) {
        editor.selections = const [
          Selection(1, 1, 1, 4),
          Selection(1, 9, 1, 12),
        ];

        // type a `
        editor.type('`');

        expect(model.getValue(), '`var` a = `asd`');

        // type a (
        editor.type('(');

        expect(model.getValue(), '`(var)` a = `(asd)`');
      });

      usingCursor(
        ['var a = asd'],
        languageId: _kAutoClosing,
        options: EditorOptions(autoSurround: .never),
        (editor, model) {
          editor.selections = const [Selection(1, 1, 1, 4)];

          // type a `
          editor.type('`');

          expect(model.getValue(), '` a = asd');
        },
      );

      usingCursor(
        ['var a = asd'],
        languageId: _kAutoClosing,
        options: EditorOptions(autoSurround: .quotes),
        (editor, model) {
          editor.selections = const [Selection(1, 1, 1, 4)];

          // type a `
          editor.type('`');
          expect(model.getValue(), '`var` a = asd');

          // type a (
          editor.type('(');
          expect(model.getValue(), '`(` a = asd');
        },
      );

      usingCursor(
        ['var a = asd'],
        languageId: _kAutoClosing,
        options: EditorOptions(autoSurround: .brackets),
        (editor, model) {
          editor.selections = const [Selection(1, 1, 1, 4)];

          // type a (
          editor.type('(');
          expect(model.getValue(), '(var) a = asd');

          // type a `
          editor.type('`');
          expect(model.getValue(), '(`) a = asd');
        },
      );
    });

    test('autoClosingPairs - quote', () {
      usingCursor(
        [
          'var a = [];',
          'var b = `asd`;',
          "var c = 'asd';",
          'var d = "asd";',
          'var e = /*3*/	3;',
          'var f = /** 3 */3;',
          'var g = (3+5);',
          "var h = { a: 'value' };",
        ],
        languageId: _kAutoClosing,
        (editor, model) {
          final autoClosePositions = [
            'var a |=| [|]|;|',
            'var b |=| `asd`|;|',
            "var c |=| 'asd'|;|",
            'var d |=| "asd"|;|',
            'var e |=| /*3*/|	3;|',
            'var f |=| /**| 3 */3;|',
            'var g |=| (3+5)|;|',
            "var h |=| {| a:| 'value'| |}|;|",
          ];
          for (final (i, line) in autoClosePositions.indexed) {
            final lineNumber = i + 1;
            for (final (column, mark) in _marksOf(line)) {
              model.tokenization.forceTokenization(lineNumber);
              if (mark == '|') {
                editor.expectType(
                  lineNumber,
                  column,
                  "'",
                  "''",
                  'auto closes @ ($lineNumber, $column)',
                );
              } else if (mark == '!') {
                editor.expectType(
                  lineNumber,
                  column,
                  "'",
                  '',
                  'over types @ ($lineNumber, $column)',
                );
              } else {
                editor.expectType(
                  lineNumber,
                  column,
                  "'",
                  "'",
                  'does not auto close @ ($lineNumber, $column)',
                );
              }
            }
          }
        },
      );
    });

    test('autoClosingPairs - multi-character autoclose', () {
      usingCursor([''], languageId: _kAutoClosing, (editor, model) {
        model.setValue('begi');
        editor.selections = const [Selection(1, 5, 1, 5)];
        editor.type('n');
        expect(model.getLineContent(1), 'beginend');

        model.setValue('/*');
        editor.selections = const [Selection(1, 3, 1, 3)];
        editor.type('*');
        expect(model.getLineContent(1), '/** */');
      });
    });

    test('issue #338693: undo after multi-character autoclose first removes only the auto-closed characters', () {
      usingCursor(['begi begi'], languageId: _kAutoClosing, (editor, model) {
        final states = <List<String>>[];
        void recordState() => states.add([
          model.getLineContent(1),
          for (final selection in editor.selections) '$selection',
        ]);

        editor.selections = const [
          Selection(1, 5, 1, 5),
          Selection(1, 10, 1, 10),
        ];
        editor.type('n');
        recordState();
        CoreEditingCommands.undo.execute(editor);
        recordState();
        CoreEditingCommands.undo.execute(editor);
        recordState();

        expect(states, [
          ['beginend beginend', '[1,6 -> 1,6]', '[1,15 -> 1,15]'],
          ['begin begin', '[1,6 -> 1,6]', '[1,12 -> 1,12]'],
          ['begi begi', '[1,5 -> 1,5]', '[1,10 -> 1,10]'],
        ]);
      });
    });

    test('issue #338693: multi-character autoclose does not insert an orphan close when a listener reentrantly removes the typed character', () {
      usingCursor(['begi'], languageId: _kAutoClosing, (editor, model) {
        var isFirst = true;
        addTearDown(
          model.onDidChangeContent.listen((_) {
            if (isFirst) {
              isFirst = false;
              model.applyEdits(const [
                SingleEditOperation(range: Range(1, 5, 1, 6), text: ''),
              ]);
            }
          }).dispose,
        );

        editor.selections = const [Selection(1, 5, 1, 5)];
        editor.type('n');
        expect(model.getLineContent(1), 'begi');
      });
    });

    test('issue #338693: multi-character autoclose does not use stale selections after a reentrant edit', () {
      usingCursor(['begi'], languageId: _kAutoClosing, (editor, model) {
        var isFirst = true;
        addTearDown(
          model.onDidChangeContent.listen((_) {
            if (isFirst) {
              isFirst = false;
              model.applyEdits(const [
                SingleEditOperation(range: Range(1, 1, 1, 1), text: 'begin\n'),
              ]);
            }
          }).dispose,
        );

        editor.selections = const [Selection(1, 5, 1, 5)];
        editor.type('n');
        expect(model.getValue(), 'begin\nbegin');
      });
    });

    test('issue #338693: undo after multi-character autoclose with auto-indentation first removes only the auto-closed characters', () {
      const languageId = 'autoClosingWithIndentRulesLanguage';
      configurations.register(
        languageId,
        LanguageConfiguration(
          autoClosingPairs: [
            const AutoClosingPairConditional(open: 'begin', close: 'end'),
          ],
          indentationRules: IndentationRule(
            increaseIndentPattern: RegExp(r'^\s*procedure\b'),
            decreaseIndentPattern: RegExp(r'^\s*begin\b'),
          ),
        ),
      );
      usingCursor(
        ['\tfoo', '\tbegi'],
        languageId: languageId,
        options: EditorOptions(autoIndent: .full),
        (editor, model) {
          final states = <List<String>>[];
          void recordState() => states.add([
            model.getLineContent(2),
            for (final selection in editor.selections) '$selection',
          ]);

          editor.selections = const [Selection(2, 6, 2, 6)];
          editor.type('n');
          recordState();
          CoreEditingCommands.undo.execute(editor);
          recordState();
          CoreEditingCommands.undo.execute(editor);
          recordState();

          expect(states, [
            ['beginend', '[2,6 -> 2,6]'],
            ['begin', '[2,6 -> 2,6]'],
            ['\tbegi', '[2,6 -> 2,6]'],
          ]);
        },
      );
    });

    test('autoClosingPairs - beforeText', () {
      const languageId = 'autoClosingBeforeText';
      configurations.register(
        languageId,
        LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(
              open: 'begin',
              close: 'end',
              beforeText: RegExp(r'(?:^|\s)begin$'),
            ),
          ],
        ),
      );

      usingCursor(['begi', 'begi'], languageId: languageId, (editor, model) {
        final results = <String>[];

        editor.selections = const [
          Selection(1, 5, 1, 5),
          Selection(2, 5, 2, 5),
        ];
        editor.type('n');
        results.add(model.getValue());

        model.setValue('prefixbegi');
        editor.selections = const [Selection(1, 11, 1, 11)];
        editor.type('n');
        results.add(model.getValue());

        model.setValue('prefix begi');
        editor.selections = const [Selection(1, 12, 1, 12)];
        editor.type('n');
        results.add(model.getValue());

        expect(results, [
          'beginend\nbeginend',
          'prefixbegin',
          'prefix beginend',
        ]);
      });
    });

    test('autoClosingPairs - beforeText falls back to a shorter pair', () {
      const languageId = 'autoClosingBeforeTextFallback';
      configurations.register(
        languageId,
        LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(
              open: 'begin',
              close: 'end',
              beforeText: RegExp(r'(?:^|\s)begin$'),
            ),
            const AutoClosingPairConditional(open: 'n', close: ']'),
          ],
        ),
      );

      usingCursor(['prefixbegi'], languageId: languageId, (editor, model) {
        editor.selections = const [Selection(1, 11, 1, 11)];
        editor.type('n');

        expect(model.getValue(), 'prefixbegin]');
      });
    });

    test('autoClosingPairs - beforeText falls back to a shorter pair after composition', () {
      const languageId = 'autoClosingBeforeTextCompositionFallback';
      configurations.register(
        languageId,
        LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(
              open: 'begin',
              close: 'end',
              beforeText: RegExp(r'(?:^|\s)begin$'),
            ),
            const AutoClosingPairConditional(open: 'n', close: ']'),
          ],
        ),
      );

      usingCursor(['prefixbegi'], languageId: languageId, (editor, model) {
        editor.selections = const [Selection(1, 11, 1, 11)];
        editor.viewModel.startComposition();
        editor.type('n');
        editor.compositionType('n', 1, 0, 0);
        editor.viewModel.endComposition();

        expect(model.getValue(), 'prefixbegin]');
      });
    });

    test('autoClosingPairs - doc comments can be turned off', () {
      usingCursor(
        [''],
        languageId: _kAutoClosing,
        options: EditorOptions(autoClosingComments: .never),
        (editor, model) {
          model.setValue('/*');
          editor.selections = const [Selection(1, 3, 1, 3)];
          editor.type('*');
          expect(model.getLineContent(1), '/**');
        },
      );
    });

    test('issue #72177: multi-character autoclose with conflicting patterns', () {
      const languageId = 'autoClosingModeMultiChar';
      configurations.register(
        languageId,
        const LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(open: '(', close: ')'),
            AutoClosingPairConditional(open: '(*', close: '*)'),
            AutoClosingPairConditional(open: '<@', close: '@>'),
            AutoClosingPairConditional(open: '<@@', close: '@@>'),
          ],
        ),
      );

      usingCursor([''], languageId: languageId, (editor, model) {
        editor.type('(');
        expect(model.getLineContent(1), '()');
        editor.type('*');
        expect(
          model.getLineContent(1),
          '(**)',
          reason:
              "doesn't add entire close when already closed substring is there",
        );

        model.setValue('(');
        editor.selections = const [Selection(1, 2, 1, 2)];
        editor.type('*');
        expect(
          model.getLineContent(1),
          '(**)',
          reason: 'does add entire close if not already there',
        );

        model.setValue('');
        editor.type('<@');
        expect(model.getLineContent(1), '<@@>');
        editor.type('@');
        expect(
          model.getLineContent(1),
          '<@@@@>',
          reason: 'autocloses when before multi-character closing brace',
        );
        editor.type('(');
        expect(
          model.getLineContent(1),
          '<@@()@@>',
          reason: 'autocloses when before multi-character closing brace',
        );
      });
    });

    test('issue #55314: Do not auto-close when ending with open', () {
      const languageId = 'myElectricMode';
      configurations.register(
        languageId,
        const LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(open: '{', close: '}'),
            AutoClosingPairConditional(open: '[', close: ']'),
            AutoClosingPairConditional(open: '(', close: ')'),
            AutoClosingPairConditional(
              open: "'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: '"',
              close: '"',
              notIn: ['string'],
            ),
            AutoClosingPairConditional(
              open: 'B"',
              close: '"',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: '`',
              close: '`',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: '/**',
              close: ' */',
              notIn: ['string'],
            ),
          ],
        ),
      );

      usingCursor(
        ['little goat', 'little LAMB', 'little sheep', 'Big LAMB'],
        languageId: languageId,
        (editor, model) {
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectType(
            1,
            4,
            '"',
            '"',
            'does not double quote when ending with open',
          );
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectType(
            2,
            4,
            '"',
            '"',
            'does not double quote when ending with open',
          );
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectType(
            3,
            4,
            '"',
            '"',
            'does not double quote when ending with open',
          );
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectType(
            4,
            2,
            '"',
            '"',
            'does not double quote when ending with open',
          );
          model.tokenization.forceTokenization(model.lineCount);
          editor.expectType(
            4,
            3,
            '"',
            '"',
            'does not double quote when ending with open',
          );
        },
      );
    });

    test('issue #27937: Trying to add an item to the front of a list is cumbersome', () {
      usingCursor(['var arr = ["b", "c"];'], languageId: _kAutoClosing, (
        editor,
        model,
      ) {
        editor.expectType(
          1,
          12,
          '"',
          '"',
          'does not over type and will not auto close',
        );
      });
    });

    test('issue #6841: Auto closing brackets should balance brackets', () {
      const languageId = 'balancedAutoClosingLanguage';
      configurations.register(
        languageId,
        const LanguageConfiguration(
          brackets: [
            (open: '{', close: '}'),
            (open: '[', close: ']'),
            (open: '(', close: ')'),
          ],
          autoClosingPairs: [
            AutoClosingPairConditional(open: '{', close: '}'),
            AutoClosingPairConditional(open: '[', close: ']'),
            AutoClosingPairConditional(open: '(', close: ')'),
          ],
        ),
      );

      usingCursor([''], languageId: languageId, (editor, model) {
        model.bracketPairs.getBracketsInRange(model.fullModelRange).toList();
        for (final (text, column, line, typed, expected) in const [
          ('\n}', 1, 1, '{', '{\n}'),
          ('', 1, 1, '{', '{}'),
          ('{}', 2, 1, '{', '{{}}'),
          ('{\n', 1, 2, '{', '{\n{}'),
          ('\n]', 1, 1, '{', '{}\n]'),
          (')\n', 1, 2, '(', ')\n()'),
          ('function foo() {\n\n}', 1, 2, '{', 'function foo() {\n{}\n}'),
          ('someFunction);', 13, 1, '(', 'someFunction();'),
          ('someFunction;', 13, 1, '(', 'someFunction();'),
          ('someFunctionsomeParam);', 13, 1, '(', 'someFunction(someParam);'),
        ]) {
          model.setValue(text);
          editor.position = Position(line, column);
          editor.type(typed);
          expect(model.getValue(), expected);
        }
      });

      usingCursor(['', '}', ''], languageId: languageId, (editor, model) {
        model.bracketPairs.getBracketsInRange(model.fullModelRange).toList();
        editor.selections = const [
          Selection(1, 1, 1, 1),
          Selection(3, 1, 3, 1),
        ];
        editor.type('{');
        expect(model.getValue(), '{\n}\n{');
      });

      usingCursor(
        ['', ')'],
        languageId: languageId,
        options: EditorOptions(autoClosingBrackets: .always),
        (editor, model) {
          editor.type('(');
          expect(model.getValue(), '()\n)');
        },
      );

      configurations.register(
        _kAutoClosing,
        const LanguageConfiguration(brackets: [(open: '{', close: '}')]),
      );
      registerAutoClosingTokenizer();
      usingCursor(['', '"}"'], languageId: _kAutoClosing, (editor, model) {
        editor.type('{');
        expect(model.getValue(), '{}\n"}"');
      });

      usingCursor(['', '"}"', '// }'], languageId: _kAutoClosing, (
        editor,
        model,
      ) {
        model.tokenization.forceTokenization(model.lineCount);
        model.bracketPairs.getBracketsInRange(model.fullModelRange).toList();
        editor.type('{');
        expect(model.getValue(), '{}\n"}"\n// }');
      });
    });

    test('issue #25658 - Do not auto-close single/double quotes after word characters', () {
      usingCursor([''], languageId: _kAutoClosing, (editor, model) {
        // First gif
        model.tokenization.forceTokenization(model.lineCount);
        editor.typeEach("teste1 = teste' ok");
        expect(model.getLineContent(1), "teste1 = teste' ok");

        editor.selections = const [Selection(1, 1000, 1, 1000)];
        editor.typeEach('\n');
        model.tokenization.forceTokenization(model.lineCount);
        editor.typeEach("teste2 = teste 'ok");
        expect(model.getLineContent(2), "teste2 = teste 'ok'");

        editor.selections = const [Selection(2, 1000, 2, 1000)];
        editor.typeEach('\n');
        model.tokenization.forceTokenization(model.lineCount);
        editor.typeEach('teste3 = teste" ok');
        expect(model.getLineContent(3), 'teste3 = teste" ok');

        editor.selections = const [Selection(3, 1000, 3, 1000)];
        editor.typeEach('\n');
        model.tokenization.forceTokenization(model.lineCount);
        editor.typeEach('teste4 = teste "ok');
        expect(model.getLineContent(4), 'teste4 = teste "ok"');

        // Second gif
        editor.selections = const [Selection(4, 1000, 4, 1000)];
        editor.typeEach('\n');
        model.tokenization.forceTokenization(model.lineCount);
        editor.typeEach("teste '");
        expect(model.getLineContent(5), "teste ''");

        editor.selections = const [Selection(5, 1000, 5, 1000)];
        editor.typeEach('\n');
        model.tokenization.forceTokenization(model.lineCount);
        editor.typeEach('teste "');
        expect(model.getLineContent(6), 'teste ""');

        editor.selections = const [Selection(6, 1000, 6, 1000)];
        editor.typeEach('\n');
        model.tokenization.forceTokenization(model.lineCount);
        editor.typeEach("teste'");
        expect(model.getLineContent(7), "teste'");

        editor.selections = const [Selection(7, 1000, 7, 1000)];
        editor.typeEach('\n');
        model.tokenization.forceTokenization(model.lineCount);
        editor.typeEach('teste"');
        expect(model.getLineContent(8), 'teste"');
      });
    });

    test('issue #37315 - overtypes only those characters that it inserted', () {
      usingCursor(['', 'y=();'], languageId: _kAutoClosing, (editor, model) {
        editor.expectPosition(1, 1);

        editor.type('x=(');
        expect(model.getLineContent(1), 'x=()');

        editor.type('asd');
        expect(model.getLineContent(1), 'x=(asd)');

        // overtype!
        editor.type(')');
        expect(model.getLineContent(1), 'x=(asd)');

        // do not overtype!
        editor.selections = const [Selection(2, 4, 2, 4)];
        editor.type(')');
        expect(model.getLineContent(2), 'y=());');
      });
    });

    test('issue #37315 - stops overtyping once cursor leaves area', () {
      usingCursor(['', 'y=();'], languageId: _kAutoClosing, (editor, model) {
        editor.expectPosition(1, 1);

        editor.type('x=(');
        expect(model.getLineContent(1), 'x=()');

        editor.selections = const [Selection(1, 5, 1, 5)];
        editor.type(')');
        expect(model.getLineContent(1), 'x=())');
      });
    });

    test('issue #37315 - it overtypes only once', () {
      usingCursor(['', 'y=();'], languageId: _kAutoClosing, (editor, model) {
        editor.expectPosition(1, 1);

        editor.type('x=(');
        expect(model.getLineContent(1), 'x=()');

        editor.type(')');
        expect(model.getLineContent(1), 'x=()');

        editor.selections = const [Selection(1, 4, 1, 4)];
        editor.type(')');
        expect(model.getLineContent(1), 'x=())');
      });
    });

    test('issue #37315 - it can remember multiple auto-closed instances', () {
      usingCursor(['', 'y=();'], languageId: _kAutoClosing, (editor, model) {
        editor.expectPosition(1, 1);

        editor.type('x=(');
        expect(model.getLineContent(1), 'x=()');

        editor.type('(');
        expect(model.getLineContent(1), 'x=(())');

        editor.type(')');
        expect(model.getLineContent(1), 'x=(())');

        editor.type(')');
        expect(model.getLineContent(1), 'x=(())');
      });
    });

    test('issue #205598 - retains auto-closed actions created by a reentrant decorations listener', () {
      usingCursor([''], languageId: _kAutoClosing, (editor, model) {
        for (final (i, expected) in const [
          '()()',
          '(())()',
          '((()))()',
        ].indexed) {
          editor.executeEdits(
            'test',
            [SingleEditOperation(range: model.fullModelRange, text: '')],
            const [Selection(1, 1, 1, 1)],
          );
          for (var pair = 0; pair <= i; pair++) {
            editor.type('(');
          }
          var armed = true;
          final listener = model.onDidChangeDecorations.listen((_) {
            if (armed) {
              armed = false;
              editor.type('(');
            }
          });
          editor.position = Position(1, model.getLineMaxColumn(1));
          listener.dispose();
          editor
            ..type(')')
            ..position = const Position(1, 1);
          expect(model.getValue(), expected);
          expect(
            model.getAllDecorations().where(
              (decoration) =>
                  decoration.options.description.startsWith('auto-closed-'),
            ),
            isEmpty,
          );
        }
      });
    });

    test('issue #118270 - auto closing deletes only those characters that it inserted', () {
      usingCursor(['', 'y=();'], languageId: _kAutoClosing, (editor, model) {
        editor.expectPosition(1, 1);

        editor.type('x=(');
        expect(model.getLineContent(1), 'x=()');

        editor.type('asd');
        expect(model.getLineContent(1), 'x=(asd)');

        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getLineContent(1), 'x=()');

        // delete closing char!
        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getLineContent(1), 'x=');

        // do not delete closing char!
        editor.selections = const [Selection(2, 4, 2, 4)];
        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getLineContent(2), 'y=);');
      });
    });

    test('issue #78527 - does not close quote on odd count', () {
      usingCursor(
        ['std::cout << \'"\' << entryMap'],
        languageId: _kAutoClosing,
        (editor, model) {
          editor.selections = const [Selection(1, 29, 1, 29)];

          editor.type('[');
          expect(model.getLineContent(1), 'std::cout << \'"\' << entryMap[]');

          editor.type('"');
          expect(model.getLineContent(1), 'std::cout << \'"\' << entryMap[""]');

          editor.type('a');
          expect(
            model.getLineContent(1),
            'std::cout << \'"\' << entryMap["a"]',
          );

          editor.type('"');
          expect(
            model.getLineContent(1),
            'std::cout << \'"\' << entryMap["a"]',
          );

          editor.type(']');
          expect(
            model.getLineContent(1),
            'std::cout << \'"\' << entryMap["a"]',
          );
        },
      );
    });

    test('issue #85983 - editor.autoClosingBrackets: beforeWhitespace is incorrect for Python', () {
      const languageId = 'pythonMode';
      configurations.register(
        languageId,
        const LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(open: '{', close: '}'),
            AutoClosingPairConditional(open: '[', close: ']'),
            AutoClosingPairConditional(open: '(', close: ')'),
            AutoClosingPairConditional(
              open: '"',
              close: '"',
              notIn: ['string'],
            ),
            AutoClosingPairConditional(
              open: 'r"',
              close: '"',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: 'R"',
              close: '"',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: 'u"',
              close: '"',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: 'U"',
              close: '"',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: 'f"',
              close: '"',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: 'F"',
              close: '"',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: 'b"',
              close: '"',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: 'B"',
              close: '"',
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: "'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: "r'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: "R'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: "u'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: "U'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: "f'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: "F'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: "b'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: "B'",
              close: "'",
              notIn: ['string', 'comment'],
            ),
            AutoClosingPairConditional(
              open: '`',
              close: '`',
              notIn: ['string'],
            ),
          ],
        ),
      );

      usingCursor(
        ["foo'hello'"],
        languageId: languageId,
        options: EditorOptions(autoClosingBrackets: .beforeWhitespace),
        (editor, model) {
          editor.expectType(1, 4, '(', '(', 'does not auto close @ (1, 4)');
        },
      );
    });

    test('issue #78975 - Parentheses swallowing does not work when parentheses are inserted by autocomplete', () {
      usingCursor(['<div id'], languageId: _kAutoClosing, (editor, model) {
        editor.selections = const [Selection(1, 8, 1, 8)];

        editor.executeEdits(
          'snippet',
          const [SingleEditOperation(range: Range(1, 6, 1, 8), text: 'id=""')],
          const [Selection(1, 10, 1, 10)],
        );
        expect(model.getLineContent(1), '<div id=""');

        editor.type('a');
        expect(model.getLineContent(1), '<div id="a"');

        editor.type('"');
        expect(model.getLineContent(1), '<div id="a"');
      });
    });

    test('issue #315131 - Parentheses inserted by a suggestion are tracked as auto-closed', () {
      usingCursor(['flo'], languageId: _kAutoClosing, (editor, model) {
        editor.selections = const [Selection(1, 4, 1, 4)];

        editor.executeEdits(
          'suggest',
          const [
            SingleEditOperation(range: Range(1, 1, 1, 4), text: 'floor()'),
          ],
          const [Selection(1, 7, 1, 7)],
        );
        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getLineContent(1), 'floor');
      });
    });

    test('issue #78833 - Add config to use old brackets/quotes overtyping', () {
      usingCursor(
        ['', 'y=();'],
        languageId: _kAutoClosing,
        options: EditorOptions(autoClosingOvertype: .always),
        (editor, model) {
          editor.expectPosition(1, 1);

          editor.type('x=(');
          expect(model.getLineContent(1), 'x=()');

          editor.type(')');
          expect(model.getLineContent(1), 'x=()');

          editor.selections = const [Selection(1, 4, 1, 4)];
          editor.type(')');
          expect(model.getLineContent(1), 'x=()');

          editor.selections = const [Selection(2, 4, 2, 4)];
          editor.type(')');
          expect(model.getLineContent(2), 'y=();');
        },
      );
    });

    test('issue #15825: accents on mac US intl keyboard', () {
      usingCursor([], languageId: _kAutoClosing, (editor, model) {
        editor.expectPosition(1, 1);

        // Typing ` + e on the mac US intl kb layout
        editor.viewModel.startComposition();
        editor.type('`');
        editor.compositionType('è', 1, 0, 0);
        editor.viewModel.endComposition();

        expect(model.getValue(), 'è');
      });
    });

    test('issue #90016: allow accents on mac US intl keyboard to surround selection', () {
      usingCursor(['test'], languageId: _kAutoClosing, (editor, model) {
        editor.selections = const [Selection(1, 1, 1, 5)];

        // Typing ` + e on the mac US intl kb layout
        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType("'", 1, 0, 0);
        editor.compositionType("'", 1, 0, 0);
        editor.viewModel.endComposition();

        expect(model.getValue(), "'test'");
      });
    });

    test('issue #53357: Over typing ignores characters after backslash', () {
      usingCursor(['console.log();'], languageId: _kAutoClosing, (
        editor,
        model,
      ) {
        editor.selections = const [Selection(1, 13, 1, 13)];

        editor.type("'");
        expect(model.getValue(), "console.log('');");

        editor.type('it');
        expect(model.getValue(), "console.log('it');");

        editor.type('\\');
        expect(model.getValue(), "console.log('it\\');");

        editor.type("'");
        expect(model.getValue(), "console.log('it\\'');");
      });
    });

    test("issue #84998: Overtyping Brackets doesn't work after backslash", () {
      usingCursor([''], languageId: _kAutoClosing, (editor, model) {
        editor.selections = const [Selection(1, 1, 1, 1)];

        editor.type('\\');
        expect(model.getValue(), '\\');

        editor.type('(');
        expect(model.getValue(), '\\()');

        editor.type('abc');
        expect(model.getValue(), '\\(abc)');

        editor.type('\\');
        expect(model.getValue(), '\\(abc\\)');

        editor.type(')');
        expect(model.getValue(), '\\(abc\\)');
      });
    });

    test('issue #2773: Accents (´`¨^, others?) are inserted in the wrong position (Mac)', () {
      usingCursor(['hello', 'world'], languageId: _kAutoClosing, (
        editor,
        model,
      ) {
        editor.expectPosition(1, 1);

        // Typing ` and pressing shift+down on the mac US intl kb layout
        // Here we're just replaying what the cursor gets
        editor.viewModel.startComposition();
        editor.type('`');
        editor.moveDown(select: true);
        editor.compositionType('`', 1, 0, 0);
        editor.compositionType('`', 1, 0, 0);
        editor.viewModel.endComposition();

        expect(model.getValue(), '`hello\nworld');
        editor.expectSelection(1, 2, 2, 2);
      });
    });

    // Only a text that replaces no character beside the cursors takes the place of a
    // selection. Otherwise the selection is newer than what is composed.
    for (final (before, after) in [(1, 0), (0, 1)]) {
      test('a composed text that replaces $before characters before the cursor '
          'and $after behind it leaves a selection', () {
        usingCursor(['hello'], (editor, model) {
          editor
            ..viewModel.startComposition()
            ..selection = const Selection(1, 2, 1, 4)
            ..compositionType('é', before, after, 0);
          expect(model.getValue(), 'hello');
          editor.expectSelection(1, 2, 1, 4);
        });
      });
    }

    // The input method moves its cursor in what it shows, or says nothing new.
    for (final delta in [0, -1]) {
      test(
        'an empty composed text that moves by $delta deletes no selection',
        () {
          usingCursor(['hello'], (editor, model) {
            editor
              ..selections = const [
                Selection(1, 2, 1, 2),
                Selection(1, 3, 1, 5),
              ]
              ..viewModel.startComposition()
              ..compositionType('', 0, 0, delta);
            expect(model.getValue(), 'hello');
          });
        },
      );
    }

    test('issue #26820: auto close quotes when not used as accents', () {
      usingCursor([''], languageId: _kAutoClosing, (editor, model) {
        editor.expectPosition(1, 1);

        // on the mac US intl kb layout

        // Typing ' + space
        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType("'", 1, 0, 0);
        editor.viewModel.endComposition();
        expect(model.getValue(), "''");

        // Typing one more ' + space
        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType("'", 1, 0, 0);
        editor.viewModel.endComposition();
        expect(model.getValue(), "''");

        // Typing ' as a closing tag
        model.setValue("'abc");
        editor.selections = const [Selection(1, 5, 1, 5)];
        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType("'", 1, 0, 0);
        editor.viewModel.endComposition();

        expect(model.getValue(), "'abc'");

        // quotes before the newly added character are all paired.
        model.setValue("'abc'def ");
        editor.selections = const [Selection(1, 10, 1, 10)];
        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType("'", 1, 0, 0);
        editor.viewModel.endComposition();

        expect(model.getValue(), "'abc'def ''");

        // No auto closing if there is non-whitespace character after the cursor
        model.setValue('abc');
        editor.selections = const [Selection(1, 1, 1, 1)];
        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType("'", 1, 0, 0);
        editor.viewModel.endComposition();

        // No auto closing if it's after a word.
        model.setValue('abc');
        editor.selections = const [Selection(1, 4, 1, 4)];
        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType("'", 1, 0, 0);
        editor.viewModel.endComposition();

        expect(model.getValue(), "abc'");
      });
    });

    test('issue #144690: Quotes do not overtype when using US Intl PC keyboard layout', () {
      usingCursor([''], languageId: _kAutoClosing, (editor, model) {
        editor.expectPosition(1, 1);

        // Pressing ' + ' + ;

        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType("'", 1, 0, 0);
        editor.compositionType("'", 1, 0, 0);
        editor.viewModel.endComposition();
        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType("';", 1, 0, 0);
        editor.compositionType("';", 2, 0, 0);
        editor.viewModel.endComposition();

        expect(model.getValue(), "'';");
      });
    });

    test('issue #144693: Typing a quote using US Intl PC keyboard layout always surrounds words', () {
      usingCursor(['const hello = 3;'], languageId: _kAutoClosing, (
        editor,
        model,
      ) {
        editor.selections = const [Selection(1, 7, 1, 12)];

        // Pressing ' + e

        editor.viewModel.startComposition();
        editor.type("'");
        editor.compositionType('é', 1, 0, 0);
        editor.compositionType('é', 1, 0, 0);
        editor.viewModel.endComposition();

        expect(model.getValue(), 'const é = 3;');
      });
    });

    test('issue #82701: auto close does not execute when IME is canceled via backspace', () {
      usingCursor(['{}'], languageId: _kAutoClosing, (editor, model) {
        editor.selections = const [Selection(1, 2, 1, 2)];

        // Typing a + backspace
        editor.viewModel.startComposition();
        editor.type('a');
        editor.compositionType('', 1, 0, 0);
        editor.viewModel.endComposition();
        expect(model.getValue(), '{}');
      });
    });

    test('issue #20891: All cursors should do the same thing', () {
      usingCursor(['var a = asd'], languageId: _kAutoClosing, (editor, model) {
        editor.selections = const [
          Selection(1, 9, 1, 9),
          Selection(1, 12, 1, 12),
        ];

        // type a `
        editor.type('`');

        expect(model.getValue(), 'var a = `asd`');
      });
    });

    test('issue #41825: Special handling of quotes in surrounding pairs', () {
      const languageId = 'myMode';
      configurations.register(
        languageId,
        const LanguageConfiguration(
          surroundingPairs: [
            AutoClosingPair(open: '"', close: '"'),
            AutoClosingPair(open: "'", close: "'"),
          ],
        ),
      );

      final model = createModel(["var x = 'hi';"], languageId: languageId);

      withEditor(model, (editor) {
        editor.selections = const [
          Selection(1, 9, 1, 10),
          Selection(1, 12, 1, 13),
        ];
        editor.type('"');
        expect(model.getValue(eol: .lf), 'var x = "hi";');

        editor.selections = const [
          Selection(1, 9, 1, 10),
          Selection(1, 12, 1, 13),
        ];
        editor.type("'");
        expect(model.getValue(eol: .lf), "var x = 'hi';");
      });
    });

    test('All cursors should do the same thing when deleting left', () {
      usingCursor(['var a = ()'], languageId: _kAutoClosing, (editor, model) {
        editor.selections = const [
          Selection(1, 4, 1, 4),
          Selection(1, 10, 1, 10),
        ];

        // delete left
        CoreEditingCommands.deleteLeft.execute(editor);

        expect(model.getValue(), 'va a = )');
      });
    });

    test('issue #7100: Mouse word selection is strange when non-word character is at the end of line', () {
      usingCursor(
        [
          'before.a',
          'before',
          'hello:',
          'there:',
          'this is strange:',
          'here',
          'it',
          'is',
        ],
        (editor, model) {
          CoreNavigationCommands.wordSelect.execute(
            editor,
            const MoveToArguments(position: Position(3, 7)),
          );
          editor.expectSelection(3, 7, 3, 7);

          CoreNavigationCommands.wordSelectDrag.execute(
            editor,
            const MoveToArguments(position: Position(4, 7)),
          );
          editor.expectSelection(3, 7, 4, 7);
        },
      );
    });

    test('issue #112039: shift-continuing a double/triple-click and drag selection does not remember its starting mode', () {
      usingCursor(['just some text', 'and another line', 'and another one'], (
        editor,
        model,
      ) {
        CoreNavigationCommands.wordSelect.execute(
          editor,
          const MoveToArguments(position: Position(2, 6)),
        );
        CoreNavigationCommands.moveToSelect.execute(
          editor,
          const MoveToArguments(position: Position(1, 8)),
        );
        editor.expectSelection(2, 12, 1, 6);
      });
    });

    test('issue #158236: Shift click selection does not work on line number indicator', () {
      usingCursor(['just some text', 'and another line', 'and another one'], (
        editor,
        model,
      ) {
        CoreNavigationCommands.moveTo.execute(
          editor,
          const MoveToArguments(position: Position(3, 5)),
        );
        CoreNavigationCommands.lineSelectDrag.execute(
          editor,
          const MoveToArguments(position: Position(2, 1)),
        );
        editor.expectSelection(3, 5, 2, 1);
      });
    });

    test('issue #111513: Text gets automatically selected when typing at the same location in another editor', () {
      usingCursor(['just', '', 'some text'], (editor, model) {
        editor.position = const Position(2, 1);
        withEditor(model, (other) {
          other
            ..position = const Position(2, 1)
            ..type('e')
            ..expectPosition(2, 2);
          editor.expectPosition(2, 2);
        });
      });
    });
  });

  group('Undo stops', () {
    for (final (name, deleteCommand, expectedLine, expectedSelection) in const [
      (
        'there is an undo stop between typing and deleting left',
        CoreEditingCommands.deleteLeft,
        'A fir line',
        Selection(1, 6, 1, 6),
      ),
      (
        'there is an undo stop between typing and deleting right',
        CoreEditingCommands.deleteRight,
        'A firstine',
        Selection(1, 8, 1, 8),
      ),
    ]) {
      test(name, () {
        usingCursor(['A  line', 'Another line'], (editor, model) {
          editor.selections = const [Selection(1, 3, 1, 3)];
          editor.type('first');
          expect(model.getLineContent(1), 'A first line');
          editor.expectSelection(1, 8, 1, 8);

          deleteCommand.execute(editor);
          deleteCommand.execute(editor);
          expect(model.getLineContent(1), expectedLine);
          editor.expectSelections([expectedSelection]);

          CoreEditingCommands.undo.execute(editor);
          expect(model.getLineContent(1), 'A first line');
          editor.expectSelection(1, 8, 1, 8);

          CoreEditingCommands.undo.execute(editor);
          expect(model.getLineContent(1), 'A  line');
          editor.expectSelection(1, 3, 1, 3);
        });
      });
    }

    test('there is an undo stop between deleting left and typing', () {
      usingCursor(['A  line', 'Another line'], (editor, model) {
        editor.selections = const [Selection(2, 8, 2, 8)];
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getLineContent(2), ' line');
        editor.expectSelection(2, 1, 2, 1);

        editor.type('Second');
        expect(model.getLineContent(2), 'Second line');
        editor.expectSelection(2, 7, 2, 7);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(2), ' line');
        editor.expectSelection(2, 1, 2, 1);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(2), 'Another line');
        editor.expectSelection(2, 8, 2, 8);
      });
    });

    test('there is an undo stop between deleting left and deleting right', () {
      usingCursor(['A  line', 'Another line'], (editor, model) {
        editor.selections = const [Selection(2, 8, 2, 8)];
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getLineContent(2), ' line');
        editor.expectSelection(2, 1, 2, 1);

        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        expect(model.getLineContent(2), '');
        editor.expectSelection(2, 1, 2, 1);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(2), ' line');
        editor.expectSelection(2, 1, 2, 1);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(2), 'Another line');
        editor.expectSelection(2, 8, 2, 8);
      });
    });

    test('there is an undo stop between deleting right and typing', () {
      usingCursor(['A  line', 'Another line'], (editor, model) {
        editor.selections = const [Selection(2, 9, 2, 9)];
        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        expect(model.getLineContent(2), 'Another ');
        editor.expectSelection(2, 9, 2, 9);

        editor.type('text');
        expect(model.getLineContent(2), 'Another text');
        editor.expectSelection(2, 13, 2, 13);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(2), 'Another ');
        editor.expectSelection(2, 9, 2, 9);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(2), 'Another line');
        editor.expectSelection(2, 9, 2, 9);
      });
    });

    test('there is an undo stop between deleting right and deleting left', () {
      usingCursor(['A  line', 'Another line'], (editor, model) {
        editor.selections = const [Selection(2, 9, 2, 9)];
        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        CoreEditingCommands.deleteRight.execute(editor);
        expect(model.getLineContent(2), 'Another ');
        editor.expectSelection(2, 9, 2, 9);

        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        CoreEditingCommands.deleteLeft.execute(editor);
        expect(model.getLineContent(2), 'An');
        editor.expectSelection(2, 3, 2, 3);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(2), 'Another ');
        editor.expectSelection(2, 9, 2, 9);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(2), 'Another line');
        editor.expectSelection(2, 9, 2, 9);
      });
    });

    test('inserts undo stop when typing space', () {
      usingCursor(['A  line', 'Another line'], (editor, model) {
        editor.selections = const [Selection(1, 3, 1, 3)];
        editor.type('first and interesting');
        expect(model.getLineContent(1), 'A first and interesting line');
        editor.expectSelection(1, 24, 1, 24);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(1), 'A first and line');
        editor.expectSelection(1, 12, 1, 12);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(1), 'A first line');
        editor.expectSelection(1, 8, 1, 8);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getLineContent(1), 'A  line');
        editor.expectSelection(1, 3, 1, 3);
      });
    });

    test('can undo typing and EOL change in one undo stop', () {
      usingCursor(['A  line', 'Another line'], (editor, model) {
        editor.selections = const [Selection(1, 3, 1, 3)];
        editor.type('first');
        expect(model.getValue(), 'A first line\nAnother line');
        editor.expectSelection(1, 8, 1, 8);

        model.pushEol(.crlf);
        expect(model.getValue(), 'A first line\r\nAnother line');
        editor.expectSelection(1, 8, 1, 8);

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(), 'A  line\nAnother line');
        editor.expectSelection(1, 3, 1, 3);
      });
    });

    test('issue #93585: Undo multi cursor edit corrupts document', () {
      usingCursor(['hello world', 'hello world'], (editor, model) {
        editor.selections = const [
          Selection(2, 7, 2, 12),
          Selection(1, 7, 1, 12),
        ];
        editor.type('no');
        expect(model.getValue(), 'hello no\nhello no');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(), 'hello world\nhello world');
      });
    });

    test('there is a single undo stop for consecutive whitespaces', () {
      usingCursor([''], insertSpaces: false, (editor, model) {
        editor.type('a');
        editor.type('b');
        editor.type(' ');
        editor.type(' ');
        editor.type('c');
        editor.type('d');

        expect(model.getValue(eol: .lf), 'ab  cd');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), 'ab  ');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), 'ab');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), '');
      });
    });

    test('there is no undo stop after a single whitespace', () {
      usingCursor([''], insertSpaces: false, (editor, model) {
        editor.type('a');
        editor.type('b');
        editor.type(' ');
        editor.type('c');
        editor.type('d');

        expect(model.getValue(eol: .lf), 'ab cd');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), 'ab');

        CoreEditingCommands.undo.execute(editor);
        expect(model.getValue(eol: .lf), '');
      });
    });
  });

  group('Overtype Mode', () {
    setUp(() => globalInputMode.mode = .overtype);
    tearDown(() => globalInputMode.mode = .insert);
    test('simple type', () {
      usingCursor(['123456789', '123456789'], insertSpaces: false, (
        editor,
        model,
      ) {
        editor.selections = const [Selection(1, 3, 1, 3)];
        editor.type('a');
        expect(model.getValue(eol: .lf), ['12a456789', '123456789'].join('\n'));

        editor.selections = const [Selection(1, 9, 1, 9)];
        editor.type('bbb');
        expect(
          model.getValue(eol: .lf),
          ['12a45678bbb', '123456789'].join('\n'),
        );
      });
    });

    test('multi-line selection type', () {
      usingCursor(['123456789', '123456789'], insertSpaces: false, (
        editor,
        model,
      ) {
        editor.selections = const [Selection(1, 5, 2, 3)];
        editor.type('cc');
        expect(model.getValue(eol: .lf), ['1234cc456789'].join('\n'));
      });
    });

    test('simple paste', () {
      usingCursor(['123456789', '123456789'], insertSpaces: false, (
        editor,
        model,
      ) {
        editor.selections = const [Selection(1, 5, 1, 5)];
        editor.viewModel.paste('cc');
        expect(model.getValue(eol: .lf), ['1234cc789', '123456789'].join('\n'));

        editor.selections = const [Selection(1, 5, 1, 5)];
        editor.viewModel.paste('dddddddd');
        expect(
          model.getValue(eol: .lf),
          ['1234dddddddd', '123456789'].join('\n'),
        );
      });
    });

    test('multi-line selection paste', () {
      usingCursor(['123456789', '123456789'], insertSpaces: false, (
        editor,
        model,
      ) {
        editor.selections = const [Selection(1, 5, 2, 3)];
        editor.viewModel.paste('cc');
        expect(model.getValue(eol: .lf), ['1234cc456789'].join('\n'));
      });
    });

    test('paste multi-line text', () {
      usingCursor(['123456789', '123456789'], insertSpaces: false, (
        editor,
        model,
      ) {
        editor.selections = const [Selection(1, 5, 1, 5)];
        editor.viewModel.paste(['aaaaaaa', 'bbbbbbb'].join('\n'));
        expect(
          model.getValue(eol: .lf),
          ['1234aaaaaaa', 'bbbbbbb', '123456789'].join('\n'),
        );
      });
    });

    test('composition type', () {
      usingCursor(['123456789', '123456789'], insertSpaces: false, (
        editor,
        model,
      ) {
        editor.selections = const [Selection(1, 5, 1, 5)];
        editor.viewModel.startComposition();
        editor.compositionType('セ', 0, 0, 0);
        expect(
          model.getValue(eol: .lf),
          ['1234セ56789', '123456789'].join('\n'),
        );

        editor.viewModel.endComposition();
        expect(model.getValue(eol: .lf), ['1234セ6789', '123456789'].join('\n'));
      });
    });
  });
}
