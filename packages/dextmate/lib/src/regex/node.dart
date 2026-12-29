import 'char_set.dart';

/// A part of a regular expression.
///
/// The tree does not know in which syntax the expression was written: what a
/// reader of a syntax can express here, the matcher can run.
sealed class const Node();

/// Matches [codePoints] one after the other. Empty, it matches everywhere.
class const TextNode(
  final List<int> codePoints, {
  final bool ignoreCase = false,
}) extends Node;

/// Matches one code point of [set].
class const SetNode(final CharSet set) extends Node;

/// Matches [nodes] one after the other.
class const SequenceNode(final List<Node> nodes) extends Node;

/// Matches the first of [nodes] with which the rest matches too.
class const AlternationNode(final List<Node> nodes) extends Node;

/// Matches [body] from [min] to [max] times, or without an end if [max] is null.
class const RepeatNode(
  final Node body, {
  required final int min,
  required final int? max,
  final bool isLazy = false,
}) extends Node;

/// Remembers what [body] matches as the group with [index].
class GroupNode(final int index, final Node body) extends Node {
  /// Whether a [CallNode] runs this group from another place.
  bool isCalled = false;
}

/// Matches [body], and does not try another way through it later.
class const AtomicNode(final Node body) extends Node;

/// Checks that [body] matches after the position, or before it with [isBehind],
/// without moving on. With [isNegative], checks that it does not.
class const LookNode(
  final Node body, {
  required final bool isBehind,
  required final bool isNegative,
}) extends Node;

/// Checks the position.
class const AssertionNode(final Assertion assertion) extends Node;

enum Assertion {
  /// The start of the text, or after a line break that does not end the text.
  lineStart,

  /// The end of the text or before a line break.
  lineEnd,
  textStart,
  textEnd,

  /// The end of the text, or before a line break that ends the text.
  textEndOrLastLineBreak,

  /// Where the search began.
  searchStart,
  wordBoundary,
  noWordBoundary,
  asciiWordBoundary,
  noAsciiWordBoundary,
}

/// Matches what the last of [groups] that has matched did match.
class const BackreferenceNode(
  final List<int> groups, {
  final bool ignoreCase = false,

  /// Whether it stands before the end of a group that it names.
  final bool isWithin = false,

  /// The groups that it names and stands in, whose matches it does not know.
  final List<int> around = const [],
}) extends Node;

/// Runs the group [target] here.
class CallNode extends Node {
  late final GroupNode target;
}

/// Checks that one of [groups] has matched.
class const GroupCheckNode(
  final List<int> groups, {

  /// The groups that it names and stands in, whose matches it does not know.
  final List<int> around = const [],
}) extends Node;

/// Matches [then] after [condition] if that matches, and [otherwise] if not.
class const ConditionNode(
  final Node condition,
  final Node then,
  final Node otherwise,
) extends Node;

/// Matches [body], or as much as possible if it is null, but nothing in which
/// [absent] matches somewhere.
class const AbsentNode(final Node absent, final Node? body) extends Node;

/// Lets nothing that follows go beyond where [absent] matches first. If it is
/// null, takes that back.
class const AbsentLimitNode(final Node? absent) extends Node;

/// Lets the match begin here.
class const KeepNode() extends Node;

/// An expression as a reader returns it.
class const RegexTree({
  required final Node root,

  /// Whether to try the expression only where the search begins and behind line
  /// breaks.
  final bool isTriedOncePerLine = false,

  /// All groups, with the whole expression as the first.
  required final List<GroupNode> groups,

  /// The groups with a name. Several can have the same.
  required final Map<String, List<int>> names,
});

/// The nodes that [node] is made of, without the group that a call runs.
Iterable<Node> childrenOf(Node node) => switch (node) {
  SequenceNode(:final nodes) || AlternationNode(:final nodes) => nodes,
  RepeatNode(:final body) ||
  GroupNode(:final body) ||
  AtomicNode(:final body) ||
  LookNode(:final body) => [body],
  ConditionNode(:final condition, :final then, :final otherwise) => [
    condition,
    then,
    otherwise,
  ],
  AbsentNode(:final absent, :final body) => [absent, ?body],
  AbsentLimitNode(:final absent) => [?absent],
  TextNode() ||
  SetNode() ||
  AssertionNode() ||
  BackreferenceNode() ||
  CallNode() ||
  GroupCheckNode() ||
  KeepNode() => const [],
};
