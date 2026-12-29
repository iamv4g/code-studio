import 'char_set.dart';
import 'node.dart';
import 'width.dart';

/// Refuses what Oniguruma refuses only when it has read all of an expression:
/// a group that must run itself again, and what cannot be looked for backwards.
void checkOniguruma(RegexTree tree) {
  final widths = WidthFinder(tree.groups, foldsSeveral: false);
  final running = <GroupNode>{};
  _addRunning(tree.root, running);
  for (final group in running) {
    if (!group.isCalled) continue;
    if (_RecursionCheck(group, widths).isEndless) {
      throw const FormatException('never ending recursion');
    }
  }
  _checkLookBehinds(tree.root, widths);
}

/// Adds the groups that [node] can run to [groups]: not those in `(?:…){0}` that
/// nothing else calls.
void _addRunning(Node node, Set<GroupNode> groups) {
  switch (node) {
    case RepeatNode(max: 0):
      break;
    case GroupNode(:final body):
      if (groups.add(node)) _addRunning(body, groups);
    case CallNode(:final target):
      _addRunning(target, groups);
    case _:
      for (final child in childrenOf(node)) {
        _addRunning(child, groups);
      }
  }
}

/// Whether [_group] runs itself on every way, or before it has matched anything.
class _RecursionCheck(final GroupNode _group, final WidthFinder _widths) {
  final Set<GroupNode> _open = {};
  bool _isEndless = false;

  /// How many groups it has gone into. When each calls the next one twice, that
  /// doubles with each, in Oniguruma too, which goes on until it has them all.
  int _visits = 0;
  static const _maxVisits = 1 << 17;

  bool get isEndless {
    final always = _runsAlways(_group.body, atStart: true);
    return _isEndless || always;
  }

  /// Whether each way through [node] runs the group. Notes a way to it that has
  /// matched nothing, which [atStart] says of the way up to [node].
  bool _runsAlways(Node node, {required bool atStart}) {
    bool inAll(Iterable<Node> nodes) {
      var result = true;
      for (final node in nodes) {
        if (!_runsAlways(node, atStart: atStart)) result = false;
      }
      return result;
    }

    switch (node) {
      case SequenceNode(:final nodes):
        var result = false;
        var isAtStart = atStart;
        for (final node in nodes) {
          if (_runsAlways(node, atStart: isAtStart)) result = true;
          if (isAtStart && _widths.of(node).min > 0) isAtStart = false;
        }
        return result;
      case AlternationNode(:final nodes):
        return inAll(nodes);
      case RepeatNode(max: 0):
        return false;
      case RepeatNode(:final body, :final min):
        return _runsAlways(body, atStart: atStart) && min > 0;
      case GroupNode():
        if (node == _group) {
          if (atStart) _isEndless = true;
          return true;
        }
        if (!_open.add(node)) return false;
        if (++_visits > _maxVisits) {
          throw const FormatException('too many calls of groups');
        }
        final result = _runsAlways(node.body, atStart: atStart);
        _open.remove(node);
        return result;
      case CallNode(:final target):
        return _runsAlways(target, atStart: atStart);
      case AtomicNode(:final body) || LookNode(:final body):
        return _runsAlways(body, atStart: atStart);
      case AbsentNode(:final absent, :final body):
        _runsAlways(absent, atStart: atStart);
        return body != null && _runsAlways(body, atStart: atStart);
      case AbsentLimitNode(:final absent?):
        _runsAlways(absent, atStart: atStart);
        return false;
      case ConditionNode(:final condition, :final then, :final otherwise):
        final inCondition = _runsAlways(condition, atStart: atStart);
        final inThen = _runsAlways(
          then,
          atStart: atStart && _widths.of(condition).min == 0,
        );
        final inOther = _runsAlways(otherwise, atStart: atStart);
        return (inCondition || inThen) && inOther;
      case TextNode() ||
          SetNode() ||
          AssertionNode() ||
          BackreferenceNode() ||
          GroupCheckNode() ||
          AbsentLimitNode() ||
          KeepNode():
        return false;
    }
  }
}

/// Whether Oniguruma tries [tree] only where the search begins and behind line
/// breaks, because it begins with `.*`. [dot] is the set of `.`.
///
/// That is right for `.*x`, which has already failed on the rest of the line. But
/// Oniguruma does it for `(?<=a).*` too, which then does not match in the middle
/// of a line. Grammars were written and tried with that.
bool isTriedOncePerLine(RegexTree tree, CharSet dot) {
  final widths = WidthFinder(tree.groups);
  final open = <GroupNode>{};
  late final referred = _referredTo(tree.root).toSet();

  bool begins(Node node) {
    switch (node) {
      case SequenceNode(:final nodes):
        for (final node in nodes) {
          if (begins(node)) return true;
          if (widths.of(node).max != 0 || _goesOver(node)) return false;
        }
        return false;
      case AlternationNode(:final nodes):
        return nodes.every(begins);
      case RepeatNode(body: SetNode(:final set), max: null, isLazy: false)
          when identical(set, dot):
        return true;
      case RepeatNode(:final body, :final min):
        return min > 0 && begins(body);
      case GroupNode(:final index, :final body):
        return !referred.contains(index) && begins(body);
      case AtomicNode(:final body):
        return begins(body);
      case CallNode(:final target) when open.add(target):
        return begins(target);
      case _:
        return false;
    }
  }

  return begins(tree.root);
}

/// Whether something in [node] says what must not come, which Oniguruma looks for
/// on the rest of the line, so that it goes over it although it takes nothing.
/// [node] has no width, and so no group that calls itself.
bool _goesOver(Node node) => switch (node) {
  AbsentNode() || AbsentLimitNode(absent: _?) => true,
  LookNode() || RepeatNode(max: 0) => false,
  CallNode(:final target) => _goesOver(target),
  _ => childrenOf(node).any(_goesOver),
};

/// The groups that something in [node] refers to.
Iterable<int> _referredTo(Node node) => switch (node) {
  BackreferenceNode(:final groups) || GroupCheckNode(:final groups) => groups,
  _ => childrenOf(node).expand(_referredTo),
};

/// The most code points that a look-behind goes back, if there is a limit.
const _kMaxLookBehind = 65535;

void _checkLookBehinds(Node node, WidthFinder widths) {
  if (node case LookNode(isBehind: true, :final body, :final isNegative)) {
    final Width(:min, :max) = widths.of(body);
    if (!_canLookBehind(body, isNegative: isNegative) ||
        (max ?? min) > _kMaxLookBehind) {
      throw const FormatException('invalid pattern in look-behind');
    }
  }
  for (final child in childrenOf(node)) {
    _checkLookBehinds(child, widths);
  }
}

bool _canLookBehind(Node node, {required bool isNegative}) => switch (node) {
  GroupNode() when isNegative => false,
  LookNode(isBehind: false) => false,
  LookNode(isNegative: true) when !isNegative => false,
  AssertionNode(assertion: .textEnd || .textEndOrLastLineBreak) => false,
  AbsentLimitNode() => false,
  CallNode(:final target) => !_limits(target),
  _ => childrenOf(
    node,
  ).every((child) => _canLookBehind(child, isNegative: isNegative)),
};

/// Whether [node] has an [AbsentLimitNode]. Oniguruma does not look into the
/// groups that [node] calls.
bool _limits(Node node) =>
    node is AbsentLimitNode || childrenOf(node).any(_limits);
