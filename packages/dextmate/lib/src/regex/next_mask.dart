import 'dart:typed_data';

import 'case_folding.dart';
import 'char_set.dart';
import 'node.dart';

/// What can stand at a position: one of the 128 characters of ASCII, any other
/// one, or the end of the text.
extension type const NextKind(int value) {
  /// What [codePoint] is.
  factory of(int codePoint) => codePoint < 128 ? NextKind(codePoint) : other;

  static const other = NextKind(128);
  static const end = NextKind(129);

  static const count = 130;
}

/// A set of [NextKind]s.
class NextMask._(final Uint32List _bits) {
  new none() : this._(Uint32List(_words));

  factory all() {
    final result = NextMask.none();
    for (var kind = 0; kind < NextKind.count; kind++) {
      result.add(NextKind(kind));
    }
    return result;
  }

  factory of(CharSet set) {
    final result = NextMask.none();
    if (set.single case final codePoint?) {
      return result..add(NextKind.of(codePoint));
    }
    for (final (first, last) in set.ranges) {
      // The ranges behind have nothing new.
      if (result.has(NextKind.other.value)) break;
      final to = NextKind.of(last).value;
      for (var kind = NextKind.of(first).value; kind <= to; kind++) {
        result.add(NextKind(kind));
      }
    }
    return result;
  }

  /// Those that have not 0 in [bytes], as [toBytes] gives them.
  factory ofBytes(Uint8List bytes) {
    final result = NextMask.none();
    for (var kind = 0; kind < NextKind.count; kind++) {
      if (bytes[kind] != 0) result.add(NextKind(kind));
    }
    return result;
  }

  /// That of one [codePoint]. All who ask for it get the same one, so that nobody
  /// may add something to it.
  factory ofOne(int codePoint) => _ofKind[NextKind.of(codePoint).value];

  static final _ofKind = List.generate(
    NextKind.count,
    (kind) => NextMask.none()..add(NextKind(kind)),
  );

  static const _words = 5;

  void add(NextKind kind) => _bits[kind.value >> 5] |= 1 << (kind.value & 31);

  /// Adds what a UTF-16 [unit] of a text is.
  void addUnit(int unit) => add(NextKind.of(unit));

  /// Equal for masks that have the same.
  Object get key => (_bits[0], _bits[1], _bits[2], _bits[3], _bits[4]);

  bool has(int kind) => _bits[kind >> 5] >> (kind & 31) & 1 != 0;

  /// Calls [run] for each kind that this has.
  void forEach(void Function(int kind) run) {
    for (var i = 0; i < _words; i++) {
      var bits = _bits[i];
      while (bits != 0) {
        final lowest = bits & -bits;
        run(i * 32 + lowest.bitLength - 1);
        bits ^= lowest;
      }
    }
  }

  NextMask operator |(NextMask other) {
    final result = Uint32List(_words);
    for (var i = 0; i < _words; i++) {
      result[i] = _bits[i] | other._bits[i];
    }
    return NextMask._(result);
  }

  NextMask operator &(NextMask other) {
    final result = Uint32List(_words);
    for (var i = 0; i < _words; i++) {
      result[i] = _bits[i] & other._bits[i];
    }
    return NextMask._(result);
  }

  NextMask without(NextMask other) {
    final result = Uint32List(_words);
    for (var i = 0; i < _words; i++) {
      result[i] = _bits[i] & ~other._bits[i];
    }
    return NextMask._(result);
  }

  /// Whether the two have something in common.
  bool meets(NextMask other) {
    for (var i = 0; i < _words; i++) {
      if (_bits[i] & other._bits[i] != 0) return true;
    }
    return false;
  }

  bool get isEmpty => _bits.every((bits) => bits == 0);

  /// One byte for each [NextKind], 1 for those of the mask.
  Uint8List toBytes() {
    final result = Uint8List(NextKind.count);
    forEach((kind) => result[kind] = 1);
    return result;
  }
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
/// The answer may hold too much, never too little.
class NextFinder({
  /// Whether something can hide what stands next, see [hasLimits].
  final bool _hasLimits = false,

  /// With that, the answer is about the first character at or behind the place
  /// that is none of these: `(` for `\w+\(` and the characters of words.
  final NextMask? _skipped,
}) {
  static final _all = NextMask.all();
  static final _none = NextMask.none();
  static final _anything = NextOf(_all, _all);

  final Map<Node, NextOf> _found = Map.identity();
  final Set<GroupNode> _open = {};

  /// What can stand where [node] begins, if [after] can stand behind it.
  NextMask before(Node node, NextMask after) {
    final NextOf(:taken, :passed) = of(node);
    return taken | (passed & after);
  }

  NextOf of(Node node) => _found[node] ??= _find(node);

  NextOf _find(Node node) {
    switch (node) {
      case TextNode(codePoints: []):
        return NextOf(_none, _all);
      case TextNode(:final codePoints, :final ignoreCase):
        var taken = _none;
        for (final codePoint in codePoints) {
          final next = _ofOne(
            ignoreCase ? ignoringCase(codePoint) : NextMask.ofOne(codePoint),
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
      case GroupNode(:final body):
        // A group that begins with itself is not valid.
        if (!_open.add(node)) return _anything;
        final next = of(body);
        _open.remove(node);
        return next;
      case CallNode(:final target):
        return of(target);
      case AtomicNode(:final body):
        return of(body);
      case LookNode(isBehind: false, :final body, :final isNegative):
        if (!isNegative) {
          final next = of(body);
          return NextOf(_none, next.taken | next.passed);
        }
        return NextOf(
          _none,
          _hasLimits || _skipped != null ? _all : _without(body),
        );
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

  /// With what a text can begin that is equal to [codePoint] without the case.
  /// Nobody may add something to it, see [NextMask.ofOne].
  static NextMask ignoringCase(int codePoint) =>
      codePoint < _ignoringCase.length
      ? _ignoringCase[codePoint]
      : _findIgnoringCase(codePoint);

  /// Those of ASCII.
  static final _ignoringCase = List.generate(
    NextKind.other.value,
    _findIgnoringCase,
  );

  static NextMask _findIgnoringCase(int codePoint) {
    final several = CaseFolding.foldToSeveral(codePoint);
    if (several != null) {
      return _findIgnoringCase(several.runes.first)..add(.other);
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

/// Whether something in [node] can hide what stands next. A look-behind does it
/// too, but only a group that it calls can look ahead there.
bool hasLimits(Node node) =>
    node is AbsentNode ||
    node is AbsentLimitNode ||
    node is LookNode && node.isBehind && _hasCall(node) ||
    childrenOf(node).any(hasLimits);

bool _hasCall(Node node) => node is CallNode || childrenOf(node).any(_hasCall);
