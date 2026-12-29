import '../rule.dart';
import 'line_state.dart';

/// What leads from the state after one line to that after another one of the same
/// file. Mostly that is little, however many rules are at work.
class const StateDifference._(
  /// How many rules have ended.
  final int _ended,

  /// Those that have begun since then, the outermost one first.
  final List<_Begun> _begun,
) {
  factory between(LineState from, LineState to) {
    var (LineState? a, LineState? b) = (from, to);
    var ended = 0;
    final begun = <_Begun>[];
    while (!identical(a, b)) {
      if (a != null && (b == null || a.depth >= b.depth)) {
        ended++;
        a = a.parent;
      } else {
        begun.add(_Begun(b!));
        b = b.parent;
      }
    }
    if (a == null) {
      throw ArgumentError('These are states of different grammars');
    }
    return StateDifference._(ended, begun.reversed.toList());
  }

  /// The second state, for the first one or an equal one.
  LineState applyTo(LineState state) {
    var result = state;
    for (var i = 0; i < _ended; i++) {
      result = result.parent!;
    }
    return _begun.fold(result, (state, begun) => begun.within(state));
  }
}

/// A rule that has begun, without what is around it.
class const _Begun._(
  final Rule _rule,
  final String? _names,
  final String? _contentNames,
  final String? _end, {
  required final bool _hasLineEnd,
}) {
  new(LineState state)
    : this._(
        state.rule,
        _join(state.scope.namesWithin(state.parent?.contentScope)),
        _join(state.contentScope.namesWithin(state.scope)),
        state.end,
        hasLineEnd: state.hasLineEnd,
      );

  /// None is not the same as one that is empty.
  static String? _join(List<String> names) =>
      names.isEmpty ? null : names.join(' ');

  LineState within(LineState parent) {
    final scope = parent.contentScope.push(_names);
    return LineState(
      parent,
      _rule,
      scope: scope,
      contentScope: scope.push(_contentNames),
      end: _end,
      hasLineEnd: _hasLineEnd,
    );
  }
}
