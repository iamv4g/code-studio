import 'package:collection/collection.dart';

import 'core/range.dart';
import 'core/ranges/offset_range.dart';
import 'core/selection.dart';
import 'model.dart';
import 'model/mirror_text_model.dart';
import 'model/tokens/annotations.dart';
import 'text_model_edit_source.dart';

/// An event describing that the current language associated with a model has
/// changed.
class const ModelLanguageChangedEvent({
  /// Previous language
  required final String oldLanguage,

  /// New language
  required final String newLanguage,

  /// Source of the call that caused the event.
  required final String source,
});

/// An event describing that the language configuration associated with a model
/// has changed.
class const ModelLanguageConfigurationChangedEvent();

/// An event describing a change in the text of a model.
class const ModelContentChangedEvent({
  /// The changes are ordered from the end of the document to the beginning, so
  /// they should be safe to apply in sequence.
  required final List<ModelContentChange> changes,

  /// The (new) end-of-line character.
  required final String eol,

  /// The new version id the model has transitioned to.
  required final int versionId,

  /// Flag that indicates that this event was generated while undoing.
  required final bool isUndoing,

  /// Flag that indicates that this event was generated while redoing.
  required final bool isRedoing,

  /// Flag that indicates that all decorations were lost with this edit.
  /// The model has been reset to a new value.
  required final bool isFlush,

  /// Flag that indicates that this event describes an eol change.
  required final bool isEolChange,

  /// Detailed reason information for the change
  required final List<TextModelEditSource> detailedReasons,

  /// The sum of these lengths equals `changes.length`.
  /// The length of this list must equal the length of [detailedReasons].
  required final List<int> detailedReasonsChangeLengths,
}) {
  /// This event and [other], which came after it, in one.
  ModelContentChangedEvent _merge(ModelContentChangedEvent other) =>
      ModelContentChangedEvent(
        changes: [...changes, ...other.changes],
        eol: other.eol,
        versionId: other.versionId,
        isUndoing: isUndoing || other.isUndoing,
        isRedoing: isRedoing || other.isRedoing,
        isFlush: isFlush || other.isFlush,
        // both must be true to not confuse listeners who skip such edits
        isEolChange: isEolChange && other.isEolChange,
        detailedReasons: [...detailedReasons, ...other.detailedReasons],
        detailedReasonsChangeLengths: [
          ...detailedReasonsChangeLengths,
          ...other.detailedReasonsChangeLengths,
        ],
      );
}

/// An event describing that model decorations have changed.
class const ModelDecorationsChangedEvent({
  required final bool affectsMinimap,
  required final bool affectsOverviewRuler,
  required final bool affectsGlyphMargin,
  required final bool affectsLineNumber,
});

/// An event describing that some ranges of lines have been tokenized (their
/// tokens have changed).
class const ModelTokensChangedEvent({
  required final bool semanticTokensApplied,

  /// The first and the last line of each range (both inclusive).
  required final List<({int fromLineNumber, int toLineNumber})> ranges,
});

/// The font of a token, where it differs from that of the editor.
class const FontTokenOption({
  /// Font family of the token.
  final String? fontFamily,

  /// Font size of the token.
  final double? fontSizeMultiplier,

  /// Line height of the token.
  final double? lineHeightMultiplier,
});

/// An event describing a token font change event
class const ModelFontTokensChangedEvent(final FontTokensUpdate changes);

typedef FontTokensUpdate = AnnotationsUpdate<FontTokenOption>;

/// Which options of a model have changed.
class const ModelOptionsChangedEvent({
  required final bool tabSize,
  required final bool indentSize,
  required final bool insertSpaces,
  required final bool trimAutoWhitespace,
});

/// Represents a fixed-width injected text range within a line.
class const FixedWidthInjectedTextRange({
  required final int startOffset,
  required final int endOffset,
  required final double widthInEm,
});

/// Represents text injected on a line
class const LineInjectedText({
  required final int ownerId,
  required final int lineNumber,
  required final int column,
  required final InjectedTextOptions options,

  /// What comes first of two texts in one place.
  required final int order,
}) {
  static String applyInjectedText(
    String lineText,
    List<LineInjectedText>? injectedTexts,
  ) {
    if (injectedTexts == null || injectedTexts.isEmpty) {
      return lineText;
    }
    final result = StringBuffer();
    var lastOriginalOffset = 0;
    for (final injectedText in injectedTexts) {
      final offset = injectedText.column - 1;
      result
        ..write(OffsetRange(lastOriginalOffset, offset).substring(lineText))
        ..write(injectedText.options.content);
      lastOriginalOffset = offset;
    }
    result.write(
      lineText.substring(lastOriginalOffset.clamp(0, lineText.length)),
    );
    return result.toString();
  }

  static List<LineInjectedText> fromDecorations(
    List<ModelDecoration> decorations,
  ) {
    final result = [
      for (final ModelDecoration(:ownerId, :range, :options)
          in decorations) ...[
        if (options.before case final before? when before._occupiesSpace)
          LineInjectedText(
            ownerId: ownerId,
            lineNumber: range.startLineNumber,
            column: range.startColumn,
            options: before,
            order: 0,
          ),
        if (options.after case final after? when after._occupiesSpace)
          LineInjectedText(
            ownerId: ownerId,
            lineNumber: range.endLineNumber,
            column: range.endColumn,
            options: after,
            order: 1,
          ),
      ],
    ];
    // Keeps the order of equal ones, unlike List.sort
    mergeSort(
      result,
      compare: (a, b) => switch (a.lineNumber - b.lineNumber) {
        0 => switch (a.column - b.column) {
          0 => a.order - b.order,
          final difference => difference,
        },
        final difference => difference,
      },
    );
    return result;
  }

  /// The ranges of [applyInjectedText] that are rendered at a fixed width.
  /// Width-only injected text produces an empty range which reserves horizontal
  /// space without covering any character.
  ///
  /// [injectedTexts] must be sorted by column, which is what [fromDecorations]
  /// produces and what [applyInjectedText] already requires. The result is then
  /// sorted by its start and never overlaps: injections at the same column are
  /// laid out one after the other, so only an injection with empty content
  /// leaves the next one starting at the same offset.
  static List<FixedWidthInjectedTextRange> getFixedWidthInjectedTextRanges(
    List<LineInjectedText>? injectedTexts,
  ) {
    final result = <FixedWidthInjectedTextRange>[];
    var injectedTextLength = 0;
    for (final LineInjectedText(:column, :options)
        in injectedTexts ?? const <LineInjectedText>[]) {
      final length = options.content.length;
      final startOffset = column - 1 + injectedTextLength;
      if (options.widthInEm case final widthInEm?) {
        result.add(
          FixedWidthInjectedTextRange(
            startOffset: startOffset,
            endOffset: startOffset + length,
            widthInEm: widthInEm,
          ),
        );
      }
      injectedTextLength += length;
    }
    return result;
  }

  LineInjectedText withText(String text) => LineInjectedText(
    ownerId: ownerId,
    lineNumber: lineNumber,
    column: column,
    options: options.withContent(text),
    order: order,
  );
}

extension on InjectedTextOptions {
  /// Whether injected text takes up space on a line, either through its content
  /// or, when it is width-only, through the horizontal space it reserves.
  bool get _occupiesSpace => content.isNotEmpty || (widthInEm ?? 0) > 0;
}

/// What happened to the lines of a model.
sealed class const ModelRawChange();

/// An event describing that a model has been reset to a new value.
class const ModelRawFlush() extends ModelRawChange;

/// An event describing that a line has changed in a model.
class const ModelRawLineChanged({
  /// The line number that has changed (before the change was applied).
  required final int lineNumber,

  /// The new line number the old one is mapped to (after the change was
  /// applied).
  required final int lineNumberPostEdit,
}) extends ModelRawChange;

/// An event describing that a line height has changed in the model.
class const ModelLineHeightChanged({
  /// Editor owner ID
  required final int ownerId,

  /// The decoration ID that has changed.
  required final String decorationId,

  /// The line that has changed.
  required final int lineNumber,

  /// The line height on the line.
  required final double? lineHeightMultiplier,
});

/// An event describing that a font has changed in the model.
class const ModelFontChanged({
  /// Editor owner ID
  required final int ownerId,

  /// The line that has changed.
  required final int lineNumber,
});

/// An event describing that line(s) have been deleted in a model.
class const ModelRawLinesDeleted({
  /// At what line the deletion began (inclusive).
  required final int fromLineNumber,

  /// At what line the deletion stopped (inclusive).
  required final int toLineNumber,

  /// The last unmodified line in the updated buffer after the deletion is made.
  required final int lastUntouchedLinePostEdit,
}) extends ModelRawChange;

/// An event describing that line(s) have been inserted in a model.
class const ModelRawLinesInserted({
  /// Before what line did the insertion begin
  required final int fromLineNumber,

  /// The actual start line number in the updated buffer where the newly
  /// inserted content can be found.
  required final int fromLineNumberPostEdit,

  /// The count of inserted lines.
  required final int count,
}) extends ModelRawChange {
  /// `toLineNumber - fromLineNumber + 1` denotes the number of lines that were
  /// inserted
  int get toLineNumber => fromLineNumber + count - 1;

  /// The actual end line number of the insertion in the updated buffer.
  int get toLineNumberPostEdit => fromLineNumberPostEdit + count - 1;
}

/// An event describing that a model has had its EOL changed.
class const ModelRawEolChanged() extends ModelRawChange;

/// An event describing a change in the text of a model.
class ModelRawContentChangedEvent({
  required final List<ModelRawChange> changes,

  /// The new version id the model has transitioned to.
  required final int versionId,

  /// Flag that indicates that this event was generated while undoing.
  required final bool isUndoing,

  /// Flag that indicates that this event was generated while redoing.
  required final bool isRedoing,
}) {
  List<Selection>? resultingSelection;

  /// Whether one of the [changes] is a [T].
  bool containsEvent<T extends ModelRawChange>() =>
      changes.any((change) => change is T);

  /// This event and [other], which came after it, in one, without a
  /// [resultingSelection].
  ModelRawContentChangedEvent merge(ModelRawContentChangedEvent other) =>
      ModelRawContentChangedEvent(
        changes: [...changes, ...other.changes],
        versionId: other.versionId,
        isUndoing: isUndoing || other.isUndoing,
        isRedoing: isRedoing || other.isRedoing,
      );
}

/// What a view model is told about: a change of the text, or of the text that
/// is injected.
sealed class const ModelContentOrInjectedTextChangedEvent();

/// An event describing a change in injected text.
class const ModelInjectedTextChangedEvent(
  final List<ModelRawLineChanged> changes,
) extends ModelContentOrInjectedTextChangedEvent;

/// An event describing an undo or redo that left the text as it was, because the
/// changes of its step cancel each other out. Only the cursors go back.
class const ModelSelectionsRestoredEvent(
  final List<Selection> selections, {

  /// Whether it was an undo, and not a redo.
  required final bool isUndoing,
}) extends ModelContentOrInjectedTextChangedEvent;

/// An event describing a change of a line height.
class const ModelLineHeightChangedEvent(
  final List<ModelLineHeightChanged> changes,
) {
  /// Whether the height of a line in [range] changed.
  bool affects(Range range) => changes.any(
    (change) =>
        change.lineNumber >= range.startLineNumber &&
        change.lineNumber <= range.endLineNumber,
  );
}

/// An event describing a change in fonts.
class const ModelFontChangedEvent(final List<ModelFontChanged> changes);

/// A change of the text, as the view model and as others are told about it.
class const InternalModelContentChangeEvent(
  final ModelRawContentChangedEvent rawContentChangedEvent,
  final ModelContentChangedEvent contentChangedEvent,
) extends ModelContentOrInjectedTextChangedEvent {
  /// This event and [other], which came after it, in one.
  InternalModelContentChangeEvent merge(
    InternalModelContentChangeEvent other,
  ) => InternalModelContentChangeEvent(
    rawContentChangedEvent.merge(other.rawContentChangedEvent),
    contentChangedEvent._merge(other.contentChangedEvent),
  );
}
