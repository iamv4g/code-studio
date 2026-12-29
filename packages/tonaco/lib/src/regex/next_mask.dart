import 'dart:typed_data';

import 'case_folding.dart';
import 'char_set.dart';
import 'node.dart';

/// What can stand at a position: one of the 128 characters of ASCII, any other
/// one, or the end of the text.
extension type const NextKind(int value) {
  static const other = NextKind(128);
  static const end = NextKind(129);

  static const count = 130;
}

/// A set of [NextKind]s.
class NextMask._(final Uint32List _bits) {
  new none() : this._(Uint32List(_words));

  factory all() {
    final result = NextMask.none();
    result._bits.fillRange(0, _words, 0xffffffff);
    return result;
  }

  factory of(CharSet set) {
    final result = NextMask.none();
    for (final (first, last) in set.ranges) {
      if (first < 128) result._addAscii(first, last < 128 ? last : 127);
      if (last >= 128) {
        result.add(NextKind.other);
        break;
      }
    }
    return result;
  }

  static const _words = 5;

  void add(NextKind kind) => _bits[kind.value >> 5] |= 1 << (kind.value & 31);

  /// Adds what a UTF-16 [unit] of a text is.
  void addUnit(int unit) {
    final kind = unit < 128 ? unit : NextKind.other.value;
    _bits[kind >> 5] |= 1 << (kind & 31);
  }

  void _addAscii(int first, int last) {
    for (var word = first >> 5; word <= last >> 5; word++) {
      final from = first > word * 32 ? first & 31 : 0;
      final to = last < word * 32 + 31 ? last & 31 : 31;
      _bits[word] |= (0xffffffff >> (31 - to + from)) << from;
    }
  }

  /// Equal for masks that have the same.
  Object get key => (_bits[0], _bits[1], _bits[2], _bits[3], _bits[4] & 3);

  bool has(int kind) => _bits[kind >> 5] >> (kind & 31) & 1 != 0;

  NextMask operator |(NextMask other) => NextMask._(
    Uint32List.fromList([
      for (var i = 0; i < _words; i++) _bits[i] | other._bits[i],
    ]),
  );

  NextMask operator &(NextMask other) => NextMask._(
    Uint32List.fromList([
      for (var i = 0; i < _words; i++) _bits[i] & other._bits[i],
    ]),
  );

  NextMask without(NextMask other) => NextMask._(
    Uint32List.fromList([
      for (var i = 0; i < _words; i++) _bits[i] & ~other._bits[i],
    ]),
  );

  /// Whether the two have something in common.
  bool meets(NextMask other) {
    for (var i = 0; i < _words; i++) {
      if (_bits[i] & other._bits[i] != 0) return true;
    }
    return false;
  }

  bool get isEmpty =>
      _bits[0] | _bits[1] | _bits[2] | _bits[3] | (_bits[4] & 3) == 0;

  /// One byte for each [NextKind], 1 for those of the mask.
  Uint8List toBytes() => Uint8List.fromList([
    for (var i = 0; i < NextKind.count; i++) has(i) ? 1 : 0,
  ]);
}

/// With what a node can go on.
class const NextOf(
  /// What it can begin with when it matches something.
  final NextMask taken,

  /// What can stand behind it when it matches nothing.
  final NextMask passed,
);

/// Finds out with what nodes can begin.
///
/// The answer may hold too much, never too little. With [_skipped] it is about
/// the first character at or behind the place that is none of these: a text in
/// which a word stands and then `(` is one for `\w+\(` and none for `\w+=`.
class NextFinder([final NextMask? _skipped]) {
  static final _all = NextMask.all();
  static final _none = NextMask.none();
  static final _anything = NextOf(_all, _all);

  final Map<Node, NextOf> _found = Map.identity();
  final Map<int, NextOf> _known = {};
  final Set<int> _open = {};

  /// What can stand where [node] begins, if [after] can stand behind it.
  NextMask before(Node node, NextMask after) {
    final NextOf(:taken, :passed) = of(node);
    return taken | (passed & after);
  }

  NextOf of(Node node) {
    if (_found[node] case final next?) return next;
    final next = _find(node);
    // Within a group that is being looked at, the answer is too wide.
    if (_open.isEmpty) _found[node] = next;
    return next;
  }

  NextOf _find(Node node) {
    switch (node) {
      case TextNode(codePoints: []):
        return NextOf(_none, _all);
      case TextNode(:final codePoints, :final ignoreCase):
        var taken = _none;
        for (final codePoint in codePoints) {
          final next = _ofOne(
            ignoreCase
                ? _ignoringCase(codePoint)
                : NextMask.of(CharSet.single(codePoint)),
          );
          taken |= next.taken;
          if (next.passed.isEmpty) return NextOf(taken, _none);
        }
        return NextOf(taken, _all);
      case SetNode(:final set):
        return _ofOne(NextMask.of(set));
      case SequenceNode(:final nodes):
        var taken = _none;
        var passed = _all;
        for (final node in nodes) {
          final next = of(node);
          taken |= passed & next.taken;
          passed &= next.passed;
          if (passed.isEmpty) break;
        }
        return NextOf(taken, passed);
      case AlternationNode(:final nodes):
        return nodes
            .map(of)
            .reduce((a, b) => NextOf(a.taken | b.taken, a.passed | b.passed));
      case RepeatNode(max: 0):
        return NextOf(_none, _all);
      case RepeatNode(:final body, :final min):
        final next = of(body);
        return min == 0 ? NextOf(next.taken, _all) : next;
      case GroupNode():
        return _ofGroup(node);
      case CallNode(:final target):
        return _ofGroup(target);
      case AtomicNode(:final body):
        return of(body);
      case LookNode(isBehind: false, :final body, :final isNegative):
        if (!isNegative) {
          final next = of(body);
          return NextOf(_none, next.taken | next.passed);
        }
        return NextOf(_none, _skipped == null ? _without(body) : _all);
      case AssertionNode(:final assertion):
        return NextOf(_none, _ofAssertion(assertion));
      case ConditionNode(:final condition, :final then, :final otherwise):
        final next = of(SequenceNode([condition, then]));
        final other = of(otherwise);
        return NextOf(next.taken | other.taken, next.passed | other.passed);
      case LookNode() || GroupCheckNode() || AbsentLimitNode() || KeepNode():
        return NextOf(_none, _all);
      case BackreferenceNode() || AbsentNode():
        return _anything;
    }
  }

  /// For something that takes one character of [mask].
  NextOf _ofOne(NextMask mask) {
    final skipped = _skipped;
    if (skipped == null || !mask.meets(skipped)) return NextOf(mask, _none);
    return NextOf(mask.without(skipped), _all);
  }

  NextOf _ofGroup(GroupNode group) {
    if (_known[group.index] case final next?) return next;
    if (!_open.add(group.index)) return _anything;
    final next = of(group.body);
    _open.remove(group.index);
    // Within a group that runs itself, the answer for others is too wide.
    return _open.isEmpty || !group.isCalled ? _known[group.index] = next : next;
  }

  static final _lineEnd = NextMask.of(CharSet.single(0x0a))..add(.end);
  static final _textEnd = NextMask.none()..add(.end);

  static NextMask _ofAssertion(Assertion assertion) => switch (assertion) {
    .lineEnd || .textEndOrLastLineBreak => _lineEnd,
    .textEnd => _textEnd,
    _ => _all,
  };

  /// What can stand where [node] does not match.
  static NextMask _without(Node node) {
    final next = nextSetOf(node);
    if (next == null) return _all;
    final result = NextMask.of(~next.set);
    if (!next.atEnd) result.add(.end);
    return result;
  }

  static NextMask _ignoringCase(int codePoint) {
    final several = CaseFolding.foldToSeveral(codePoint);
    if (several != null) {
      return _ignoringCase(several.runes.first)..add(.other);
    }
    final result = NextMask.of(CaseFolding.equalTo(codePoint));
    if (CaseFolding.startsSeveral.contains(CaseFolding.fold(codePoint))) {
      result.add(.other);
    }
    return result;
  }
}

/// The set of what must stand next so that [node] matches, if that alone
/// decides, and whether the end of the text does it too. Null if there is more to
/// it.
({CharSet set, bool atEnd})? nextSetOf(Node node) {
  switch (node) {
    case SetNode(:final set):
      return (set: set, atEnd: false);
    case AssertionNode(assertion: .lineEnd):
      return (set: CharSet.single(0x0a), atEnd: true);
    case TextNode():
      final set = singleSetOf(node);
      return set == null ? null : (set: set, atEnd: false);
    case AlternationNode(:final nodes):
      var set = CharSet.empty;
      var atEnd = false;
      for (final node in nodes) {
        final next = nextSetOf(node);
        if (next == null) return null;
        set |= next.set;
        atEnd |= next.atEnd;
      }
      return (set: set, atEnd: atEnd);
    case _:
      return null;
  }
}

/// The set of which [node] matches one code point. Null if it does something
/// else.
CharSet? singleSetOf(Node node) {
  switch (node) {
    case SetNode(:final set):
      return set;
    case TextNode(codePoints: [final single], :final ignoreCase):
      if (!ignoreCase) return CharSet.single(single);
      return CaseFolding.foldToSeveral(single) == null
          ? CaseFolding.equalTo(single)
          : null;
    case AtomicNode(:final body):
      return singleSetOf(body);
    case AlternationNode(:final nodes):
      var all = CharSet.empty;
      for (final node in nodes) {
        final set = singleSetOf(node);
        if (set == null) return null;
        all |= set;
      }
      return all;
    case _:
      return null;
  }
}
