import '../commands/replace_command.dart';
import '../commands/surround_selection_command.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../cursor_common.dart';
import '../editor_common.dart';
import '../model.dart';
import 'cursor_type_edit_operations.dart';

final _onlySpacesAndTabs = RegExp(r'^[ \t]+$');

/// What typing, pasting and input methods do at the cursors in [model].
class const TypeOperations(
  final CursorConfiguration config,
  final ITextModel model,
) {
  /// The commands that indent the lines of [selections] by a step.
  List<ICommand> indent(List<Selection> selections) =>
      _shift(selections, isUnshift: false);

  /// The commands that take a step of the indentation away.
  List<ICommand> outdent(List<Selection> selections) =>
      _shift(selections, isUnshift: true);

  List<ICommand> _shift(
    List<Selection> selections, {
    required bool isUnshift,
  }) => [
    for (final selection in selections)
      createShiftCommand(config, selection, isUnshift: isUnshift),
  ];

  List<ICommand> tab(List<Selection> selections) =>
      TabOperation(config, model).getCommands(selections);

  /// See [PasteOperation.getEdits].
  EditOperationResult paste(
    List<Selection> selections,
    String text, {
    bool pasteOnNewLine = false,
    List<String>? multicursorText,
    bool isBlock = false,
  }) => PasteOperation(config, model).getEdits(
    selections,
    text,
    pasteOnNewLine: pasteOnNewLine,
    multicursorText: multicursorText,
    isBlock: isBlock,
  );

  /// Replaces [replacePrevCharCount] characters before each cursor and
  /// [replaceNextCharCount] after it with [text], and puts the cursor
  /// [positionDelta] characters from the end of it.
  EditOperationResult compositionType(
    EditOperationType prevEditOperationType,
    List<Selection> selections,
    String text, {
    required int replacePrevCharCount,
    required int replaceNextCharCount,
    required int positionDelta,
  }) => typeComposition(
    prevEditOperationType,
    model,
    selections,
    text,
    replacePrevCharCount: replacePrevCharCount,
    replaceNextCharCount: replaceNextCharCount,
    positionDelta: positionDelta,
  );

  /// This is very similar with typing, but the character is already in the text
  /// buffer!
  ///
  /// [compositions] is null if it is not known what the input method did.
  EditOperationResult? compositionEnd(
    List<CompositionOutcome>? compositions,
    List<Selection> selections,
    List<Range> autoClosedCharacters,
  ) {
    if (compositions == null) {
      // could not deduce what the composition did
      return null;
    }

    final insertedTexts = {
      for (final composition in compositions) composition.insertedText,
    };
    if (insertedTexts.length > 1) {
      // not all selections agree on what was typed
      return null;
    }
    final character = insertedTexts.firstOrNull ?? '';
    if (character.length != 1) {
      // we're only interested in the case where a single character was inserted
      return _overtypeAfterComposition(compositions);
    }

    if (compositions.any((composition) => composition.deletedText.isNotEmpty)) {
      return _surroundAfterComposition(compositions, selections, character);
    }

    return AutoClosingOvertypeOperation(config, model).getEditsAfterComposition(
          selections,
          autoClosedCharacters,
          character,
        ) ??
        AutoClosingOpenCharacterOperation(
          config,
          model,
        ).getEdits(selections, character, isAlreadyTyped: true) ??
        _overtypeAfterComposition(compositions);
  }

  /// Puts the pair of [character] around the text that it has replaced. Null if
  /// this could not have been a surround selection.
  EditOperationResult? _surroundAfterComposition(
    List<CompositionOutcome> compositions,
    List<Selection> selections,
    String character,
  ) {
    final close = SurroundSelectionOperation.getClosingCharacter(
      config,
      character,
    );
    if (close == null ||
        selections.length != compositions.length ||
        !selections.every((selection) => selection.isEmpty) ||
        !compositions.every(
          (composition) => _couldSurround(composition, character),
        )) {
      return null;
    }
    return EditOperationResult(
      .typingOther,
      [
        for (final (i, selection) in selections.indexed)
          CompositionSurroundSelectionCommand(
            selection.position,
            compositions[i].deletedText,
            close,
          ),
      ],
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: false,
    );
  }

  static bool _couldSurround(CompositionOutcome composition, String character) {
    final CompositionOutcome(:deletedText) = composition;
    // Not if more text was deleted than was selected
    return composition.deletedSelectionStart == 0 &&
        composition.deletedSelectionEnd == deletedText.length &&
        !_onlySpacesAndTabs.hasMatch(deletedText) &&
        !(isQuote(character) && isQuote(deletedText));
  }

  /// Deletes what the new text would have replaced, if the editor overwrites.
  EditOperationResult? _overtypeAfterComposition(
    List<CompositionOutcome> compositions,
  ) => config.inputMode == .overtype
      ? EditOperationResult(
          .typingOther,
          [
            for (final composition in compositions)
              ReplaceOvertypeCommandOnCompositionEnd(
                composition.insertedTextRange,
              ),
          ],
          shouldPushStackElementBefore: true,
          shouldPushStackElementAfter: false,
        )
      : null;

  /// Types [character] with all that the editor does beside it: the
  /// indentation, the pairs and the electric characters.
  ///
  /// [autoClosedCharacters] are the closing characters that the editor has
  /// typed.
  EditOperationResult type(
    EditOperationType prevEditOperationType,
    List<Selection> selections,
    List<Range> autoClosedCharacters,
    String character, {
    bool isDoingComposition = false,
  }) {
    EditOperationResult? overtypePair() =>
        AutoClosingOvertypeOperation(config, model).getEdits(
          prevEditOperationType,
          selections,
          autoClosedCharacters,
          character,
        );
    if (isDoingComposition) {
      return overtypePair() ??
          typeText(prevEditOperationType, selections, character);
    }
    if (character == '\n') {
      return EnterOperation(config, model).getEdits(selections);
    }
    // The order matters: the first that has an answer types the character, and
    // each makes the tokens that it needs.
    return AutoIndentOperation(config, model).getEdits(selections, character) ??
        overtypePair() ??
        AutoClosingOpenCharacterOperation(
          config,
          model,
        ).getEdits(selections, character, isAlreadyTyped: false) ??
        SurroundSelectionOperation(
          config,
          model,
        ).getEdits(selections, character) ??
        ElectricCharacterOperation(
          config,
          model,
        ).getEdits(prevEditOperationType, selections, character) ??
        typeText(
          prevEditOperationType,
          selections,
          character,
          overtypes: config.inputMode == .overtype,
        );
  }

  /// Types [text] and nothing else.
  EditOperationResult typeWithoutInterceptors(
    EditOperationType prevEditOperationType,
    List<Selection> selections,
    String text,
  ) => typeText(prevEditOperationType, selections, text);
}

/// What an input method did at one cursor from its start to its end.
class const CompositionOutcome({
  /// The text that was there before, and what of it was selected.
  required final String deletedText,
  required final int deletedSelectionStart,
  required final int deletedSelectionEnd,

  /// The text that is there now, and what of it is selected.
  required final String insertedText,
  required final int insertedSelectionStart,
  required final int insertedSelectionEnd,
  required final Range insertedTextRange,
});
