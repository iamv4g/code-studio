import '../core/edits/string_edit.dart';
import '../core/ranges/offset_range.dart';
import 'mirror_text_model.dart';

extension ModelContentChangesToStringEdit on List<ModelContentChange> {
  /// The changes of one event, of which the last one in the text comes first,
  /// as an edit of the text before them.
  StringEdit toStringEdit() => StringEdit([
    for (final change in reversed)
      StringReplacement(
        OffsetRange.ofStartAndLength(change.rangeOffset, change.rangeLength),
        change.text,
      ),
  ]);
}
