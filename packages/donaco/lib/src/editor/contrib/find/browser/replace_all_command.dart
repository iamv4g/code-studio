import 'package:collection/collection.dart';

import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';

/// What takes the place of a text.
typedef Replacement = ({Range range, String text});

/// Makes all of [replacements], whose ranges do not overlap. The cursor stays with its
/// text.
class ReplaceAllCommand(
  final Selection _editorSelection,
  final List<Replacement> _replacements,
) implements ICommand {
  late final String _trackedEditorSelectionId;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    int compare(Replacement a, Replacement b) =>
        Range.compareRangesUsingStarts(a.range, b.range);
    final sorted = _replacements.isSorted(compare)
        ? _replacements
        : (_replacements.toList()..sort(compare));

    // Those that touch each other become one.
    var i = 0;
    while (i < sorted.length) {
      final (:range, :text) = sorted[i++];
      if (i == sorted.length || !_touches(range, sorted[i].range)) {
        builder.addEditOperation(range, text);
        continue;
      }
      final texts = StringBuffer(text);
      var end = range;
      while (i < sorted.length && _touches(end, sorted[i].range)) {
        texts.write(sorted[i].text);
        end = sorted[i++].range;
      }
      builder.addEditOperation(
        .fromPositions(range.startPosition, end.endPosition),
        texts.toString(),
      );
    }

    _trackedEditorSelectionId = builder.trackSelection(_editorSelection);
  }

  static bool _touches(Range a, Range b) =>
      a.endLineNumber == b.startLineNumber && a.endColumn == b.startColumn;

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => helper.getTrackedSelection(_trackedEditorSelectionId);
}
