import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'config/editor_options.dart';
import 'core/cursor_columns.dart' as cursor_columns;
import 'core/misc/indentation.dart' as indentation;
import 'core/position.dart';
import 'core/range.dart';
import 'core/selection.dart';
import 'editor_common.dart';
import 'input_mode.dart';
import 'languages/language_configuration.dart';
import 'languages/language_configuration_registry.dart';
import 'languages/supports.dart';
import 'languages/supports/electric_character.dart';
import 'model.dart';
import 'tokens/line_tokens.dart';

/// Where a selection of columns starts and where it goes to.
class const ColumnSelectData({
  /// Whether the user selected columns, or this only stands for the primary
  /// cursor.
  required final bool isReal,
  required final int fromViewLineNumber,
  required final int fromViewVisualColumn,
  required final int toViewLineNumber,
  required final int toViewVisualColumn,
});

/// This is an operation type that will be recorded for undo/redo purposes.
/// The goal is to introduce an undo stop when the controller switches between
/// different operation types.
enum EditOperationType {
  other,
  deletingLeft,
  deletingRight,
  typingOther,
  typingFirstSpace,
  typingConsecutiveSpace,
}

/// Whether to close a pair before [character].
typedef ShouldAutoCloseBefore = bool Function(String character);

/// What the cursors need of the options of the editor, of the text and of its
/// language.
class CursorConfiguration(
  final String _languageId,
  TextModelResolvedOptions modelOptions,
  ComputedEditorOptions options,
  final ILanguageConfigurationService languageConfigurationService,
) {
  final bool readOnly = options.get(.readOnly);
  final int tabSize = modelOptions.tabSize;
  final int indentSize = modelOptions.indentSize;
  final bool insertSpaces = modelOptions.insertSpaces;
  final bool stickyTabStops = options.get(.stickyTabStops);
  final int pageSize = _pageSizeOf(options);
  final int lineHeight = options.get(.fontInfo).lineHeight;
  final double typicalHalfwidthCharacterWidth = options
      .get(.fontInfo)
      .typicalHalfwidthCharacterWidth;
  final bool useTabStops = options.get(.useTabStops);
  final bool trimWhitespaceOnDelete = options.get(.trimWhitespaceOnDelete);
  final String wordSeparators = options.get(.wordSeparators);
  final bool emptySelectionClipboard = options.get(.emptySelectionClipboard);
  final bool copyWithSyntaxHighlighting = options.get(
    .copyWithSyntaxHighlighting,
  );
  final bool multiCursorMergeOverlapping = options.get(
    .multiCursorMergeOverlapping,
  );
  final MultiCursorPaste multiCursorPaste = options.get(.multiCursorPaste);
  final int multiCursorLimit = options.get(.multiCursorLimit);
  final EditorAutoClosingStrategy autoClosingBrackets = options.get(
    .autoClosingBrackets,
  );
  final EditorAutoClosingStrategy autoClosingComments = options.get(
    .autoClosingComments,
  );
  final EditorAutoClosingStrategy autoClosingQuotes = options.get(
    .autoClosingQuotes,
  );
  final EditorAutoClosingEditStrategy autoClosingDelete = options.get(
    .autoClosingDelete,
  );
  final EditorAutoClosingEditStrategy autoClosingOvertype = options.get(
    .autoClosingOvertype,
  );
  final EditorAutoSurroundStrategy autoSurround = options.get(.autoSurround);
  final EditorAutoIndentStrategy autoIndent = options.get(.autoIndent);
  final List<String> wordSegmenterLocales = options.get(.wordSegmenterLocales);
  final bool overtypeOnPaste = options.get(.overtypeOnPaste);

  final AutoClosingPairs autoClosingPairs = languageConfigurationService
      .getLanguageConfiguration(_languageId)
      .autoClosingPairs;

  /// The closing character of each opening one.
  final Map<String, String> surroundingPairs = {
    for (final pair
        in languageConfigurationService
            .getLanguageConfiguration(_languageId)
            .surroundingPairs)
      pair.open: pair.close,
  };

  final String? blockCommentStartToken = languageConfigurationService
      .getLanguageConfiguration(_languageId)
      .comments
      ?.blockCommentStartToken;

  final ({
    ShouldAutoCloseBefore quote,
    ShouldAutoCloseBefore bracket,
    ShouldAutoCloseBefore comment,
  })
  shouldAutoCloseBefore = _shouldAutoCloseBefore(
    options,
    languageConfigurationService.getLanguageConfiguration(_languageId),
  );

  late final Set<String> electricChars = languageConfigurationService
      .getLanguageConfiguration(_languageId)
      .electricCharacter
      .electricCharacters
      .toSet();

  /// Whether a change of the options needs a new configuration.
  static bool shouldRecreate(ConfigurationChangedEvent e) =>
      _optionsToRecreate.any(e.hasChanged);

  // stickyTabStops and copyWithSyntaxHighlighting are missing here as they are
  // upstream; see port/notes/cursor.md.
  static const List<EditorOption<Object?>> _optionsToRecreate = [
    .layoutInfo,
    .wordSeparators,
    .emptySelectionClipboard,
    .multiCursorMergeOverlapping,
    .multiCursorPaste,
    .multiCursorLimit,
    .autoClosingBrackets,
    .autoClosingComments,
    .autoClosingQuotes,
    .autoClosingDelete,
    .autoClosingOvertype,
    .autoSurround,
    .autoIndent,
    .useTabStops,
    .trimWhitespaceOnDelete,
    .fontInfo,
    .readOnly,
    .wordSegmenterLocales,
    .overtypeOnPaste,
  ];

  /// How many lines a page has. A line of 0 pixels, as in the default of the
  /// option, counts as one of 1.
  static int _pageSizeOf(ComputedEditorOptions options) {
    final lineHeight = math.max(1, options.get(.fontInfo).lineHeight);
    return math.max(1, options.get(.layoutInfo).height ~/ lineHeight - 2);
  }

  InputMode get inputMode => globalInputMode.mode;

  /// Should return opening bracket type to match indentation with
  ElectricAction? onElectricCharacter(
    String character,
    LineTokens context,
    int column,
  ) {
    final scopedLineTokens = ScopedLineTokens.atOffset(context, column - 1);
    return languageConfigurationService
        .getLanguageConfiguration(scopedLineTokens.languageId)
        .electricCharacter
        .onElectricCharacter(
          character,
          scopedLineTokens,
          column - scopedLineTokens.firstCharOffset,
        );
  }

  String normalizeIndentation(String str) => indentation.normalizeIndentation(
    str,
    indentSize,
    insertSpaces: insertSpaces,
  );

  static ({
    ShouldAutoCloseBefore quote,
    ShouldAutoCloseBefore bracket,
    ShouldAutoCloseBefore comment,
  })
  _shouldAutoCloseBefore(
    ComputedEditorOptions options,
    ResolvedLanguageConfiguration configuration,
  ) {
    ShouldAutoCloseBefore rule(
      EditorOption<EditorAutoClosingStrategy> option, {
      bool forQuotes = false,
    }) => switch (options.get(option)) {
      .beforeWhitespace => (character) => character == ' ' || character == '\t',
      .languageDefined =>
        configuration.getAutoCloseBeforeSet(forQuotes: forQuotes).contains,
      .always => (_) => true,
      .never => (_) => false,
    };

    return (
      quote: rule(.autoClosingQuotes, forQuotes: true),
      bracket: rule(.autoClosingBrackets),
      comment: rule(.autoClosingComments),
    );
  }

  /// Returns a visible column from a column.
  int visibleColumnFromColumn(ICursorSimpleModel model, Position position) =>
      cursor_columns.visibleColumnFromColumn(
        model.getLineContent(position.lineNumber),
        position.column,
        tabSize,
      );

  /// Returns a column from a visible column.
  int columnFromVisibleColumn(
    ICursorSimpleModel model,
    int lineNumber,
    int visibleColumn,
  ) {
    final result = cursor_columns.columnFromVisibleColumn(
      model.getLineContent(lineNumber),
      visibleColumn,
      tabSize,
    );

    final minColumn = model.getLineMinColumn(lineNumber);
    if (result < minColumn) {
      return minColumn;
    }

    return math.min(result, model.getLineMaxColumn(lineNumber));
  }
}

/// Represents a simple model (either the model or the view model).
abstract interface class ICursorSimpleModel {
  int get lineCount;
  String getLineContent(int lineNumber);
  int getLineMinColumn(int lineNumber);
  int getLineMaxColumn(int lineNumber);
  int getLineFirstNonWhitespaceColumn(int lineNumber);
  int getLineLastNonWhitespaceColumn(int lineNumber);
  Position normalizePosition(Position position, PositionAffinity affinity);

  /// Gets the column at which indentation stops at a given line.
  int getLineIndentColumn(int lineNumber);
}

/// The state of a cursor on the model, on the view model or on both. Where only
/// one is there, the other follows from it.
@immutable
sealed class const PartialCursorState() {
  SingleCursorState? get modelState;
  SingleCursorState? get viewState;
}

/// The state of a cursor on both models.
class const CursorState(
  @override final SingleCursorState modelState,
  @override final SingleCursorState viewState,
) extends PartialCursorState {
  @override
  bool operator ==(Object other) =>
      other is CursorState &&
      viewState == other.viewState &&
      modelState == other.modelState;

  @override
  int get hashCode => Object.hash(modelState, viewState);
}

/// The state of a cursor on the model.
class const PartialModelCursorState(
  @override final SingleCursorState modelState,
) extends PartialCursorState {
  new fromSelection(Selection modelSelection)
    : this(
        SingleCursorState(
          Range.fromPositions(modelSelection.selectionStart),
          .simple,
          0,
          modelSelection.position,
          0,
        ),
      );

  static List<PartialModelCursorState> fromSelections(
    List<Selection> modelSelections,
  ) => [
    for (final selection in modelSelections)
      PartialModelCursorState.fromSelection(selection),
  ];

  @override
  SingleCursorState? get viewState => null;
}

/// The state of a cursor on the view model.
class const PartialViewCursorState(@override final SingleCursorState viewState)
    extends PartialCursorState {
  @override
  SingleCursorState? get modelState => null;
}

/// What the user started a selection with, and so what it grows by.
enum SelectionStartKind { simple, word, line }

/// Represents the cursor state on either the model or on the view model.
@immutable
class SingleCursorState(
  final Range selectionStart,
  final SelectionStartKind selectionStartKind,
  final int selectionStartLeftoverVisibleColumns,
  final Position position,
  final int leftoverVisibleColumns,
) {
  final Selection selection = _computeSelection(selectionStart, position);

  @override
  bool operator ==(Object other) =>
      other is SingleCursorState &&
      selectionStartLeftoverVisibleColumns ==
          other.selectionStartLeftoverVisibleColumns &&
      leftoverVisibleColumns == other.leftoverVisibleColumns &&
      selectionStartKind == other.selectionStartKind &&
      position == other.position &&
      selectionStart.equalsRange(other.selectionStart);

  @override
  int get hashCode => Object.hash(
    selectionStartKind,
    selectionStartLeftoverVisibleColumns,
    position,
    leftoverVisibleColumns,
    selectionStart.startLineNumber,
    selectionStart.startColumn,
    selectionStart.endLineNumber,
    selectionStart.endColumn,
  );

  bool get hasSelection => !selection.isEmpty || !selectionStart.isEmpty;

  /// This state after a move to [lineNumber] and [column]. In selection mode
  /// the start of the selection stays.
  SingleCursorState move(
    int lineNumber,
    int column,
    int leftoverVisibleColumns, {
    required bool inSelectionMode,
  }) {
    final position = Position(lineNumber, column);
    if (inSelectionMode) {
      // move just position
      return SingleCursorState(
        selectionStart,
        selectionStartKind,
        selectionStartLeftoverVisibleColumns,
        position,
        leftoverVisibleColumns,
      );
    }
    // move everything
    return SingleCursorState(
      Range.fromPositions(position),
      .simple,
      leftoverVisibleColumns,
      position,
      leftoverVisibleColumns,
    );
  }

  static Selection _computeSelection(Range selectionStart, Position position) {
    final start = selectionStart.startPosition;
    return Selection.fromPositions(
      selectionStart.isEmpty || !position.isBeforeOrEqual(start)
          ? start
          : selectionStart.endPosition,
      position,
    );
  }
}

/// The commands that an operation of the user stands for, one for each cursor.
class const EditOperationResult(
  final EditOperationType type,
  final List<ICommand?> commands, {
  required final bool shouldPushStackElementBefore,
  required final bool shouldPushStackElementAfter,

  /// An optional edit operation which is computed from the selections resulting
  /// from executing this edit operation, and which is executed right after it.
  /// It can return `null` to skip the follow-up edit.
  final EditOperationResult? Function(List<Selection> selections)? followUp,
});

bool isQuote(String character) =>
    character == "'" || character == '"' || character == '`';
