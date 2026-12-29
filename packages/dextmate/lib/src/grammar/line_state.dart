import '../rule.dart';
import 'scope.dart';

/// Which rules are at work at the end of a line, each within the one before. It is
/// all that the next line has to know.
class LineState(
  /// The state in which the [rule] began, or null for that of the whole file.
  final LineState? parent,
  final Rule rule, {

  /// The scopes of all that the rule covers.
  required final Scope scope,

  /// Those of what is between its start and its end.
  required final Scope contentScope,

  /// What ends the rule, or lets it go on, if that has something of its start in
  /// it.
  final String? end,

  /// Whether the start of the rule had the end of its line in it. The next line
  /// then goes on right behind the start.
  final bool hasLineEnd = false,
}) {
  /// How many rules are at work.
  final int depth = parent == null ? 1 : parent.depth + 1;

  /// The nearest state around this one whose rule asks each line whether it goes
  /// on.
  final LineState? outerWhile = parent == null || parent.rule is BeginWhileRule
      ? parent
      : parent.outerWhile;

  /// This state without the scope of the content.
  LineState get atEnd => identical(scope, contentScope)
      ? this
      : LineState(
          parent,
          rule,
          scope: scope,
          contentScope: scope,
          end: end,
          hasLineEnd: hasLineEnd,
        );

  /// Whether the next line has the same tokens after both. Upstream compares neither
  /// [hasLineEnd] nor [scope], and of the content only that of the innermost rule.
  bool equals(LineState other) {
    if (depth != other.depth) return false;
    var (LineState? a, LineState? b) = (this, other);
    while (!identical(a, b)) {
      if (a == null ||
          b == null ||
          !identical(a.rule, b.rule) ||
          a.end != b.end ||
          a.hasLineEnd != b.hasLineEnd ||
          // Each scope only up to the next one, so that a name counts once.
          !a.contentScope.equals(
            b.contentScope,
            outer: a.scope,
            otherOuter: b.scope,
          ) ||
          !a.scope.equals(
            b.scope,
            outer: a.parent?.contentScope,
            otherOuter: b.parent?.contentScope,
          )) {
        return false;
      }
      (a, b) = (a.parent, b.parent);
    }
    return true;
  }
}
