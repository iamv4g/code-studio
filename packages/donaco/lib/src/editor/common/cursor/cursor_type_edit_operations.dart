import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../base/common/strings.dart' as strings;
import '../commands/column_selection_paste_command.dart';
import '../commands/replace_command.dart';
import '../commands/shift_command.dart';
import '../commands/surround_selection_command.dart';
import '../config/editor_options.dart';
import '../core/clamped_substring.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../core/word_character_classifier.dart';
import '../cursor_common.dart';
import '../editor_common.dart';
import '../languages/auto_indent.dart';
import '../languages/enter_action.dart';
import '../languages/language_configuration.dart';
import '../languages/language_configuration_registry.dart';
import '../languages/supports.dart';
import '../model.dart';
import 'command_executor.dart' show SkipCommand;

/// The text that opens a pair, and what is inserted to close it.
typedef _ClosingPair = ({String open, String close});

final _onlyWhitespace = RegExp(r'^\s*$');
final _notSpaceOrTab = RegExp(r'[^ \t]');

/// Types a character that changes the indentation of its line, such as `}`.
class const AutoIndentOperation(
  final CursorConfiguration config,
  final ITextModel model,
) {
  /// Null if the indentation of any line stays as it is.
  EditOperationResult? getEdits(List<Selection> selections, String character) {
    if (!(config.autoIndent >= .full) ||
        !selections.every(
          (selection) => model.tokenization.isCheapToTokenize(
            selection.endPosition.lineNumber,
          ),
        )) {
      return null;
    }

    final indentations = <String>[];
    for (final selection in selections) {
      final indentation = _findIndentation(selection, character);
      if (indentation == null) {
        // Auto indentation failed
        return null;
      }
      indentations.add(indentation);
    }

    final pair = AutoClosingOpenCharacterOperation(
      config,
      model,
    )._findPair(selections, character, isAlreadyTyped: false);
    if (pair != null && pair.open.length <= character.length) {
      // Apply both auto closing pair edits and auto indentation edits
      return _typingResult([
        for (final (i, selection) in selections.indexed)
          _TypeWithIndentationAndAutoClosingCommand(
            _getEdit(indentations[i], selection),
            selection,
            character,
            pair.close,
          ),
      ]);
    }

    // Apply only auto indentation edits
    final commands = [
      for (final (i, selection) in selections.indexed)
        if (_getEdit(indentations[i], selection) case (
          :final range,
          :final text,
        ))
          _replace(range, '$text$character'),
    ];
    return pair == null
        ? _typingResult(commands)
        : AutoClosingOpenCharacterOperation(
            config,
            model,
          )._typeAndCloseWithUndoStop(commands, character, pair.close);
  }

  String? _findIndentation(Selection selection, String character) {
    final indentation =
        AutoIndent(
          config.autoIndent,
          config.languageConfigurationService,
        ).getIndentActionForType(
          model,
          selection,
          character,
          .fromConfiguration(config),
          config.autoClosingPairs,
        );
    if (indentation == null) return null;

    final current = getIndentationAtPosition(
      model,
      selection.startLineNumber,
      selection.startColumn,
    );
    return indentation == config.normalizeIndentation(current)
        ? null
        : indentation;
  }

  /// Replaces the line up to the end of [selection], without the character that
  /// is typed.
  ({Range range, String text}) _getEdit(
    String indentation,
    Selection selection,
  ) {
    final lineNumber = selection.startLineNumber;
    final firstNonWhitespaceColumn = model.getLineFirstNonWhitespaceColumn(
      lineNumber,
    );
    // With a cursor inside of the indentation this is the white space between
    // it and the text.
    final prefix = firstNonWhitespaceColumn == 0
        ? ''
        : model
              .getLineContent(lineNumber)
              .clampedSubstring(
                firstNonWhitespaceColumn - 1,
                selection.startColumn - 1,
              );
    return (
      range: Range(lineNumber, 1, selection.endLineNumber, selection.endColumn),
      text: '${config.normalizeIndentation(indentation)}$prefix',
    );
  }
}

/// Types a closing character over the one that is there.
class const AutoClosingOvertypeOperation(
  final CursorConfiguration config,
  final ITextModel model,
) {
  /// Null if not every cursor is before such a character. With the option `auto`
  /// it must be one of [autoClosedCharacters], which the editor has typed.
  EditOperationResult? getEdits(
    EditOperationType prevEditOperationType,
    List<Selection> selections,
    List<Range> autoClosedCharacters,
    String character,
  ) => _isOvertype(selections, autoClosedCharacters, character)
      ? EditOperationResult(
          .typingOther,
          [
            for (final Selection(:position) in selections)
              ReplaceCommand(_characterAfter(position), character),
          ],
          shouldPushStackElementBefore: _startsNewStep(
            prevEditOperationType,
            .typingOther,
          ),
          shouldPushStackElementAfter: false,
        )
      : null;

  /// The same after an input method has typed [character].
  EditOperationResult? getEditsAfterComposition(
    List<Selection> selections,
    List<Range> autoClosedCharacters,
    String character,
  ) => _isOvertype(selections, autoClosedCharacters, character)
      ? _typingResult([
          // Unfortunately, the close character is at this point "doubled", so
          // we need to delete it...
          for (final Selection(:position) in selections)
            ReplaceCommand(_characterAfter(position), ''),
        ])
      : null;

  static Range _characterAfter(Position position) => Range(
    position.lineNumber,
    position.column,
    position.lineNumber,
    position.column + 1,
  );

  bool _isOvertype(
    List<Selection> selections,
    List<Range> autoClosedCharacters,
    String character,
  ) {
    if (config.autoClosingOvertype == .never ||
        !config.autoClosingPairs.autoClosingPairsCloseSingleChar.containsKey(
          character,
        )) {
      return false;
    }

    final isTypingQuote = isQuote(character);

    /// Must over-type a closing character typed by the editor
    final autoClosed = config.autoClosingOvertype == .auto
        ? {for (final range in autoClosedCharacters) range.startPosition}
        : null;
    return selections.every((selection) {
      if (!selection.isEmpty) return false;
      final Selection(:position) = selection;
      final offset = position.column - 1;
      final lineText = model.getLineContent(position.lineNumber);
      return offset < lineText.length &&
          lineText[offset] == character &&
          // Do not over-type quotes after a backslash. Upstream does it after
          // one that is the first character of the line.
          !(isTypingQuote && offset > 1 && lineText[offset - 1] == r'\') &&
          (autoClosed == null || autoClosed.contains(position));
    });
  }
}

/// Types the last character of a text that opens a pair, and closes the pair.
class const AutoClosingOpenCharacterOperation(
  final CursorConfiguration config,
  final ITextModel model,
) {
  /// With [isAlreadyTyped] an input method has typed [character] before.
  ///
  /// Null if there is no pair to close at every cursor.
  EditOperationResult? getEdits(
    List<Selection> selections,
    String character, {
    required bool isAlreadyTyped,
  }) {
    final pair = _findPair(
      selections,
      character,
      isAlreadyTyped: isAlreadyTyped,
    );
    if (pair == null) return null;
    if (!isAlreadyTyped && pair.open.length > character.length) {
      return _typeAndCloseWithUndoStop(
        [for (final selection in selections) _replace(selection, character)],
        character,
        pair.close,
      );
    }
    return _typingResult([
      for (final selection in selections)
        _TypeWithAutoClosingCommand(
          selection,
          character,
          pair.close,
          insertsOpenCharacter: !isAlreadyTyped,
        ),
    ]);
  }

  /// Runs [typeCommands], which type [character], and then inserts [close]
  /// behind it with an undo stop in between.
  ///
  /// This way, undo first removes only the auto-closed characters and keeps a
  /// typed multi-character opening pair (e.g. `begin`).
  EditOperationResult _typeAndCloseWithUndoStop(
    List<ICommand> typeCommands,
    String character,
    String close,
  ) {
    final expectedVersionId = model.versionId + 1;

    bool isBehindCharacter(Selection selection) {
      final Selection(:isEmpty, position: Position(:lineNumber, :column)) =
          selection;
      // If the line has less text before the cursor, the text of the range is
      // shorter than the character.
      final start = column - character.length;
      return isEmpty &&
          model.getValueInRange(Range(lineNumber, start, lineNumber, column)) ==
              character;
    }

    return EditOperationResult(
      .typingOther,
      typeCommands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
      followUp: (selections) =>
          model.versionId == expectedVersionId &&
              selections.length == typeCommands.length &&
              selections.every(isBehindCharacter)
          ? EditOperationResult(
              .typingOther,
              [
                for (final selection in selections)
                  _TypeWithAutoClosingCommand(
                    selection,
                    character,
                    close,
                    insertsOpenCharacter: false,
                  ),
              ],
              shouldPushStackElementBefore: false,
              shouldPushStackElementAfter: false,
            )
          : null,
    );
  }

  /// Returns the auto-closing pair whose opening ends with [character], together
  /// with the closing characters to insert.
  ///
  /// This is called both when typing (regularly) and when composition ends. This
  /// means that we need to work with a text buffer where sometimes [character]
  /// is not there (it is being typed right now) or with a text buffer where it
  /// has already been typed.
  _ClosingPair? _findPair(
    List<Selection> selections,
    String character, {
    required bool isAlreadyTyped,
  }) {
    if (!selections.every((selection) => selection.isEmpty)) return null;

    /// The conceptual positions before [character]. Those of [selections] are
    /// after it.
    final positions = [
      for (final Selection(:position) in selections)
        isAlreadyTyped ? position.delta(0, -character.length) : position,
    ];
    // Find the longest auto-closing open pair in case of multiple ending in
    // `character`, e.g. when having [f","] and [","], it picks [f","] if the
    // character before is f
    final pair = _findPairThatOpens(positions, character);
    if (pair == null) return null;

    final (strategy, shouldCloseBefore, checksBalance) = _getStrategy(
      pair,
      character,
    );
    if (strategy == .never) return null;

    // Sometimes, it is possible to have two auto-closing pairs that have a
    // containment relationship, e.g. when having [(,)] and [(*,*)]
    // - when typing (, the resulting state is (|)
    // - when typing *, the desired resulting state is (*|*), not (*|*))
    final containedClose = _findContainedPair(pair)?.close ?? '';
    var isContainedPairPresent = true;

    for (final (i, before) in positions.indexed) {
      final Position(:lineNumber, column: beforeColumn) = before;
      final lineText = model.getLineContent(lineNumber);
      final lineAfter = lineText.substring(selections[i].position.column - 1);

      if (!lineAfter.startsWith(containedClose)) {
        isContainedPairPresent = false;
      }
      // Only consider auto closing the pair if an allowed character follows or
      // if another autoclosed pair closing brace follows
      if (lineAfter.isNotEmpty &&
          !_isBeforeClosingBrace(lineAfter) &&
          !shouldCloseBefore(lineAfter[0])) {
        return null;
      }
      if (checksBalance &&
          // When 'always', always insert the closing bracket
          strategy != .always &&
          // Need to check character is not already typed so brackets are still
          // imbalanced
          !isAlreadyTyped &&
          model.bracketPairs.hasUnmatchedClosingBracketAfter(
            before,
            pair.open,
          )) {
        return null;
      }
      // Do not auto-close ' or " after a word character
      if (pair.open.length == 1 &&
          (character == "'" || character == '"') &&
          strategy != .always &&
          beforeColumn > 1 &&
          WordCharacterClassifier.forSeparators(config.wordSeparators)
                  .get(lineText.codeUnitAt(beforeColumn - 2)) ==
              .regular) {
        return null;
      }
      if (!_allowsPairAt(before, pair)) return null;
    }

    return (
      open: pair.open,
      close: isContainedPairPresent
          ? pair.close.substring(0, pair.close.length - containedClose.length)
          : pair.close,
    );
  }

  /// What the options say about [pair], and whether it is a bracket, for which
  /// the brackets behind it count.
  (EditorAutoClosingStrategy, ShouldAutoCloseBefore, bool) _getStrategy(
    StandardAutoClosingPairConditional pair,
    String character,
  ) {
    final (:quote, :bracket, :comment) = config.shouldAutoCloseBefore;
    if (isQuote(character)) return (config.autoClosingQuotes, quote, false);
    if (config.blockCommentStartToken case final token?
        when token.isNotEmpty && pair.open.contains(token)) {
      return (config.autoClosingComments, comment, false);
    }
    return (config.autoClosingBrackets, bracket, true);
  }

  /// Whether the tokens at [position] let [pair] close.
  bool _allowsPairAt(
    Position position,
    StandardAutoClosingPairConditional pair,
  ) {
    final Position(:lineNumber, :column) = position;
    final tokenization = model.tokenization;
    // Do not force tokenization
    if (!tokenization.isCheapToTokenize(lineNumber)) return false;

    tokenization.forceTokenization(lineNumber);
    final scopedLineTokens = ScopedLineTokens.atOffset(
      tokenization.getLineTokens(lineNumber),
      column - 1,
    );
    if (!pair.shouldAutoClose(
      scopedLineTokens,
      column - scopedLineTokens.firstCharOffset,
    )) {
      return false;
    }
    // Typing for example a quote could either start a new string, in which case
    // auto-closing is desirable or it could end a previously started string, in
    // which case auto-closing is not desirable
    //
    // In certain cases, it is really not possible to look at the previous token
    // to determine what would happen. That's why we do something really
    // unusual, we pretend to type a different character and ask the tokenizer
    // what the outcome of doing that is: after typing a neutral character, are
    // we in a string (i.e. the quote would most likely end a string) or not?
    return switch (pair.neutralCharacter) {
      final character? => pair.isOK(
        tokenization.getTokenTypeIfInsertingCharacter(
          lineNumber,
          column,
          character,
        ),
      ),
      null => true,
    };
  }

  /// Find another auto-closing pair that is contained by the one passed in.
  ///
  /// e.g. when having [(,)] and [(*,*)] as auto-closing pairs this method will
  /// find [(,)] as a containment pair for [(*,*)]
  StandardAutoClosingPairConditional? _findContainedPair(
    StandardAutoClosingPairConditional pair,
  ) {
    if (pair.open.length <= 1) return null;
    final close = pair.close;
    // get candidates with the same last character as close
    return _findLongest(
      config.autoClosingPairs.autoClosingPairsCloseByEnd[close.isEmpty
          ? ''
          : close[close.length - 1]],
      (candidate) =>
          candidate.open != pair.open &&
          pair.open.contains(candidate.open) &&
          close.endsWith(candidate.close),
    );
  }

  /// Determine if typing [character] at all [positions] results in an auto
  /// closing open sequence being typed.
  ///
  /// Auto closing open sequences can consist of multiple characters, which can
  /// lead to ambiguities. In such a case, the longest auto-closing open sequence
  /// is returned.
  StandardAutoClosingPairConditional? _findPairThatOpens(
    List<Position> positions,
    String character,
  ) => _findLongest(
    config.autoClosingPairs.autoClosingPairsOpenByEnd[character],
    (candidate) {
      final StandardAutoClosingPairConditional(:open, :beforeText) = candidate;
      if (open.length == 1 && beforeText == null) return true;
      final start = open.substring(0, open.length - 1);
      return positions.every((position) {
        final Position(:lineNumber, :column) = position;
        // As a range, which half of a surrogate pair before it makes longer, so
        // that nothing opens there.
        final before = Range(
          lineNumber,
          column - start.length,
          lineNumber,
          column,
        );
        return model.getValueInRange(before) == start &&
            candidate.shouldAutoCloseBefore(
              model.getLineContent(lineNumber).substring(0, column - 1) +
                  character,
            );
      });
    },
  );

  /// The one of [candidates] with the longest opening for which [test] is true,
  /// and the first of those.
  static StandardAutoClosingPairConditional? _findLongest(
    List<StandardAutoClosingPairConditional>? candidates,
    bool Function(StandardAutoClosingPairConditional candidate) test,
  ) {
    StandardAutoClosingPairConditional? result;
    for (final candidate in candidates ?? const <Never>[]) {
      if ((result == null || candidate.open.length > result.open.length) &&
          test(candidate)) {
        result = candidate;
      }
    }
    return result;
  }

  /// If the start of [lineAfter] can be interpreted as both a starting or ending
  /// brace, this is false.
  bool _isBeforeClosingBrace(String lineAfter) {
    final next = lineAfter[0];
    final AutoClosingPairs(
      :autoClosingPairsOpenByStart,
      :autoClosingPairsCloseByStart,
    ) = config.autoClosingPairs;
    return !(autoClosingPairsOpenByStart[next] ?? const []).any(
          (pair) => lineAfter.startsWith(pair.open),
        ) &&
        (autoClosingPairsCloseByStart[next] ?? const []).any(
          (pair) => lineAfter.startsWith(pair.close),
        );
  }
}

/// Puts a pair around what is selected.
class const SurroundSelectionOperation(
  final CursorConfiguration config,
  final ITextModel model,
) {
  /// Null if [character] replaces the selections.
  EditOperationResult? getEdits(List<Selection> selections, String character) {
    final close = getClosingCharacter(config, character);
    if (close == null ||
        !selections.every((selection) => _canSurround(selection, character))) {
      return null;
    }
    return EditOperationResult(
      .other,
      [
        for (final selection in selections)
          SurroundSelectionCommand(selection, character, close),
      ],
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
    );
  }

  /// What closes a pair around a selection if [character] is typed over it, or
  /// null if it does not surround the selection.
  static String? getClosingCharacter(
    CursorConfiguration config,
    String character,
  ) => switch (config.autoSurround) {
    .languageDefined => config.surroundingPairs[character],
    .quotes when isQuote(character) => config.surroundingPairs[character],
    .brackets when !isQuote(character) => config.surroundingPairs[character],
    .quotes || .brackets || .never => null,
  };

  bool _canSurround(Selection selection, String character) {
    if (selection.isEmpty || _hasOnlyWhitespace(selection)) return false;
    // Typing a quote character on top of another quote character
    // => disable surround selection type
    return !(isQuote(character) &&
        selection.startLineNumber == selection.endLineNumber &&
        selection.startColumn + 1 == selection.endColumn &&
        isQuote(model.getValueInRange(selection)));
  }

  bool _hasOnlyWhitespace(Selection selection) {
    final Selection(:startLineNumber, :endLineNumber) = selection;
    for (var line = startLineNumber; line <= endLineNumber; line++) {
      final lineText = model.getLineContent(line);
      final start = line == startLineNumber ? selection.startColumn - 1 : 0;
      final end = line == endLineNumber
          ? selection.endColumn - 1
          : lineText.length;
      if (_notSpaceOrTab.hasMatch(lineText.substring(start, end))) return false;
    }
    return true;
  }
}

/// Types a character that closes a bracket of a line above, and gives its line
/// the indentation of that one.
class const ElectricCharacterOperation(
  final CursorConfiguration config,
  final ITextModel model,
) {
  static const _maxDuration = Duration(milliseconds: 500);

  EditOperationResult? getEdits(
    EditOperationType prevEditOperationType,
    List<Selection> selections,
    String character,
  ) {
    // Electric characters make sense only when dealing with a single cursor,
    // as multiple cursors typing brackets for example would interfer with
    // bracket matching
    if (!(config.autoIndent >= .brackets)) return null;
    if (selections case [final selection]
        when selection.isEmpty &&
            config.electricChars.contains(character) &&
            model.tokenization.isCheapToTokenize(
              selection.position.lineNumber,
            )) {
      return _getEdits(prevEditOperationType, selection.position, character);
    }
    return null;
  }

  EditOperationResult? _getEdits(
    EditOperationType prevEditOperationType,
    Position position,
    String character,
  ) {
    final Position(:lineNumber, :column) = position;
    model.tokenization.forceTokenization(lineNumber);
    final lineTokens = model.tokenization.getLineTokens(lineNumber);
    final bracket = config
        .onElectricCharacter(character, lineTokens, column)
        ?.matchOpenBracket;
    if (bracket == null) return null;

    final lineText = lineTokens.lineContent;
    final match = model.bracketPairs.findMatchingBracketUp(
      bracket,
      Position(lineNumber, '$lineText$character'.lastIndexOf(bracket) + 1),
      _maxDuration,
    );
    if (match == null ||
        // matched something on the same line => no change in indentation
        match.startLineNumber == lineNumber) {
      return null;
    }

    final indentation = config.normalizeIndentation(
      strings.getLeadingWhitespace(model.getLineContent(match.startLineNumber)),
    );
    final firstNonBlankColumn = switch (model.getLineFirstNonWhitespaceColumn(
      lineNumber,
    )) {
      0 => column,
      final column => column,
    };
    final prefix = lineText.clampedSubstring(
      firstNonBlankColumn - 1,
      column - 1,
    );
    final text = '$indentation$prefix$character';
    return EditOperationResult(
      _getTypingOperation(text, prevEditOperationType),
      [ReplaceCommand(Range(lineNumber, 1, lineNumber, column), text)],
      shouldPushStackElementBefore: false,
      shouldPushStackElementAfter: true,
    );
  }
}

/// Starts a new line with the indentation that the language gives it.
class const EnterOperation(
  final CursorConfiguration config,
  final ITextModel model,
) {
  EditOperationResult getEdits(List<Selection> selections) =>
      _typingResult([for (final selection in selections) _enter(selection)]);

  /// The commands that start a line above that of each cursor.
  List<ICommand> insertLineBefore(List<Selection> selections) => [
    for (final Selection(position: Position(:lineNumber)) in selections)
      lineNumber == 1
          ? const ReplaceCommandWithoutChangingPosition(Range(1, 1, 1, 1), '\n')
          : _enterBehindLine(lineNumber - 1),
  ];

  /// The commands that start a line below that of each cursor.
  List<ICommand> insertLineAfter(List<Selection> selections) => [
    for (final Selection(position: Position(:lineNumber)) in selections)
      _enterBehindLine(lineNumber),
  ];

  /// The commands that start a line and leave the cursors where they are.
  List<ICommand> insertLineBreak(List<Selection> selections) => [
    for (final selection in selections) _enter(selection, keepsPosition: true),
  ];

  ICommand _enterBehindLine(int lineNumber) => _enter(
    Range.fromPositions(
      Position(lineNumber, model.getLineMaxColumn(lineNumber)),
    ),
  );

  ICommand _enter(Range range, {bool keepsPosition = false}) {
    /// Inserts a line that starts with [indentation], and with what [lineAfter]
    /// says the one after it.
    ICommand insert(
      String indentation, {
      String lineAfter = '',
      int lineDelta = 0,
      int columnDelta = 0,
      Range? over,
    }) {
      final text = '\n$indentation$lineAfter';
      return keepsPosition
          ? ReplaceCommandWithoutChangingPosition(
              over ?? range,
              text,
              insertsAutoWhitespace: true,
            )
          : ReplaceCommandWithOffsetCursorState(
              over ?? range,
              text,
              lineNumberDeltaOffset: lineDelta,
              columnDeltaOffset: columnDelta,
              insertsAutoWhitespace: true,
            );
    }

    final CursorConfiguration(:autoIndent, :normalizeIndentation) = config;
    if (autoIndent == .none) return insert('');

    /// The indentation of the line, as far as it is before the range.
    String keepIndentation() => normalizeIndentation(
      getIndentationAtPosition(model, range.startLineNumber, range.startColumn),
    );
    if (autoIndent == .keep ||
        !model.tokenization.isCheapToTokenize(range.startLineNumber)) {
      return insert(keepIndentation());
    }

    if (getEnterAction(
          autoIndent,
          model,
          range,
          config.languageConfigurationService,
        )
        case CompleteEnterAction(
              :final indentAction,
              :final indentation,
              :final appendText,
            )?) {
      switch (indentAction) {
        case .none || .indent:
          return insert(normalizeIndentation('$indentation$appendText'));
        case .indentOutdent:
          // Ultra special
          final normal = normalizeIndentation(indentation);
          final increased = normalizeIndentation('$indentation$appendText');
          return insert(
            increased,
            lineAfter: '\n$normal',
            lineDelta: -1,
            columnDelta: increased.length - normal.length,
          );
        case .outdent:
          final actual = IndentConverter.fromConfiguration(config)
              .unshiftIndent(indentation);
          return insert(normalizeIndentation('$actual$appendText'));
      }
    }

    final afterEnter = AutoIndent(
      autoIndent,
      config.languageConfigurationService,
    ).getIndentForEnter(model, range, .fromConfiguration(config))?.afterEnter;
    if (afterEnter == null) return insert(keepIndentation());

    final indentation = normalizeIndentation(afterEnter);
    final Range(:endLineNumber, :endColumn) = range;
    // The rest of the old indentation goes away.
    final firstNonWhitespace = strings.firstNonWhitespaceIndex(
      model.getLineContent(endLineNumber),
    );
    return insert(
      indentation,
      columnDelta: endColumn <= firstNonWhitespace + 1
          ? _getOffsetInIndentation(range.endPosition, indentation)
          : 0,
      over: range.setEndPosition(
        endLineNumber,
        firstNonWhitespace >= 0
            ? math.max(endColumn, firstNonWhitespace + 1)
            : model.getLineMaxColumn(endLineNumber),
      ),
    );
  }

  /// How far the cursor stays before the text, if it was at [end] inside of the
  /// old indentation.
  int _getOffsetInIndentation(Position end, String indentation) {
    var column = config.visibleColumnFromColumn(model, end);
    if (!config.insertSpaces) {
      column = (column / config.indentSize).ceil();
    }
    return math.min(column - indentation.length, 0);
  }
}

/// Inserts a text from the clipboard.
class const PasteOperation(
  final CursorConfiguration config,
  final ICursorSimpleModel model,
) {
  bool get _overtypes =>
      config.overtypeOnPaste && config.inputMode == .overtype;

  /// [multicursorText] is what each of the cursors has copied, if they were
  /// several. With [pasteOnNewLine] a line that was copied without a selection
  /// goes above that of the cursor. [isBlock] tells that [text] is a selection of
  /// columns.
  EditOperationResult getEdits(
    List<Selection> selections,
    String text, {
    required bool pasteOnNewLine,
    required List<String>? multicursorText,
    required bool isBlock,
  }) {
    final List<ICommand> commands;
    if (selections case [final selection]
        when isBlock && config.multiCursorPaste == .spread) {
      commands = [
        ColumnSelectionPasteCommand(
          selection,
          strings.splitLines(text),
          tabSize: config.tabSize,
          overtype: _overtypes,
        ),
      ];
    } else if (_distribute(
          selections.length,
          text,
          pasteOnNewLine: pasteOnNewLine,
          multicursorText: multicursorText,
        )
        case final texts?) {
      // The first text goes to the first cursor in the text.
      final sorted = [...selections];
      mergeSort(sorted, compare: Range.compareRangesUsingStarts);
      commands = [
        for (final (i, selection) in sorted.indexed)
          _paste(selection, texts[i]),
      ];
    } else {
      commands = _pasteAll(selections, text, pasteOnNewLine: pasteOnNewLine);
    }
    return EditOperationResult(
      .other,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
    );
  }

  ICommand _paste(Selection selection, String text) => _overtypes
      ? ReplaceOvertypeCommand(selection, text)
      : ReplaceCommand(selection, text);

  /// The text of each cursor, or null if all get the same.
  List<String>? _distribute(
    int count,
    String text, {
    required bool pasteOnNewLine,
    required List<String>? multicursorText,
  }) {
    if (count == 1) return null;
    if (multicursorText != null && multicursorText.length == count) {
      return multicursorText;
    }
    if (pasteOnNewLine || config.multiCursorPaste != .spread) return null;

    // Try to spread the pasted text in case the line count matches the cursor
    // count
    for (final lineEnding in const ['\n', '\r']) {
      if (text.endsWith(lineEnding)) {
        text = text.substring(0, text.length - 1);
      }
    }
    final lines = strings.splitLines(text);
    return lines.length == count ? lines : null;
  }

  List<ICommand> _pasteAll(
    List<Selection> selections,
    String text, {
    required bool pasteOnNewLine,
  }) {
    // Only a single line with its end is pasted as a line.
    if (text.indexOf('\n') != text.length - 1) {
      pasteOnNewLine = false;
    }
    return [
      for (final selection in selections)
        // One selection is enough for all cursors that come after it.
        if (pasteOnNewLine &= selection.isEmpty)
          // Paste entire line at the beginning of line
          ReplaceCommandThatPreservesSelection(
            Range.fromPositions(Position(selection.position.lineNumber, 1)),
            text,
            selection,
            forceMoveMarkers: true,
          )
        else
          _paste(selection, text),
    ];
  }
}

/// Moves the text behind the cursor to the next step of the indentation.
class const TabOperation(
  final CursorConfiguration config,
  final ITextModel model,
) {
  List<ICommand> getCommands(List<Selection> selections) => [
    for (final selection in selections) _getCommand(selection),
  ];

  ICommand _getCommand(Selection selection) {
    if (selection.isEmpty) {
      return _indentBlankLine(selection.startLineNumber) ??
          _jumpToNextIndent(selection, insertsAutoWhitespace: true);
    }
    final Selection(:startLineNumber, :startColumn, :endColumn) = selection;
    if (startLineNumber == selection.endLineNumber &&
        (startColumn != 1 ||
            endColumn != model.getLineMaxColumn(startLineNumber))) {
      // This is a single line selection that is not the entire line
      return _jumpToNextIndent(selection, insertsAutoWhitespace: false);
    }
    return createShiftCommand(config, selection, isUnshift: false);
  }

  /// Gives a line without text the indentation that fits below the one above.
  /// Null for a line with text or with this indentation.
  ICommand? _indentBlankLine(int lineNumber) {
    final lineText = model.getLineContent(lineNumber);
    if (!_onlyWhitespace.hasMatch(lineText) ||
        !model.tokenization.isCheapToTokenize(lineNumber)) {
      return null;
    }
    final indentation = config.normalizeIndentation(switch (_getGoodIndent(
      lineNumber,
    )) {
      '' => '\t',
      final indentation => indentation,
    });
    return lineText.startsWith(indentation)
        ? null
        : _replace(
            Range(lineNumber, 1, lineNumber, lineText.length + 1),
            indentation,
          );
  }

  String _getGoodIndent(int lineNumber) {
    if (AutoIndent(
          config.autoIndent,
          config.languageConfigurationService,
        ).getInheritIndentForLine(
          TextVirtualModel(model),
          lineNumber,
          honorIntentionalIndent: false,
        )
        case InheritedIndent(:final indentation, :final indents)?) {
      return indents
          ? IndentConverter.fromConfiguration(config).shiftIndent(indentation)
          : indentation;
    }

    // As Enter at the end of the last line with text.
    for (var last = lineNumber - 1; last >= 1; last--) {
      if (strings.lastNonWhitespaceIndex(model.getLineContent(last)) < 0) {
        continue;
      }
      final action = getEnterAction(
        config.autoIndent,
        model,
        Range.fromPositions(Position(last, model.getLineMaxColumn(last))),
        config.languageConfigurationService,
      );
      return action == null ? '' : '${action.indentation}${action.appendText}';
    }
    return '';
  }

  ICommand _jumpToNextIndent(
    Selection selection, {
    required bool insertsAutoWhitespace,
  }) {
    final CursorConfiguration(:insertSpaces, :indentSize) = config;
    return ReplaceCommand(
      selection,
      insertSpaces
          ? ' ' *
                (indentSize -
                    config.visibleColumnFromColumn(
                          model,
                          selection.startPosition,
                        ) %
                        indentSize)
          : '\t',
      insertsAutoWhitespace: insertsAutoWhitespace,
    );
  }
}

/// Types a character, or a text without a meaning of its own.
EditOperationResult typeText(
  EditOperationType prevEditOperationType,
  List<Selection> selections,
  String text, {
  bool overtypes = false,
}) {
  final type = _getTypingOperation(text, prevEditOperationType);
  return EditOperationResult(
    type,
    [
      for (final selection in selections)
        overtypes
            ? ReplaceOvertypeCommand(selection, text)
            : ReplaceCommand(selection, text),
    ],
    shouldPushStackElementBefore: _startsNewStep(prevEditOperationType, type),
    shouldPushStackElementAfter: false,
  );
}

/// The text around a cursor that an input method replaces. At another cursor it
/// is only replaced where the same is, as the system knows nothing of that one.
class const ReplacedText({
  /// What ends at the cursor.
  final String before = '',

  /// What begins there.
  final String after = '',

  /// What is selected, or empty if that can be any text.
  final String selected = '',

  /// What is typed where other text is.
  final String otherwise = '',
}) {
  ICommand _getCommand(
    ITextModel model,
    Selection selection,
    String text,
    int positionDelta,
  ) {
    if (before.isEmpty && after.isEmpty) {
      return selected.isEmpty ||
              model.getValueInRange(selection, .lf) == selected
          ? _replace(selection, text, positionDelta)
          : SkipCommand(selection);
    }
    if (!selection.isEmpty) {
      return SkipCommand(selection); // As without it, see typeComposition.
    }
    // What stays the same can be anything at another cursor.
    var same = strings.commonPrefixLength(before, text);
    if (same > 0 && strings.isHighSurrogate(before.codeUnitAt(same - 1))) {
      same--;
    }
    for (final length in {0, same}) {
      if (_find(model, selection.position, before.substring(length))
          case final range?) {
        return _replace(range, text.substring(length), positionDelta);
      }
    }
    return otherwise.isEmpty
        ? SkipCommand(selection)
        : _replace(selection, otherwise, 0);
  }

  /// Where [before] and [after] are around [position], or null.
  Range? _find(ITextModel model, Position position, String before) {
    final Position(:lineNumber, :column) = position;
    final startColumn = column - before.length;
    final endColumn = column + after.length;
    if (startColumn < 1 || endColumn > model.getLineMaxColumn(lineNumber)) {
      return null;
    }
    final range = Range(lineNumber, startColumn, lineNumber, endColumn);
    return model.getValueInRange(range) == '$before$after' ? range : null;
  }

  static ICommand _replace(Range range, String text, int positionDelta) =>
      ReplaceCommandWithOffsetCursorState(
        range,
        text,
        lineNumberDeltaOffset: 0,
        columnDeltaOffset: positionDelta,
      );
}

/// Replaces the text around each cursor with what an input method shows at this
/// moment. If that replaces no character beside the cursors, as at the begin, it
/// takes the place of what is selected. With [replaced] it replaces only that.
EditOperationResult typeComposition(
  EditOperationType prevEditOperationType,
  ITextModel model,
  List<Selection> selections,
  String text, {
  required int replacePrevCharCount,
  required int replaceNextCharCount,
  required int positionDelta,
  ReplacedText? replaced,
}) {
  if (replaced != null) {
    return EditOperationResult(
      .typingOther,
      [
        for (final selection in selections)
          replaced._getCommand(model, selection, text, positionDelta),
      ],
      shouldPushStackElementBefore: _startsNewStep(
        prevEditOperationType,
        .typingOther,
      ),
      shouldPushStackElementAfter: false,
    );
  }
  ICommand replace(Range range) => ReplaceCommandWithOffsetCursorState(
    range,
    text,
    lineNumberDeltaOffset: 0,
    columnDeltaOffset: positionDelta,
  );
  return EditOperationResult(
    .typingOther,
    [
      for (final selection in selections)
        if (replacePrevCharCount == 0 && replaceNextCharCount == 0)
          replace(selection)
        else if (selection case Selection(
          isEmpty: true,
          position: Position(:final lineNumber, :final column),
        ))
          replace(
            Range(
              lineNumber,
              math.max(1, column - replacePrevCharCount),
              lineNumber,
              math.min(
                model.getLineMaxColumn(lineNumber),
                column + replaceNextCharCount,
              ),
            ),
          )
        else
          // looks like https://github.com/microsoft/vscode/issues/2773
          // where a cursor operation occurred before a canceled composition
          // => ignore composition
          null,
    ],
    shouldPushStackElementBefore: _startsNewStep(
      prevEditOperationType,
      .typingOther,
    ),
    shouldPushStackElementAfter: false,
  );
}

/// The command that indents the lines of [selection] by a step, or takes one
/// away.
ShiftCommand createShiftCommand(
  CursorConfiguration config,
  Selection selection, {
  required bool isUnshift,
}) => ShiftCommand(
  selection,
  config.languageConfigurationService,
  isUnshift: isUnshift,
  indentConverter: .fromConfiguration(config),
  useTabStops: config.useTabStops,
  autoIndent: config.autoIndent,
);

/// A command that closes a pair. It knows afterwards where the pair is.
abstract class TypeWithAutoClosingCommand(
  super.range,
  super.text,
  final String _open,
  final String _close, {
  required super.columnDeltaOffset,
}) extends ReplaceCommandWithOffsetCursorState {
  this : super(lineNumberDeltaOffset: 0);

  /// The range of the closing characters, and that of the opening and closing
  /// ones together. Null before the command has run.
  ({Range closeCharacter, Range enclosing})? get pair => _pair;
  ({Range closeCharacter, Range enclosing})? _pair;

  /// The range that has the new text at its end.
  Range _getNewRange(List<ValidEditOperation> inverseEditOperations);

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) {
    final Range(:startLineNumber, :endLineNumber, :endColumn) = _getNewRange(
      helper.inverseEditOperations,
    );
    Range last(int length) =>
        Range(startLineNumber, endColumn - length, endLineNumber, endColumn);
    _pair = (
      closeCharacter: last(_close.length),
      enclosing: last(_open.length + _close.length),
    );
    return super.computeCursorState(model, helper);
  }
}

class _TypeWithAutoClosingCommand(
  Selection selection,
  String open,
  String close, {
  required bool insertsOpenCharacter,
}) extends TypeWithAutoClosingCommand {
  this
    : super(
        selection,
        insertsOpenCharacter ? '$open$close' : close,
        open,
        close,
        columnDeltaOffset: -close.length,
      );

  @override
  Range _getNewRange(List<ValidEditOperation> inverseEditOperations) =>
      inverseEditOperations.first.range;
}

class _TypeWithIndentationAndAutoClosingCommand(
  final ({Range range, String text}) _indentationEdit,
  Selection selection,
  String open,
  String close,
) extends TypeWithAutoClosingCommand {
  this
    : super(
        selection,
        '$open$close',
        open,
        close,
        // From the end of the new indentation, whose edit is the first.
        columnDeltaOffset: open.length,
      );

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    final (:range, :text) = _indentationEdit;
    builder.addTrackedEditOperation(range, text);
    super.getEditOperations(model, builder);
  }

  @override
  Range _getNewRange(List<ValidEditOperation> inverseEditOperations) {
    final [indentation, pair] = inverseEditOperations;
    return indentation.range.plusRange(pair.range);
  }
}

/// The result of typing that starts a new step to undo.
EditOperationResult _typingResult(List<ICommand> commands) =>
    EditOperationResult(
      .typingOther,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: false,
    );

ICommand _replace(Range range, String text) =>
    ReplaceCommand(range, text, insertsAutoWhitespace: true);

EditOperationType _getTypingOperation(
  String text,
  EditOperationType previous,
) => text != ' '
    ? .typingOther
    : switch (previous) {
        .typingFirstSpace || .typingConsecutiveSpace => .typingConsecutiveSpace,
        _ => .typingFirstSpace,
      };

/// Whether an undo stop comes between [previous] and [next], which types.
///
/// Upstream also asks whether [next] is an operation that does not type, which
/// no caller has.
bool _startsNewStep(EditOperationType previous, EditOperationType next) {
  // `abc |d`: No undo stop
  // `abc  |d`: Undo stop
  if (previous == .typingFirstSpace) return false;
  // Insert undo stop between different operation types
  return switch (next) {
    .typingFirstSpace ||
    .typingConsecutiveSpace => previous != .typingConsecutiveSpace,
    _ => previous != next,
  };
}
