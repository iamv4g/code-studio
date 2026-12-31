import 'dart:async';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../base/common/color.dart';
import '../../base/common/event.dart';
import '../../base/common/lifecycle.dart';
import '../../base/common/themables.dart';
import '../../base/common/uri.dart';
import '../../platform/theme/common/theme_service.dart';
import '../../platform/undo_redo/common/undo_redo.dart';
import 'core/edit_operation.dart';
import 'core/edits/text_edit.dart';
import 'core/position.dart';
import 'core/range.dart';
import 'core/selection.dart';
import 'core/text_change.dart';
import 'core/word_character_classifier.dart';
import 'core/word_helper.dart';
import 'cursor_common.dart';
import 'languages.dart';
import 'languages/language.dart';
import 'model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart';
import 'model/mirror_text_model.dart';
import 'model/text_model.dart';
import 'text_model_bracket_pairs.dart';
import 'text_model_edit_source.dart';
import 'text_model_events.dart';
import 'text_model_guides.dart';
import 'tokenization_text_model_part.dart';
import 'tokens/line_tokens.dart';
import 'view_model.dart';

/// Vertical Lane in the overview ruler of the editor.
///
/// A set of the three narrow lanes, one bit for each.
extension type const OverviewRulerLane._(int value) {
  static const left = OverviewRulerLane._(1);
  static const center = OverviewRulerLane._(2);
  static const right = OverviewRulerLane._(4);
  static const full = OverviewRulerLane._(7);
}

/// Vertical Lane in the glyph margin of the editor.
enum GlyphMarginLane { left, center, right }

abstract interface class IGlyphMarginLanesModel {
  /// The number of lanes that should be rendered in the editor.
  int get requiredLanes;

  /// Gets the lanes that should be rendered starting at a given line number.
  List<GlyphMarginLane> getLanesAtLine(int lineNumber);

  /// Resets the model and ensures it can contain at least [maxLine] lines.
  void reset(int maxLine);

  /// Registers that a lane should be visible at the [range] in the model.
  ///
  /// With [persist], which is false without a value, the lane should always be
  /// visible, even on lines where there's no specific request for that lane.
  void push(GlyphMarginLane lane, Range range, {bool persist});
}

/// Position in the minimap to render the decoration.
enum MinimapPosition { inline, gutter }

/// Section header style.
enum MinimapSectionHeaderStyle { normal, underlined }

/// A color of a decoration.
@immutable
sealed class const DecorationColor();

/// The color that the theme has under a name.
final class const ThemeDecorationColor(final ThemeColor color)
    extends DecorationColor {
  @override
  bool operator ==(Object other) =>
      other is ThemeDecorationColor && color == other.color;

  @override
  int get hashCode => color.hashCode;
}

/// The same color in every theme.
final class const FixedDecorationColor(final EditorColor color)
    extends DecorationColor {
  @override
  bool operator ==(Object other) =>
      other is FixedDecorationColor && color == other.color;

  @override
  int get hashCode => color.hashCode;
}

/// What the decorations of the overview ruler and of the minimap have in
/// common.
class const DecorationOptions({
  /// The color to render, or null for none.
  required final DecorationColor? color,

  /// The color to render with a dark theme, or null for [color].
  final DecorationColor? darkColor,
}) {
  /// The color to render with [theme], or null for none.
  EditorColor? getColor(IColorTheme theme) =>
      switch (theme.type.isDark ? darkColor ?? color : color) {
        ThemeDecorationColor(:final color) => theme.getColor(color),
        FixedDecorationColor(:final color) => color,
        null => null,
      };
}

class const ModelDecorationGlyphMarginOptions({
  /// The position in the glyph margin.
  final GlyphMarginLane position = .center,

  /// Whether the glyph margin lane in [position] should be rendered even
  /// outside of this decoration's range.
  final bool persistLane = false,
});

/// Options for rendering a model decoration in the overview ruler.
class const ModelDecorationOverviewRulerOptions({
  required super.color,
  super.darkColor,

  /// The position in the overview ruler.
  final OverviewRulerLane position = .center,
}) extends DecorationOptions;

/// Options for rendering a model decoration in the minimap.
class const ModelDecorationMinimapOptions({
  required super.color,
  super.darkColor,

  /// The position in the minimap.
  required final MinimapPosition position,

  /// If the decoration is for a section header, which header style.
  final MinimapSectionHeaderStyle? sectionHeaderStyle,

  /// If the decoration is for a section header, the header text.
  final String? sectionHeaderText,
}) extends DecorationOptions;

/// Text Direction for a decoration.
///
/// Upstream calls it `TextDirection`, as Flutter does with another type.
enum EditorTextDirection { ltr, rtl }

/// Configures text that is injected into the view without changing the
/// underlying document.
class const InjectedTextOptions({
  /// Sets the text to inject. Must be a single line.
  required final String content,
  final TokenArray? tokens,

  /// If set, the decoration will be rendered inline with the text with this CSS
  /// class name.
  final String? inlineClassName,

  /// If there is an [inlineClassName] which affects letter spacing.
  final bool inlineClassNameAffectsLetterSpacing = false,

  /// Sets the width used to wrap this injected text in editor-font em units.
  final double? widthInEm,

  /// This field allows to attach data to this injected text.
  /// The data can be read when injected texts at a given position are queried.
  final Object? attachedData,

  /// Configures cursor stops around injected text.
  final InjectedTextCursorStops cursorStops = .both,
}) {
  InjectedTextOptions withContent(String content) => InjectedTextOptions(
    content: content,
    tokens: tokens,
    inlineClassName: inlineClassName,
    inlineClassNameAffectsLetterSpacing: inlineClassNameAffectsLetterSpacing,
    widthInEm: widthInEm,
    attachedData: attachedData,
    cursorStops: cursorStops,
  );
}

enum InjectedTextCursorStops { both, right, left, none }

/// New model decorations.
class const ModelDeltaDecoration({
  /// Range that this decoration covers.
  required final Range range,

  /// Options associated with this decoration.
  required final ModelDecorationOptions options,
});

/// A decoration in the model.
class const ModelDecoration({
  /// Identifier for a decoration.
  required final String id,

  /// Identifier for a decoration's owner.
  required final int ownerId,

  /// Range that this decoration covers.
  required final Range range,

  /// Options associated with this decoration.
  required final ModelDecorationOptions options,
});

/// An accessor that can add, change or remove model decorations.
abstract interface class IModelDecorationsChangeAccessor {
  /// Add a new decoration.
  ///
  /// Returns an unique identifier associated with this decoration.
  String addDecoration(Range range, ModelDecorationOptions options);

  /// Change the range that the decoration [id] covers.
  void changeDecoration(String id, Range newRange);

  /// Change the options associated with the decoration [id].
  void changeDecorationOptions(String id, ModelDecorationOptions newOptions);

  /// Remove the decoration [id].
  void removeDecoration(String id);

  /// Perform a minimum amount of operations, in order to transform the
  /// decorations identified by [oldDecorations] to the decorations described by
  /// [newDecorations] and returns the new identifiers associated with the
  /// resulting decorations.
  List<String> deltaDecorations(
    List<String> oldDecorations,
    List<ModelDeltaDecoration> newDecorations,
  );
}

/// End of line character preference.
enum EndOfLinePreference {
  /// Use the end of line character identified in the text buffer.
  textDefined,

  /// Use line feed (`\n`) as the end of line character.
  lf,

  /// Use carriage return and line feed (`\r\n`) as the end of line character.
  crlf,
}

/// The default end of line to use when instantiating models.
enum DefaultEndOfLine {
  /// Use line feed (`\n`) as the end of line character.
  lf,

  /// Use carriage return and line feed (`\r\n`) as the end of line character.
  crlf,
}

/// The line ending of a text.
enum EndOfLineSequence {
  /// Use line feed (`\n`) as the end of line character.
  lf,

  /// Use carriage return and line feed (`\r\n`) as the end of line character.
  crlf,
}

/// A match of a search, with the matched text and its groups if they were
/// asked for.
class const FindMatch(final Range range, final List<String?>? matches);

/// Describes the behavior of decorations when typing/editing near their edges.
/// Note: Please do not edit the order, as it carefully matches
/// `DecorationRangeBehavior`
enum TrackedRangeStickiness {
  alwaysGrowsWhenTypingAtEdges,
  neverGrowsWhenTypingAtEdges,
  growsOnlyWhenTypingBefore,
  growsOnlyWhenTypingAfter,
}

/// Text snapshot that works like an iterator.
abstract interface class ITextSnapshot {
  /// Returns the next part of the text, of roughly 64 KB, or null when finished.
  String? read();
}

class const SearchData(
  /// The regex to search for.
  final RegExp regex,

  /// The word separator classifier.
  final WordCharacterClassifier? wordSeparators,

  /// The simple string to search for (if possible).
  final String? simpleSearch,
);

/// An identifier for a single edit operation.
class const SingleEditOperationIdentifier(final int major, final int minor);

/// An edit that was made, or that undoes one.
class const ValidEditOperation({
  /// An identifier associated with this single edit operation.
  required final SingleEditOperationIdentifier? identifier,

  /// The range to replace. This can be empty to emulate a simple insert.
  required final Range range,

  /// The text to replace with. This can be empty to emulate a simple delete.
  required final String text,
  required final TextChange textChange,
});

/// A callback that can compute the resulting cursors state after some edit
/// operations have been executed, from the edits that undo them.
typedef CursorStateComputer = List<Selection>? Function(
  List<ValidEditOperation> inverseEditOperations,
);

/// How many columns a level of indentation has.
@immutable
class const IndentSize._(
  /// Null for as many as a tab.
  final int? _columns,
) {
  const new(int columns) : this._(columns);

  /// As many as a tab.
  static const tabSize = IndentSize._(null);

  int resolve(int tabSize) => _columns ?? tabSize;

  @override
  bool operator ==(Object other) =>
      other is IndentSize && _columns == other._columns;

  @override
  int get hashCode => _columns.hashCode;

  @override
  String toString() => _columns == null ? 'tabSize' : '$_columns';
}

typedef BracketPairColorizationOptions = ({
  bool enabled,
  bool independentColorPoolPerBracketType,
});

/// The options of a text model.
@immutable
class const TextModelResolvedOptions._({
  required final int tabSize,

  /// The size as it was given, which follows [tabSize] if it was
  /// [IndentSize.tabSize].
  required final IndentSize originalIndentSize,
  required final bool insertSpaces,
  required final DefaultEndOfLine defaultEol,
  required final bool trimAutoWhitespace,
  required final BracketPairColorizationOptions bracketPairColorizationOptions,
}) {
  /// Sizes less than 1 become 1.
  new({
    required int tabSize,
    required IndentSize indentSize,
    required bool insertSpaces,
    required DefaultEndOfLine defaultEol,
    required bool trimAutoWhitespace,
    required BracketPairColorizationOptions bracketPairColorizationOptions,
  }) : this._(
         tabSize: math.max(1, tabSize),
         originalIndentSize: indentSize == .tabSize
             ? indentSize
             : IndentSize(math.max(1, indentSize.resolve(tabSize))),
         insertSpaces: insertSpaces,
         defaultEol: defaultEol,
         trimAutoWhitespace: trimAutoWhitespace,
         bracketPairColorizationOptions: bracketPairColorizationOptions,
       );

  int get indentSize => originalIndentSize.resolve(tabSize);

  @override
  bool operator ==(Object other) =>
      other is TextModelResolvedOptions &&
      tabSize == other.tabSize &&
      originalIndentSize == other.originalIndentSize &&
      insertSpaces == other.insertSpaces &&
      defaultEol == other.defaultEol &&
      trimAutoWhitespace == other.trimAutoWhitespace &&
      bracketPairColorizationOptions == other.bracketPairColorizationOptions;

  @override
  int get hashCode => Object.hash(
    tabSize,
    originalIndentSize,
    insertSpaces,
    defaultEol,
    trimAutoWhitespace,
    bracketPairColorizationOptions,
  );

  ModelOptionsChangedEvent createChangeEvent(
    TextModelResolvedOptions newOpts,
  ) => ModelOptionsChangedEvent(
    tabSize: tabSize != newOpts.tabSize,
    indentSize: indentSize != newOpts.indentSize,
    insertSpaces: insertSpaces != newOpts.insertSpaces,
    trimAutoWhitespace: trimAutoWhitespace != newOpts.trimAutoWhitespace,
  );
}

/// The options to create a text model with.
class const TextModelCreationOptions({
  required final int tabSize,
  required final IndentSize indentSize,
  required final bool insertSpaces,
  required final bool detectIndentation,
  required final bool trimAutoWhitespace,
  required final DefaultEndOfLine defaultEol,
  required final bool isForSimpleWidget,
  required final bool largeFileOptimizations,
  required final BracketPairColorizationOptions bracketPairColorizationOptions,
}) {
  TextModelCreationOptions copyWith({
    int? tabSize,
    IndentSize? indentSize,
    bool? insertSpaces,
    bool? detectIndentation,
    DefaultEndOfLine? defaultEol,
  }) => TextModelCreationOptions(
    tabSize: tabSize ?? this.tabSize,
    indentSize: indentSize ?? this.indentSize,
    insertSpaces: insertSpaces ?? this.insertSpaces,
    detectIndentation: detectIndentation ?? this.detectIndentation,
    trimAutoWhitespace: trimAutoWhitespace,
    defaultEol: defaultEol ?? this.defaultEol,
    isForSimpleWidget: isForSimpleWidget,
    largeFileOptimizations: largeFileOptimizations,
    bracketPairColorizationOptions: bracketPairColorizationOptions,
  );
}

/// An edit whose range is in the text.
class const ValidAnnotatedEditOperation({
  @override required final SingleEditOperationIdentifier? identifier,
  @override required final Range range,
  @override required final String? text,
  @override required final bool forceMoveMarkers,
  @override required final bool isAutoWhitespaceEdit,
  @override required final bool isTracked,
}) implements SingleEditOperation;

/// A change that a text buffer made.
class InternalModelContentChange({
  required super.range,
  required super.rangeOffset,
  required super.rangeLength,
  required super.text,
  super.lines,
  required final bool forceMoveMarkers,
}) extends ModelContentChange;

class const ApplyEditsResult({
  /// The edits that undo the changes, if they were asked for.
  required final List<ValidEditOperation>? reverseEdits,
  required final List<InternalModelContentChange> changes,

  /// The lines whose automatic whitespace the next edit may remove, the last
  /// one first.
  required final List<int>? trimAutoWhitespaceLineNumbers,
});

/// Collects the parts of a text.
abstract interface class ITextBufferBuilder {
  void acceptChunk(String chunk);

  ITextBufferFactory finish();
}

abstract interface class ITextBufferFactory {
  /// Returns the text with [defaultEol] if it has no line ending.
  ITextBuffer create(DefaultEndOfLine defaultEol);

  /// Returns the first line, of which only [lengthLimit] characters are read.
  String getFirstLineText(int lengthLimit);
}

/// A text that can be read. Line numbers and columns start at 1.
///
/// Without a value the end of a line is [EndOfLinePreference.textDefined].
abstract interface class IReadonlyTextBuffer {
  /// Whether [other] has the same text, line ending and byte order mark.
  bool equals(ITextBuffer other);

  bool get mightContainRtl;
  bool get mightContainUnusualLineTerminators;
  void resetMightContainUnusualLineTerminators();
  bool get mightContainNonBasicAscii;

  /// The byte order mark, or an empty text.
  String get bom;
  String get eol;

  int getOffsetAt(int lineNumber, int column);
  Position getPositionAt(int offset);
  Range getRangeAt(int offset, int length);

  String getValueInRange(Range range, [EndOfLinePreference eol]);
  ITextSnapshot createSnapshot({required bool preserveBom});
  int getValueLengthInRange(Range range, [EndOfLinePreference eol]);

  /// Returns the number of code points in [range].
  int getCharacterCountInRange(Range range, [EndOfLinePreference eol]);
  int get length;
  int get lineCount;
  List<String> getLinesContent();
  String getLineContent(int lineNumber);

  /// Returns the code unit at [index], from 0, of a line.
  int getLineCharCode(int lineNumber, int index);
  int getCharCode(int offset);
  int getLineLength(int lineNumber);

  /// Returns the column of a line that is nearest to [column], or the one before
  /// if that is behind the first half of a surrogate pair. Not in upstream, where
  /// the text model asks for the length and for the character.
  int validateColumn(int lineNumber, int column);
  int getLineMinColumn(int lineNumber);
  int getLineMaxColumn(int lineNumber);

  /// Returns the column of the first character that is no whitespace, or 0.
  int getLineFirstNonWhitespaceColumn(int lineNumber);

  /// Returns the column after the last character that is no whitespace, or 0.
  int getLineLastNonWhitespaceColumn(int lineNumber);

  List<FindMatch> findMatchesLineByLine(
    Range searchRange,
    SearchData searchData, {
    required bool captureMatches,
    required int limitResultCount,
  });

  /// Get nearest chunk of text after [offset] in the text buffer.
  String getNearestChunk(int offset);
}

abstract interface class ITextBuffer implements IReadonlyTextBuffer {
  /// Replaces every line ending by [newEol].
  void setEol(String newEol);

  /// Makes all edits at once: each range is a place in the text before.
  ApplyEditsResult applyEdits(
    List<ValidAnnotatedEditOperation> rawOperations, {
    required bool recordTrimAutoWhitespace,
    required bool computeUndoEdits,
  });
}

/// The length of the first line that is enough to find its language.
const kFirstLineDetectionLengthLimit = 1000;

/// A model.
///
/// Without a value a flag is false, an owner id 0, which stands for all owners,
/// and the end of a line [EndOfLinePreference.textDefined].
abstract interface class ITextModel
    implements IDisposable, ITokenizerSource, ICursorSimpleModel {
  /// Gets the resource associated with this editor model.
  ResourceUri get uri;

  /// A unique identifier associated with this model.
  String get id;

  /// This model is constructed for a simple widget code editor.
  bool get isForSimpleWidget;

  /// Register a view model on this model.
  void registerViewModel(IViewModel viewModel);

  /// Unregister a view model on this model.
  void unregisterViewModel(IViewModel viewModel);

  /// If true, the text model might contain RTL.
  /// If false, the text model **contains only** contain LTR.
  bool get mightContainRtl;

  /// If true, the text model might contain LINE SEPARATOR (LS), PARAGRAPH
  /// SEPARATOR (PS).
  /// If false, the text model definitely does not contain these.
  bool get mightContainUnusualLineTerminators;

  void removeUnusualLineTerminators([List<Selection>? selections]);

  /// If true, the text model might contain non basic ASCII.
  /// If false, the text model **contains only** basic ASCII.
  bool get mightContainNonBasicAscii;

  /// Get the resolved options for this model.
  TextModelResolvedOptions get options;

  /// Get the formatting options for this model.
  FormattingOptions get formattingOptions;

  /// Get the current version id of the model.
  /// Anytime a change happens to the model (even undo/redo), the version id is
  /// incremented.
  int get versionId;

  /// Get the alternative version id of the model.
  /// This alternative version id is not always incremented, it will return the
  /// same values in the case of undo-redo.
  int get alternativeVersionId;

  /// Replace the entire text buffer value contained in this model.
  void setValue(String newValue);

  /// Replace the entire text buffer value contained in this model by that of
  /// [snapshot].
  void setValueFromSnapshot(ITextSnapshot snapshot);

  /// Get the text stored in this model.
  ///
  /// With [preserveBom] it has the byte order mark that was detected when the
  /// model was constructed.
  String getValue({EndOfLinePreference eol, bool preserveBom});

  /// Get the text stored in this model (it is safe to consume it
  /// asynchronously), as [getValue] does.
  ITextSnapshot createSnapshot({bool preserveBom});

  /// Get the length of the text that [getValue] returns.
  int getValueLength({EndOfLinePreference eol, bool preserveBom});

  /// Check if the raw text stored in this model equals another raw text.
  bool equalsTextBuffer(ITextBuffer other);

  /// Get the underling text buffer.
  ITextBuffer get textBuffer;

  /// Get the text in a certain range.
  ///
  /// [eol] will only be used for multiline ranges.
  String getValueInRange(Range range, [EndOfLinePreference eol]);

  /// Get the length of text in a certain range.
  int getValueLengthInRange(Range range, [EndOfLinePreference eol]);

  /// Get the character count of text in a certain range.
  int getCharacterCountInRange(Range range, [EndOfLinePreference eol]);

  /// Splits characters in two buckets. First bucket (A) is of characters that
  /// sit in lines with length < `LONG_LINE_BOUNDARY`. Second bucket (B) is of
  /// characters that sit in lines with length >= `LONG_LINE_BOUNDARY`.
  /// If count(B) > count(A) return true. Returns false otherwise.
  bool isDominatedByLongLines();

  /// Get the number of lines in the model.
  @override
  int get lineCount;

  /// Get the text for a certain line.
  @override
  String getLineContent(int lineNumber);

  /// Get the line injected text for a certain line.
  List<LineInjectedText> getLineInjectedText(int lineNumber, {int ownerId});

  /// The injected text of the lines from [startLineNumber] to [endLineNumber],
  /// in the order of the text. Takes less time than asking for each line.
  List<LineInjectedText> getLinesInjectedText(
    int startLineNumber,
    int endLineNumber, {
    int ownerId,
  });

  /// Get the text length for a certain line.
  @override
  int getLineLength(int lineNumber);

  /// Get the text for all lines.
  List<String> getLinesContent();

  /// Get the end of line sequence predominantly used in the text buffer, as
  /// `\n` or `\r\n`.
  String get eol;

  /// Get the end of line sequence predominantly used in the text buffer.
  EndOfLineSequence get endOfLineSequence;

  /// Get the minimum legal column for line at [lineNumber]
  @override
  int getLineMinColumn(int lineNumber);

  /// Get the maximum legal column for line at [lineNumber]
  @override
  int getLineMaxColumn(int lineNumber);

  /// Returns the column before the first non whitespace character for line at
  /// [lineNumber].
  /// Returns 0 if line is empty or contains only whitespace.
  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber);

  /// Returns the column after the last non whitespace character for line at
  /// [lineNumber].
  /// Returns 0 if line is empty or contains only whitespace.
  @override
  int getLineLastNonWhitespaceColumn(int lineNumber);

  /// Create a valid position.
  Position validatePosition(Position position);

  /// Advances the given position by the given offset (negative offsets are also
  /// accepted) and returns it as a new valid position.
  ///
  /// If the offset and position are such that their combination goes beyond the
  /// beginning or end of the model, throws an exception.
  ///
  /// If the offset is such that the new position would be in the middle of a
  /// multi-byte line terminator, throws an exception.
  Position modifyPosition(Position position, int offset);

  /// Create a valid range.
  Range validateRange(Range range);

  /// Verifies the range is valid.
  bool isValidRange(Range range);

  /// Converts the position to a zero-based offset.
  ///
  /// The position will be adjusted, as [validatePosition] does.
  int getOffsetAt(Position position);

  /// Converts a zero-based offset to a position.
  Position getPositionAt(int offset);

  /// Get a range covering the entire model.
  Range get fullModelRange;

  /// Returns if the model was disposed or not.
  bool get isDisposed;

  /// Whether `dispose` is running, and those who use the model hear of it.
  bool get isDisposing;

  /// This model is so large that it would not be a good idea to sync it over
  /// to web workers or other places.
  bool get isTooLargeForSyncing;

  /// The file is so large, that even tokenization is disabled.
  bool get isTooLargeForTokenization;

  /// The file is so large, that operations on it might be too large for heap
  /// and can lead to OOM crashes so they should be disabled.
  bool get isTooLargeForHeapOperation;

  /// Search the model for [searchString], which is a regular expression if
  /// [isRegex] is set.
  ///
  /// Only searches inside the ranges of [searchScope], if there are any. Set
  /// [wordSeparators] to match entire words only. With [captureMatches] the
  /// result will contain the captured groups. [limitResultCount] is 999 if it
  /// is not given.
  ///
  /// Returns the ranges where the matches are. It is empty if no matches have
  /// been found.
  List<FindMatch> findMatches(
    String searchString, {
    List<Range>? searchScope,
    required bool isRegex,
    required bool matchCase,
    required String? wordSeparators,
    required bool captureMatches,
    int? limitResultCount,
  });

  /// Search the model for the next match after [searchStart]. Loops to the
  /// beginning of the model if needed.
  ///
  /// [findMatches] explains the parameters.
  FindMatch? findNextMatch(
    String searchString,
    Position searchStart, {
    required bool isRegex,
    required bool matchCase,
    required String? wordSeparators,
    required bool captureMatches,
  });

  /// Search the model for the previous match before [searchStart]. Loops to the
  /// end of the model if needed.
  ///
  /// [findMatches] explains the parameters.
  FindMatch? findPreviousMatch(
    String searchString,
    Position searchStart, {
    required bool isRegex,
    required bool matchCase,
    required String? wordSeparators,
    required bool captureMatches,
  });

  /// Get the language associated with this model.
  String get languageId;

  /// Set the current language mode associated with the model.
  ///
  /// [source] is the source of the call that set the language.
  void setLanguage(String languageId, [String? source]);

  /// Set the current language mode associated with the model, and follow
  /// [languageSelection] when it changes.
  ///
  /// [source] is the source of the call that set the language.
  void setLanguageSelection(
    ILanguageSelection languageSelection, [
    String? source,
  ]);

  /// Returns the real (inner-most) language mode at a given position.
  /// The result might be inaccurate. Use
  /// [ITokenizationTextModelPart.forceTokenization] to ensure accurate tokens.
  String getLanguageIdAtPosition(int lineNumber, int column);

  /// Get the word under or besides [position], or null if there is none.
  WordAtPosition? getWordAtPosition(Position position);

  /// Get the word under or besides [position], trimmed to its column.
  WordAtPosition getWordUntilPosition(Position position);

  /// Change the decorations. The callback will be called with a change accessor
  /// that becomes invalid as soon as the callback finishes executing.
  /// This allows for all events to be queued up until the change is completed.
  /// Returns whatever the callback returns.
  ///
  /// [ownerId] identifies the editor id in which these decorations should
  /// appear. If no [ownerId] is provided, the decorations will appear in all
  /// editors that attach this model.
  T? changeDecorations<T>(
    T Function(IModelDecorationsChangeAccessor changeAccessor) callback, {
    int ownerId,
  });

  /// Perform a minimum amount of operations, in order to transform the
  /// decorations identified by [oldDecorations] to the decorations described by
  /// [newDecorations] and returns the new identifiers associated with the
  /// resulting decorations.
  ///
  /// [ownerId] identifies the editor id in which these decorations should
  /// appear. If no [ownerId] is provided, the decorations will appear in all
  /// editors that attach this model.
  List<String> deltaDecorations(
    List<String> oldDecorations,
    List<ModelDeltaDecoration> newDecorations, {
    int ownerId,
  });

  /// Remove all decorations that have been added with this specific [ownerId].
  void removeAllDecorationsWithOwnerId(int ownerId);

  /// Get the options associated with the decoration [id], or null if it was not
  /// found.
  ModelDecorationOptions? getDecorationOptions(String id);

  /// Get the range associated with the decoration [id], or null if it was not
  /// found.
  Range? getDecorationRange(String id);

  /// Gets all the decorations for the line [lineNumber] as a list.
  ///
  /// [getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getLineDecorations(
    int lineNumber, {
    int ownerId,
    bool filterOutValidation,
    bool filterFontDecorations,
  });

  /// Gets all the font decorations in [range] as a list.
  ///
  /// [getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getFontDecorationsInRange(Range range, {int ownerId});

  /// Gets all the decorations for the lines between [startLineNumber] and
  /// [endLineNumber] as a list.
  ///
  /// [getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getLinesDecorations(
    int startLineNumber,
    int endLineNumber, {
    int ownerId,
    bool filterOutValidation,
    bool filterFontDecorations,
  });

  /// Gets all the decorations in a range as a list. Only the lines of [range]
  /// are used for filtering.
  /// So for now it returns all the decorations on the same line as [range].
  ///
  /// - [ownerId]: If set, it will ignore decorations belonging to other owners.
  /// - [filterOutValidation]: If set, it will ignore decorations specific to
  ///   validation (i.e. warnings, errors).
  /// - [filterFontDecorations]: If set, it will ignore font decorations.
  /// - [onlyMinimapDecorations]: If set, it will return only decorations that
  ///   render in the minimap.
  /// - [onlyMarginDecorations]: If set, it will return only decorations that
  ///   render in the glyph margin.
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    int ownerId,
    bool filterOutValidation,
    bool filterFontDecorations,
    bool onlyMinimapDecorations,
    bool onlyMarginDecorations,
  });

  /// Gets all the decorations as a list.
  ///
  /// [getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getAllDecorations({
    int ownerId,
    bool filterOutValidation,
    bool filterFontDecorations,
  });

  /// Gets all decorations that render in the glyph margin as a list.
  ///
  /// [getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getAllMarginDecorations({int ownerId});

  /// Another number as soon as [getAllMarginDecorations] may have others, or the
  /// same in other lines. An edit within a line leaves it as it is.
  int get marginDecorationsVersion;

  /// Whether [getAllMarginDecorations] has any, without looking for them.
  bool get hasMarginDecorations;

  /// Another number as soon as [getOverviewRulerDecorations] may have others, or the
  /// same in other lines or in another order. Nearly every edit within a line leaves it
  /// as it is.
  int get overviewRulerDecorationsVersion;

  /// Gets all the decorations that should be rendered in the overview ruler as
  /// a list.
  ///
  /// [getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getOverviewRulerDecorations({
    int ownerId,
    bool filterOutValidation,
    bool filterFontDecorations,
  });

  /// Gets all the decorations that contain injected text.
  ///
  /// [getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getInjectedTextDecorations({int ownerId});

  /// Gets all the decorations that contain custom line heights.
  ///
  /// [getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getCustomLineHeightsDecorations({int ownerId});

  /// Gets all the decorations in [range] that contain custom line heights.
  ///
  /// [getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getCustomLineHeightsDecorationsInRange(
    Range range, {
    int ownerId,
  });

  /// Get the range that [setTrackedRange] returned the [id] of.
  Range? getTrackedRange(String id);

  /// Follow [newRange] through the edits of the text, instead of the range [id]
  /// if it is not null. Returns the id of [newRange], or null if it is null.
  String? setTrackedRange(
    String? id,
    Range? newRange,
    TrackedRangeStickiness newStickiness,
  );

  /// Normalize a string containing whitespace according to indentation rules
  /// (converts to spaces or to tabs).
  String normalizeIndentation(String str);

  /// Change the options of this model. Those that are null stay as they are.
  void updateOptions({
    int? tabSize,
    IndentSize? indentSize,
    bool? insertSpaces,
    bool? trimAutoWhitespace,
    BracketPairColorizationOptions? bracketColorizationOptions,
  });

  /// Detect the indentation options for this model from its content.
  void detectIndentation({
    required bool defaultInsertSpaces,
    required int defaultTabSize,
  });

  /// Close the current undo-redo element.
  /// This offers a way to create an undo/redo stop point.
  void pushStackElement();

  /// Open the current undo-redo element.
  /// This offers a way to remove the current undo/redo stop point.
  void popStackElement();

  void edit(TextEdit edit, {TextModelEditSource? reason});

  /// Push edit operations, basically editing the model. This is the preferred
  /// way of editing the model. The edit operations will land on the undo stack.
  ///
  /// [beforeCursorState] is the cursor state before the edit operations. This
  /// cursor state will be returned when [undo] or [redo] are invoked.
  /// [cursorStateComputer] can compute the resulting cursors state after the
  /// edit operations have been executed. Returns what it returned.
  /// Edits with the same [group] are undone and redone together, also in
  /// different models.
  List<Selection>? pushEditOperations(
    List<Selection>? beforeCursorState,
    List<SingleEditOperation> editOperations,
    CursorStateComputer? cursorStateComputer, {
    UndoRedoGroup? group,
    TextModelEditSource? reason,
  });

  /// Change the end of line sequence. This is the preferred way of changing the
  /// eol sequence. This will land on the undo stack.
  void pushEol(EndOfLineSequence eol);

  /// Edit the model without adding the edits to the undo stack.
  /// This can have dire consequences on the undo stack! See
  /// [pushEditOperations] for the preferred way.
  ///
  /// With [computeUndoEdits], returns the inverse edit operations, that, when
  /// applied, will bring the model back to the previous state. Returns null
  /// otherwise.
  List<ValidEditOperation>? applyEdits(
    List<SingleEditOperation> operations, {
    bool computeUndoEdits,
    TextModelEditSource? reason,
  });

  /// Change the end of line sequence without recording in the undo stack.
  /// This can have dire consequences on the undo stack! See [pushEol] for the
  /// preferred way.
  void setEol(EndOfLineSequence eol);

  /// Takes back the [changes] of a step of the history after which the text had the
  /// version [fromAlternativeVersionId].
  void applyUndo(
    List<TextChange> changes,
    EndOfLineSequence eol,
    int resultingAlternativeVersionId,
    List<Selection>? resultingSelection, {
    required int fromAlternativeVersionId,
  });

  void applyRedo(
    List<TextChange> changes,
    EndOfLineSequence eol,
    int resultingAlternativeVersionId,
    List<Selection>? resultingSelection, {
    required int fromAlternativeVersionId,
  });

  /// Undo edit operations until the previous undo/redo point.
  /// The inverse edit operations will be pushed on the redo stack.
  FutureOr<void> undo();

  /// Is there anything in the undo stack?
  bool get canUndo;

  /// Redo edit operations until the next undo/redo point.
  /// The inverse edit operations will be pushed on the undo stack.
  FutureOr<void> redo();

  /// Is there anything in the redo stack?
  bool get canRedo;

  /// An event emitted when the contents of the model have changed.
  Event<ModelContentChangedEvent> get onDidChangeContent;

  /// An event emitted when decorations of the model have changed.
  Event<ModelDecorationsChangedEvent> get onDidChangeDecorations;

  /// An event emitted when line heights from decorations changes.
  /// This event is emitted only when adding, removing or changing a decoration
  /// and not when doing edits in the model (i.e. when decoration ranges change)
  Event<ModelLineHeightChangedEvent> get onDidChangeLineHeight;

  /// An event emitted when the font from decorations changes.
  /// This event is emitted only when adding, removing or changing a decoration
  /// and not when doing edits in the model (i.e. when decoration ranges change)
  Event<ModelFontChangedEvent> get onDidChangeFont;

  /// An event emitted when the model options have changed.
  Event<ModelOptionsChangedEvent> get onDidChangeOptions;

  /// An event emitted when the language associated with the model has changed.
  Event<ModelLanguageChangedEvent> get onDidChangeLanguage;

  /// An event emitted when the language configuration associated with the model
  /// has changed.
  Event<ModelLanguageConfigurationChangedEvent>
  get onDidChangeLanguageConfiguration;

  /// An event emitted when the tokens associated with the model have changed.
  Event<ModelTokensChangedEvent> get onDidChangeTokens;

  /// An event emitted when the model has been attached to the first editor or
  /// detached from the last editor.
  Event<void> get onDidChangeAttached;

  /// An event emitted right before disposing the model.
  Event<void> get onWillDispose;

  /// Destroy this model.
  @override
  void dispose();

  IAttachedView onBeforeAttached();

  void onBeforeDetached(IAttachedView view);

  /// Returns if this model is attached to an editor or not.
  bool get isAttachedToEditor;

  /// Returns the count of editors this model is attached to.
  int get attachedEditorCount;

  /// Among all positions that are projected to the same position in the
  /// underlying text model as the given position, select a unique position as
  /// indicated by the affinity.
  ///
  /// [PositionAffinity.left]:
  /// The normalized position must be equal or left to the requested position.
  ///
  /// [PositionAffinity.right]:
  /// The normalized position must be equal or right to the requested position.
  @override
  Position normalizePosition(Position position, PositionAffinity affinity);

  /// Gets the column at which indentation stops at a given line.
  @override
  int getLineIndentColumn(int lineNumber);

  /// Returns an object that can be used to query brackets.
  IBracketPairsTextModelPart get bracketPairs;

  /// Returns an object that can be used to query indent guides.
  IGuidesTextModelPart get guides;

  @override
  ITokenizationTextModelPart get tokenization;
}

/// Tells a text model which of its lines an editor shows.
abstract interface class IAttachedView {
  /// [stabilized] indicates if the visible lines are probably going to change
  /// soon or can be considered stable.
  /// Is true on reveal range and false on scroll.
  /// Tokenizers should tokenize synchronously if stabilized is true.
  void setVisibleLines(
    List<({int startLineNumber, int endLineNumber})> visibleLines, {
    required bool stabilized,
  });
}

enum PositionAffinity {
  /// Prefers the left most position.
  left,

  /// Prefers the right most position.
  right,

  /// No preference.
  none,

  /// If the given position is on injected text, prefers the position left of it.
  leftOfInjectedText,

  /// If the given position is on injected text, prefers the position right of
  /// it.
  rightOfInjectedText,
}

/// Whether services that work on a copy of the text should have [model].
bool shouldSynchronizeModel(ITextModel model) =>
    !model.isTooLargeForSyncing && !model.isForSimpleWidget;
