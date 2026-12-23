import 'core/edit_operation.dart';
import 'core/position.dart';
import 'core/range.dart';
import 'core/text_change.dart';
import 'core/word_character_classifier.dart';
import 'model/mirror_text_model.dart';
import 'tokenization_text_model_part.dart';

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

/// An edit whose range is in the text.
class const ValidAnnotatedEditOperation({
  required final SingleEditOperationIdentifier? identifier,
  @override required final Range range,
  @override required final String? text,
  @override required final bool forceMoveMarkers,

  /// Whether the operation inserts automatic whitespace that can be removed on
  /// the next edit.
  required final bool isAutoWhitespaceEdit,

  /// Whether the operation is in a set of operations that are tracked and
  /// should not be "simplified".
  required final bool isTracked,
}) implements SingleEditOperation;

/// A change that a text buffer made.
class const InternalModelContentChange({
  required super.range,
  required super.rangeOffset,
  required super.rangeLength,
  required super.text,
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

/// The options of a text model.
///
/// Only what the tree of brackets needs. The rest comes with the text model.
class const TextModelResolvedOptions({required final int tabSize});

/// A model.
///
/// Only what the tokens and the tree of brackets need. The rest comes with the text model.
abstract interface class ITextModel {
  /// The part that has the tokens.
  ITokenizationTextModelPart get tokenization;

  int get lineCount;

  int getLineLength(int lineNumber);

  /// The language associated with this model.
  String get languageId;

  TextModelResolvedOptions get options;

  String getLineContent(int lineNumber);

  /// Returns the column before the first character of a line that is not
  /// whitespace, or 0 if there is none.
  int getLineFirstNonWhitespaceColumn(int lineNumber);
}
