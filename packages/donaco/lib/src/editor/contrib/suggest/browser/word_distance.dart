import 'dart:math' as math;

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
  }) async {
    if (!editor.hasOpenText || !editor.getOption(.suggest).localityBonus) {
      return none;
    }
    final text = editor.text;
    final position = editor.position;
    final version = text.versionId;
    final [ranges] = bracketSelections(text, [position]);
    if (ranges.isEmpty) return none;

    final definition = editor.services.languageConfigurations
        .getLanguageConfiguration(text.languageId)
        .wordDefinition;
    final places = <String, List<Position>>{};
    final slices = TimeSlices();
    final Range(:startLineNumber, :endLineNumber) = ranges.first;
    for (var line = startLineNumber; line < endLineNumber; line++) {
      if ((line - startLineNumber) & 0x1f == 0x1f && slices.isOver) {
        await slices.rest();
        if (token.isCancellationRequested ||
            text.isDisposed ||
            text.versionId != version) {
          return none;
        }
      }
      for (final (:word, :start) in wordsIn(
        text.getLineContent(line),
        definition,
      )) {
        (places[word] ??= []).add(Position(line, start + 1));
      }
    }
    places.remove(text.getWordUntilPosition(position).word);
    return _BracketDistance(editor, position, ranges, places);
  }

  /// How many pairs of brackets the cursor is further inside than the nearest place with
  /// the word, a small number. [anchor] is where the list was asked for.
  int of(Position anchor, CompletionItem item);
}

class const _NoDistance() extends WordDistance {
  @override
  int of(Position anchor, CompletionItem item) => 0;
}

class _BracketDistance(
  final CodeEditor _editor,
  final Position _position,

  /// The text between the brackets around the cursor, from the innermost ones on.
  final List<Range> _ranges,

  /// Where each word begins, from the first place to the last.
  final Map<String, List<Position>> _places,
) extends WordDistance {
  @override
  int of(Position anchor, CompletionItem item) {
    if (_position != _editor.position) return 0;
    final places = item.kind == .keyword ? null : _places[item.label];
    // Farther than all that are there.
    if (places == null) return _ranges.length + 1;

    // The last one before the anchor, or else the first one.
    var (low, high) = (0, places.length);
    while (low < high) {
      final middle = (low + high) >> 1;
      if (places[middle].isBefore(anchor)) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final Position(:lineNumber, :column) = places[math.max(0, low - 1)];
    final range = Range(
      lineNumber,
      column,
      lineNumber,
      column + item.label.length,
    );
    return _ranges.length -
        _ranges.takeWhile((around) => around.containsRange(range)).length;
  }
}
