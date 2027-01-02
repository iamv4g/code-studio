import '../../../../base/common/async.dart';
import '../../../../base/common/cancellation.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/languages.dart';
import '../../smart_select/browser/bracket_selections.dart';
import 'words_in_line.dart';

/// How far from the cursor the word of an item is in the text.
abstract class const WordDistance() {
  /// For items that are all equally far.
  static const WordDistance none = _NoDistance();

  /// Reads the text between the brackets around the cursor of [editor], in slices. It is
  /// [none] unless the option `suggest.localityBonus` is on.
  static Future<WordDistance> around(
    CodeEditor editor, {
    CancellationToken token = .none,
    TimeSlices? slices,
  }) async {
    if (!editor.hasOpenText || !editor.getOption(.suggest).localityBonus) {
      return none;
    }
    final text = editor.text;
    final position = editor.position;
    final version = text.versionId;
    final [ranges] = bracketSelections(text, [position]);
    if (ranges.isEmpty) return none;

    final finder = WordFinder(
      editor.services.languageConfigurations
          .getLanguageConfiguration(text.languageId)
          .wordDefinition,
    );
    final places = <String, List<Position>>{};
    slices ??= TimeSlices();
    final innermost = ranges.first;
    final Range(:startLineNumber, :endLineNumber) = innermost;
    final parts = inParts(endLineNumber - startLineNumber, (from, to) {
      for (var i = from; i < to; i++) {
        final line = startLineNumber + i;
        final words = finder.wordsIn(text.getLineContent(line));
        while (words.moveNext()) {
          final word = words.word;
          if (word.isEmpty) continue;
          (places[word] ??= []).add(Position(line, words.start + 1));
        }
      }
    });
    for (final _ in parts) {
      if (!slices.isOver) continue;
      await slices.rest();
      if (token.isCancellationRequested ||
          text.isDisposed ||
          text.versionId != version) {
        return none;
      }
    }
    places.remove(text.getWordUntilPosition(position).word);
    return _BracketDistance(editor, position, innermost, places);
  }

  /// A small number: 0 if the nearest place with the word is between the brackets, 1 if it
  /// is beside them in the same lines, and 2 if none is there. [anchor] is where the list
  /// was asked for.
  int of(Position anchor, CompletionItem item);
}

class const _NoDistance() extends WordDistance {
  @override
  int of(Position anchor, CompletionItem item) => 0;
}

class _BracketDistance(
  final CodeEditor _editor,
  final Position _position,

  /// The text between the innermost brackets around the cursor.
  final Range _innermost,

  /// Where each word begins, from the first place to the last.
  final Map<String, List<Position>> _places,
) extends WordDistance {
  @override
  int of(Position anchor, CompletionItem item) {
    if (_position != _editor.position) return 0;
    final places = item.kind == .keyword ? null : _places[item.label];
    if (places == null) return 2;

    // The last one before the anchor, or else the first one.
    var (low, high) = (1, places.length);
    while (low < high) {
      final middle = (low + high) >> 1;
      if (places[middle].isBefore(anchor)) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final Position(:lineNumber, :column) = places[low - 1];
    final end = column + item.label.length;
    return _innermost.containsRange(Range(lineNumber, column, lineNumber, end))
        ? 0
        : 1;
  }
}
