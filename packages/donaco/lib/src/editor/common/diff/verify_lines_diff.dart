import '../core/text/abstract_text.dart';
import 'default_lines_diff_computer/utils.dart';
import 'lines_diff_computer.dart';
import 'range_mapping.dart';

/// Whether a diff is correct: applying its inner changes to the original
/// reproduces the modified text.
enum LinesDiffValidity {
  valid,
  invalid,

  /// The diff has changes without inner changes, which cannot be checked.
  unverified,
}

/// Checks that applying the inner changes of [diff] to the original reproduces
/// the modified text.
///
/// With [ignoreTrimWhitespace], lines only need to agree after trimming.
LinesDiffValidity verifyLinesDiff(
  LinesDiff diff,
  List<String> originalLines,
  List<String> modifiedLines, {
  required bool ignoreTrimWhitespace,
}) {
  if (diff.changes.any((change) => change.innerChanges == null)) {
    return .unverified;
  }
  final String actual;
  try {
    actual = DetailedLineRangeMapping.toTextEdit(
      diff.changes,
      ArrayText(modifiedLines),
    ).normalize().apply(ArrayText(originalLines));
  } catch (_) {
    // The diff has positions that are not in the texts.
    return .invalid;
  }
  String normalize(String line) => ignoreTrimWhitespace ? trimLine(line) : line;
  final actualLines = actual.split('\n');
  if (actualLines.length != modifiedLines.length) {
    return .invalid;
  }
  for (final (i, line) in actualLines.indexed) {
    if (normalize(line) != normalize(modifiedLines[i])) {
      return .invalid;
    }
  }
  return .valid;
}
