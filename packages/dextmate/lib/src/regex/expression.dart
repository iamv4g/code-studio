import 'char_set.dart';
import 'compiler.dart';
import 'next_mask.dart';
import 'node.dart';
import 'oniguruma_reader.dart';
import 'program.dart';

/// What is before a position, as far as it says which expressions can match
/// there.
enum Place {
  /// The start of the text, or behind a line break.
  lineStart,

  /// Between two characters of a word in ASCII.
  inWord,

  /// Anywhere else.
  elsewhere,
}

/// The letters, the digits and `_` of ASCII.
final kWordMask = NextMask.of(_kWord);

final _kWord = CharSet([
  (0x30, 0x39),
  (0x41, 0x5a),
  (0x5f, 0x5f),
  (0x61, 0x7a),
]);

/// The space and the tab.
final kBlankMask = NextMask.of(CharSet([(0x09, 0x09), (0x20, 0x20)]));

/// What a [Scanner] and a machine have to know of an expression. An [Expression] asks
/// for each only once.
abstract interface class IExpressionFacts {
  /// With what a match can begin.
  NextMask get first;

  /// What can stand behind the word that a match begins in, if it does.
  NextMask get behindWord;

  /// What can stand behind the blanks that a match begins with, if it does.
  NextMask get behindBlanks;

  /// Sets of characters. A text without any one of a set has no match.
  List<NextMask> get needed;

  /// Whether where a match is behind the start of the search can depend on where
  /// that start is.
  bool get looksBackAtStart;

  /// Whether a match can begin at a [place], which is where the search begins if
  /// [isStart]. It may say so wrongly.
  bool canMatchAt(Place place, {required bool isStart});

  Program makeProgram();
}

/// An expression of a grammar, and what a scanner has to know to try it only
/// where it can match.
///
/// Its program is made when it is tried for the first time. Most expressions of
/// a grammar never are, and it takes more time than all the rest.
class Expression.of(final IExpressionFacts _facts) {
  /// Throws a [FormatException] if [source] is not valid.
  new(String source) : this.of(_ReadFacts(readOniguruma(source)));

  late final Program program = _facts.makeProgram();
  late final NextMask first = _facts.first;
  late final NextMask behindWord = _facts.behindWord;
  late final NextMask behindBlanks = _facts.behindBlanks;
  late final List<NextMask> needed = _facts.needed;
  late final bool looksBackAtStart = _facts.looksBackAtStart;

  bool canMatchAt(Place place, {required bool isStart}) =>
      _facts.canMatchAt(place, isStart: isStart);

  int _line = -1;
  bool _isPossible = true;

  /// Whether a text with the characters [present] can have a match. It works that
  /// out once for each number of a [line].
  bool isPossibleIn(int line, NextMask present) {
    if (line == _line) return _isPossible;
    _line = line;
    return _isPossible = needed.every(present.meets);
  }
}

/// Finds all out from the [_tree] of an expression.
class _ReadFacts(final RegexTree _tree) implements IExpressionFacts {
  late final bool _hasLimits = hasLimits(_tree.root);

  @override
  Program makeProgram() => compile(_tree);

  @override
  NextMask get first => _behind(null);

  @override
  NextMask get behindWord => _behind(kWordMask);

  @override
  NextMask get behindBlanks => _behind(kBlankMask);

  NextMask _behind(NextMask? skipped) => NextFinder(
    hasLimits: _hasLimits,
    skipped: skipped,
  ).before(_tree.root, NextMask.all());

  @override
  List<NextMask> get needed => _rarest(_neededBy(_tree.root));

  @override
  bool get looksBackAtStart => _looksBackAtStart(_tree.root, false);

  @override
  bool canMatchAt(Place place, {required bool isStart}) =>
      (isStart || !_tree.isTriedOncePerLine || place == .lineStart) &&
      _canBegin(_tree.root, place, isStart, {});
}

/// What is [known] of groups is not worked out again. A group within itself can
/// begin.
bool _canBegin(Node node, Place place, bool isStart, Map<int, bool> known) {
  bool canBegin(Node node) => _canBegin(node, place, isStart, known);
  return switch (node) {
    // What stands behind something that takes a character is elsewhere.
    SequenceNode(:final nodes) => () {
      for (final node in nodes) {
        if (!canBegin(node)) return false;
        if (!_isEmptyAlways(node)) return true;
      }
      return true;
    }(),
    AlternationNode(:final nodes) => nodes.any(canBegin),
    RepeatNode(:final body, :final min) => min == 0 || canBegin(body),
    AtomicNode(:final body) => canBegin(body),
    GroupNode(:final index, :final body) ||
    CallNode(target: GroupNode(:final index, :final body)) =>
      known[index] ??
          () {
            known[index] = true;
            return known[index] = canBegin(body);
          }(),
    LookNode(isBehind: false, isNegative: false, :final body) => canBegin(body),
    LookNode(isBehind: true, :final body, :final isNegative) => switch ((
      singleSetOf(body),
      place,
    )) {
      (null, _) || (_, .elsewhere) => true,
      (final set?, .lineStart) => isNegative || set.contains(0x0a),
      (final set?, .inWord) =>
        isNegative ? !(_kWord & ~set).isEmpty : !(_kWord & set).isEmpty,
    },
    AssertionNode(:final assertion) => switch (assertion) {
      .lineStart || .textStart => place == .lineStart,
      .searchStart => isStart,
      .wordBoundary || .asciiWordBoundary => place != .inWord,
      _ => true,
    },
    _ => true,
  };
}

/// Whether [node] never takes a character. It may say no wrongly.
bool _isEmptyAlways(Node node) => switch (node) {
  TextNode(:final codePoints) => codePoints.isEmpty,
  AssertionNode() ||
  LookNode() ||
  KeepNode() ||
  // Such a group is there to be called.
  RepeatNode(max: 0) => true,
  SequenceNode(:final nodes) ||
  AlternationNode(:final nodes) => nodes.every(_isEmptyAlways),
  GroupNode(:final body) || AtomicNode(:final body) => _isEmptyAlways(body),
  _ => false,
};

/// Whether something in [node] looks for the start of the search behind it.
bool _looksBackAtStart(Node node, bool isBehind) {
  bool looksBack(Node node) => _looksBackAtStart(node, isBehind);
  return switch (node) {
    AssertionNode(assertion: .searchStart) => isBehind,
    SequenceNode(:final nodes) ||
    AlternationNode(:final nodes) => nodes.any(looksBack),
    RepeatNode(:final body) ||
    AtomicNode(:final body) ||
    GroupNode(:final body) => looksBack(body),
    LookNode(:final body, isBehind: final isLookBehind) => _looksBackAtStart(
      body,
      isBehind || isLookBehind,
    ),
    ConditionNode(:final condition, :final then, :final otherwise) =>
      looksBack(condition) || looksBack(then) || looksBack(otherwise),
    // What is absent is looked for from each place on.
    AbsentNode() || AbsentLimitNode() => true,
    // The group stands in the tree too, but a look behind may call it.
    CallNode() => isBehind,
    _ => false,
  };
}

/// The sets of which each match of [node] has a character.
List<NextMask> _neededBy(Node node) {
  switch (node) {
    case SetNode(:final set):
      return [NextMask.of(set)];
    case TextNode(:final codePoints, ignoreCase: false):
      return [for (final codePoint in codePoints) .ofOne(codePoint)];
    case TextNode(:final codePoints):
      return [
        for (final codePoint in codePoints)
          // One character of the text can stand for several of these.
          NextFinder.ignoringCase(codePoint) | _other,
      ];
    case SequenceNode(:final nodes):
      return [for (final node in nodes) ..._neededBy(node)];
    case RepeatNode(:final body, min: > 0) ||
        GroupNode(:final body) ||
        AtomicNode(:final body) ||
        LookNode(:final body, isNegative: false):
      return _neededBy(body);
    case AlternationNode(:final nodes):
      var any = NextMask.none();
      for (final node in nodes) {
        final needed = _neededBy(node);
        if (needed.isEmpty) return const [];
        any |= _lightest(needed);
      }
      return [any];
    case _:
      return const [];
  }
}

final _other = NextMask.none()..add(.other);

/// The first one of [masks] that a line has most seldom.
NextMask _lightest(List<NextMask> masks) {
  var result = masks.first;
  var least = _weightOf(result);
  for (final mask in masks) {
    final weight = _weightOf(mask);
    if (weight >= least) continue;
    (result, least) = (mask, weight);
  }
  return result;
}

/// How likely a line has something of [mask].
int _weightOf(NextMask mask) {
  var result = 0;
  mask.forEach((kind) => result += _kWeights[kind]);
  return result;
}

final _kWeights = List.generate(
  NextKind.count,
  (kind) => switch (kind) {
    // A line of a grammar ends with a line break.
    0x20 || 0x0a => 1000,
    128 => 20,
    _ when kWordMask.has(kind) => 4,
    _ => 3,
  },
);

/// The few of [masks] that a line has most seldom.
List<NextMask> _rarest(List<NextMask> masks) {
  final weights = <Object, (int, NextMask)>{
    for (final mask in masks) mask.key: (_weightOf(mask), mask),
  }.values.where((entry) => entry.$1 <= 120).toList();
  weights.sort((a, b) => a.$1 - b.$1);
  return [for (final (_, mask) in weights.take(3)) mask];
}
