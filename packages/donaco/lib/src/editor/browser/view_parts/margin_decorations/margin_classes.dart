import 'dart:typed_data';

import '../../../common/view_layout/view_lines_viewport_data.dart';
import '../../../common/view_model/view_model_decoration.dart';

/// Classes of decorations by the line in view that has them. A line without one
/// is left out.
///
/// Each class is there once, however many decorations bring it, and they are in
/// the order of their names, so that the look of a line does not depend on which
/// decoration came first.
typedef LineClasses = Map<int, List<String>>;

extension MarginClasses on ViewportData {
  /// What decorations have over the whole margin.
  LineClasses findMarginClasses() => _findClasses([
    for (final ViewModelDecoration(:range, :options)
        in getDecorationsInViewport())
      if (options.marginClassName case final className?)
        (className, range.startLineNumber, range.endLineNumber),
  ]);

  /// What decorations have between the number of a line and its text.
  LineClasses findLineDecorationClasses() => _findClasses([
    for (final ViewModelDecoration(:range, :options)
        in getDecorationsInViewport()) ...[
      if (options.linesDecorationsClassName case final className?)
        (className, range.startLineNumber, range.endLineNumber),
      if (options.firstLineDecorationClassName case final className?)
        (className, range.startLineNumber, range.startLineNumber),
    ],
  ]);

  LineClasses _findClasses(List<(String, int first, int last)> decorations) {
    if (decorations.isEmpty) {
      return const {};
    }
    final length = endLineNumber - startLineNumber + 1;
    // For each class how many decorations begin at a line, less those that ended
    // before it. So one of many lines costs no more than one of a single line.
    final changes = <String, Int32List>{};
    for (final (className, first, last) in decorations) {
      final ofClass = changes[className] ??= Int32List(length + 1);
      // One that is not in view begins where it ends, and so counts nowhere.
      ofClass[(first - startLineNumber).clamp(0, length)]++;
      ofClass[(last + 1 - startLineNumber).clamp(0, length)]--;
    }
    final result = <int, List<String>>{};
    for (final className in changes.keys.toList()..sort()) {
      var count = 0;
      for (final (i, change) in changes[className]!.indexed) {
        count += change;
        if (count > 0) {
          (result[startLineNumber + i] ??= []).add(className);
        }
      }
    }
    return result;
  }
}
