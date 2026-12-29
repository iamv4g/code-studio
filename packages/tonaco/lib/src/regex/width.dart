import 'dart:math' as math;

import 'node.dart';

/// How many code points a node matches, at least and at most.
///
/// [max] is null if there is no limit.
class const Width(final int min, final int? max) {
  static const zero = Width(0, 0);
  static const any = Width(0, null);

  bool get isFixed => min == max;

  Width operator +(Width other) =>
      Width(_limit(min + other.min), switch ((max, other.max)) {
        (final a?, final b?) => _limit(a + b),
        _ => null,
      });

  /// The width of either this or [other].
  Width operator |(Width other) =>
      Width(math.min(min, other.min), switch ((max, other.max)) {
        (final a?, final b?) => math.max(a, b),
        _ => null,
      });

  Width repeat(int least, int? most) =>
      Width(_limit(min * least), switch ((max, most)) {
        (0, _) || (_, 0) => 0,
        (final a?, final b?) => _limit(a * b),
        _ => null,
      });

  /// Repeats within each other can go beyond what a number holds.
  static int _limit(int value) => math.min(value, 0x3fffffff);
}

/// Finds the width of nodes, that of each group only once.
///
/// With [foldsSeveral], one code point of the text can stand for several of the
/// pattern when the case does not matter, as `ß` for `ss`.
class WidthFinder(
  final List<GroupNode> _groups, {
  final bool foldsSeveral = true,
}) {
  final Map<int, Width> _known = {};
  final Set<int> _open = {};

  Width of(Node node) => switch (node) {
    // Some fold to two or three.
    TextNode(:final codePoints, ignoreCase: true) when foldsSeveral => Width(
      (codePoints.length + 2) ~/ 3,
      codePoints.length * 3,
    ),
    TextNode(:final codePoints) => Width(codePoints.length, codePoints.length),
    SetNode() => const Width(1, 1),
    SequenceNode(:final nodes) => nodes.map(of).fold(.zero, (a, b) => a + b),
    AlternationNode(:final nodes) => nodes.map(of).reduce((a, b) => a | b),
    RepeatNode(:final body, :final min, :final max) => of(
      body,
    ).repeat(min, max),
    GroupNode() => _ofGroup(node),
    AtomicNode(:final body) => of(body),
    CallNode(:final target) => _ofGroup(target),
    BackreferenceNode(isWithin: true) => .any,
    BackreferenceNode(:final groups) =>
      groups.map((group) => _ofGroup(_groups[group])).reduce((a, b) => a | b),
    ConditionNode(:final condition, :final then, :final otherwise) =>
      (of(condition) + of(then)) | of(otherwise),
    AbsentNode(body: null) => .any,
    AbsentNode(:final body?) => of(body),
    LookNode() ||
    AssertionNode() ||
    GroupCheckNode() ||
    AbsentLimitNode() ||
    KeepNode() => .zero,
  };

  Width _ofGroup(GroupNode group) {
    if (_known[group.index] case final width?) return width;
    if (!_open.add(group.index)) return .any;
    final width = of(group.body);
    _open.remove(group.index);
    return _known[group.index] = width;
  }
}
