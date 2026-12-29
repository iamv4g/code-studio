import 'dart:math' as math;
import 'dart:typed_data';

import 'case_folding.dart';
import 'char_set.dart';
import 'next_mask.dart';
import 'node.dart';
import 'program.dart';
import 'unicode.dart';
import 'width.dart';

/// Turns [tree] into a program for a `Machine`.
Program compile(RegexTree tree) => _Compiler(tree).compile();

/// The most instructions that repeats write out instead of counting.
const _kMaxCopied = 60;

/// Stands for the most of a repeat that has no limit.
const _kNoMax = -1;

/// Stands for an operand that is not known yet, until it is landed.
const _kOpen = 0;

class _Compiler(final RegexTree _tree) {
  final _code = <int>[Op.fail];
  late final _next = NextFinder(hasLimits: _hasLimits(_tree.root));
  late final _widths = WidthFinder(_tree.groups);

  /// The width where text has one code point for each of the pattern, as in a
  /// look-behind.
  late final _exactWidths = WidthFinder(_tree.groups, foldsSeveral: false);

  final _sets = <CharTable>[];
  final _setIndex = <CharSet, int>{};
  final _masks = BytesBuilder();
  final _maskOffset = <Object, int>{};

  late int _registerCount = SystemRegister.groups + _tree.groups.length * 2;

  /// Where the groups begin that calls run, and which places wait for it.
  final _entries = <int, int>{};
  final _waiting = <(int, int)>[];

  /// Whether the code is one that a call runs, and how many copies of called
  /// groups are around it.
  bool _isWithinCall = false;
  int _copies = 0;

  /// Whether a text matches one code point for each of its own. In a look-behind
  /// Oniguruma does not take `ß` for `ss`.
  bool _isExact = false;

  Program compile() {
    final whole = _tree.groups.first;
    final all = NextMask.all();
    // The machine keeps the start and the end of the whole expression itself.
    if (whole.isCalled) {
      _call(whole, all);
    } else {
      _emit(whole.body, all);
    }
    _code.add(Op.accept);
    for (final group in _tree.groups) {
      if (!group.isCalled || _isCopied(group)) continue;
      _isWithinCall = true;
      _entries[group.index] = _code.length;
      if (group.index == 0) {
        _emit(group.body, all);
      } else {
        _emitGroup(group, all);
      }
      _code.add(Op.ret);
    }
    for (final (at, group) in _waiting) {
      _code[at] = _entries[group]!;
    }
    return Program(
      code: Int32List.fromList(_code),
      groupCount: _tree.groups.length,
      registerCount: _registerCount,
      sets: _sets,
      masks: _masks.toBytes(),
      first: _next.before(whole, all).toBytes(),
      isTriedOncePerLine: _tree.isTriedOncePerLine,
    );
  }

  // -------------------------------------------------------------------- Parts

  /// Whether something in [node] can hide what stands next. A look-behind does it
  /// too, but only a group that it calls can look ahead there.
  static bool _hasLimits(Node node) =>
      node is AbsentNode ||
      node is AbsentLimitNode ||
      node is LookNode && node.isBehind && _hasCall(node) ||
      childrenOf(node).any(_hasLimits);

  static bool _hasCall(Node node) =>
      node is CallNode || childrenOf(node).any(_hasCall);

  int _register([int count = 1]) {
    final result = _registerCount;
    _registerCount += count;
    return result;
  }

  int _set(CharSet set) => _setIndex[set] ??= () {
    _sets.add(set.table);
    return _sets.length - 1;
  }();

  int _mask(NextMask mask) => _maskOffset[mask.key] ??= _bytes(mask.toBytes());

  int _bytes(Uint8List bytes) {
    final offset = _masks.length;
    _masks.add(bytes);
    return offset;
  }

  /// Adds an instruction and returns where its first operand is.
  int _add(int op, [List<int> operands = const []]) {
    _code.add(op);
    final result = _code.length;
    _code.addAll(operands);
    return result;
  }

  /// Lets the operand at [at] name the next instruction.
  void _land(int at) => _code[at] = _code.length;

  // -------------------------------------------------------------------- Nodes

  /// Writes the code for [node], behind which [after] can stand.
  void _emit(Node node, NextMask after) {
    switch (node) {
      case TextNode(:final codePoints, :final ignoreCase):
        ignoreCase ? _textIgnoringCase(codePoints) : _text(codePoints);
      case SetNode(:final set):
        _oneOf(set);
      case SequenceNode(:final nodes):
        final behind = List.filled(nodes.length, after);
        for (var i = nodes.length - 2; i >= 0; i--) {
          behind[i] = _next.before(nodes[i + 1], behind[i + 1]);
        }
        for (final (i, node) in nodes.indexed) {
          _emit(node, behind[i]);
        }
      case AlternationNode():
        _alternation(node, after);
      case RepeatNode():
        _repeat(node, after);
      case GroupNode(isCalled: true):
        _call(node, after);
      case GroupNode():
        _emitGroup(node, after);
      case CallNode(:final target):
        _call(target, after);
      case AtomicNode(:final body):
        _atomic(body, after);
      case LookNode() || AssertionNode() || GroupCheckNode():
        if (_isCondition(node)) {
          _condition(node, isWanted: true);
        } else if (node case LookNode(isBehind: false)) {
          _lookAhead(node);
        } else {
          _lookBehind(node as LookNode);
        }
      case BackreferenceNode(:final groups, :final ignoreCase):
        _add(Op.backreference, [ignoreCase ? 1 : 0, groups.length, ...groups]);
      case ConditionNode():
        _choice(node, after);
      case AbsentNode(:final absent, :final body):
        final register = _register();
        _add(Op.limitSave, [register]);
        _limit(absent);
        _emit(
          body ?? RepeatNode(SetNode(CharSet.any), min: 0, max: null),
          NextMask.all(),
        );
        _add(Op.limitRestore, [register]);
      case AbsentLimitNode(:final absent?):
        _limit(absent);
      case AbsentLimitNode():
        _add(Op.limitRestore, [-1]);
      case KeepNode():
        _add(Op.keep);
    }
  }

  void _text(List<int> codePoints) {
    if (codePoints.any((codePoint) => codePoint & 0xfffff800 == 0xd800)) {
      // Half of a pair in the text is not one of these.
      for (final codePoint in codePoints) {
        _add(Op.set, [_set(CharSet.single(codePoint))]);
      }
      return;
    }
    final units = String.fromCharCodes(codePoints).codeUnits;
    switch (units) {
      case []:
        break;
      case [final unit]:
        _add(Op.char, [unit]);
      case _:
        _add(Op.text, [units.length, ...units]);
    }
  }

  void _textIgnoringCase(List<int> codePoints) {
    if (_isExact) {
      for (final codePoint in codePoints) {
        _oneOf(CaseFolding.equalTo(codePoint));
      }
      return;
    }
    bool hasCase(int c) =>
        CaseFolding.foldToSeveral(c) != null ||
        CaseFolding.equalTo(c).single == null;
    if (!codePoints.any(hasCase)) return _text(codePoints);
    final folded = [
      for (final c in codePoints)
        ...(CaseFolding.foldToSeveral(c)?.runes ?? [CaseFolding.fold(c)]),
    ];
    _add(Op.textIgnoringCase, [folded.length, ...folded]);
  }

  void _oneOf(CharSet set) {
    if (set.single case final c?) {
      _text([c]);
    } else if (set.isEmpty) {
      _add(Op.fail);
    } else {
      _add(Op.set, [_set(set)]);
    }
  }

  void _alternation(AlternationNode node, NextMask after) {
    if (singleSetOf(node) case final set?) return _oneOf(set);
    if (_isCondition(node)) return _condition(node, isWanted: true);
    final nodes = _joinConditions(node.nodes);
    final masks = [for (final node in nodes) _next.before(node, after)];
    final ends = <int>[];
    if (nodes.length == 2) {
      final fork = _add(Op.forkByNext, [
        ...[_kOpen, _kOpen],
        ...masks.map(_mask),
      ]);
      _land(fork);
      _emit(nodes[0], after);
      ends.add(_add(Op.jump, [_kOpen]));
      _land(fork + 1);
      _emit(nodes[1], after);
      ends.forEach(_land);
      return;
    }
    // For what stands next, the nodes that can match, as a chain of the first
    // one and the chain of the rest. Equal chains are one. The first is empty.
    final chains = <({int node, int rest})>[(node: -1, rest: -1)];
    final chainOf = <int, int>{};
    // The first target is for the empty chain.
    final targetOf = <int, int>{0: 0};
    final table = Uint8List(NextKind.count);
    final chainFor = List.filled(NextKind.count, 0);
    for (var i = nodes.length - 1; i >= 0; i--) {
      masks[i].forEach((kind) {
        final rest = chainFor[kind];
        chainFor[kind] = chainOf[rest * nodes.length + i] ??= () {
          chains.add((node: i, rest: rest));
          return chains.length - 1;
        }();
      });
    }
    for (final (kind, chain) in chainFor.indexed) {
      table[kind] = targetOf[chain] ??= targetOf.length;
    }
    final dispatch = _add(Op.dispatch, [
      _bytes(table),
      for (final _ in targetOf.keys) _kOpen,
    ]);
    final entries = <int>[];
    for (final (index, node) in nodes.indexed) {
      entries.add(_code.length);
      _emit(node, after);
      if (index < nodes.length - 1) ends.add(_add(Op.jump, [_kOpen]));
    }
    // The code that tries a chain stands behind, and the last node goes around
    // it.
    if (targetOf.keys.any((chain) => chains[chain].rest > 0)) {
      ends.add(_add(Op.jump, [_kOpen]));
    }
    // The rest of a chain is always before it. The program begins with the
    // instruction that fails, which is the place of the empty one.
    final places = [0];
    for (final (:node, :rest) in chains.skip(1)) {
      places.add(
        rest == 0
            ? entries[node]
            : _add(Op.fork, [entries[node], places[rest]]) - 1,
      );
    }
    targetOf.forEach((chain, target) {
      _code[dispatch + 1 + target] = places[chain];
    });
    ends.forEach(_land);
  }

  /// Makes one of each few conditions that follow each other in an alternation:
  /// when one is true, the others lead to nothing else.
  List<Node> _joinConditions(List<Node> nodes) {
    final result = <Node>[];
    var open = <Node>[];
    void close() {
      if (open.isEmpty) return;
      result.add(open.length == 1 ? open.single : AlternationNode(open));
      open = [];
    }

    for (final node in nodes) {
      if (_isCondition(node)) {
        open.add(node);
      } else {
        close();
        result.add(node);
      }
    }
    close();
    return result;
  }

  void _call(GroupNode group, NextMask after) {
    if (!_isCopied(group)) {
      _waiting.add((_add(Op.call, [_kOpen]), group.index));
      return;
    }
    // The copy counts as a call, too.
    _copies++;
    if (_isWithinCall) _add(Op.checkCalls, [_copies]);
    group.index == 0 ? _emit(group.body, after) : _emitGroup(group, after);
    _copies--;
  }

  /// Whether calls of [group] are copies of its code. That is so for a small one
  /// that no call leads back to.
  bool _isCopied(GroupNode group) => _copiedSize(group) != null;

  final _copiedSizes = <int, int?>{};

  int? _copiedSize(GroupNode group) {
    if (_copiedSizes.containsKey(group.index)) {
      return _copiedSizes[group.index];
    }
    // As long as it is being looked at, a call of it leads back.
    _copiedSizes[group.index] = null;
    final size = _callsBack(group.body) ? null : _sizeOf(group.body);
    return _copiedSizes[group.index] = size != null && size <= _kMaxCopied
        ? size
        : null;
  }

  /// Whether [node] calls a group whose calls are no copies. That may be one that
  /// is being looked at.
  bool _callsBack(Node node) => switch (node) {
    CallNode(:final target) => !_isCopied(target),
    _ => childrenOf(node).any(_callsBack),
  };

  void _emitGroup(GroupNode group, NextMask after) {
    final start = SystemRegister.groups + group.index * 2;
    if (!_usesItself(group)) {
      _add(Op.save, [start]);
      _emit(group.body, after);
      _add(Op.save, [start + 1]);
    } else {
      // Until its end, the group is what it was before.
      final register = _register();
      _add(Op.save, [register]);
      _emit(group.body, after);
      _add(Op.closeGroup, [start, register]);
    }
  }

  /// The groups that something refers to.
  late final Set<int> _referenced = () {
    final result = <int>{};
    void add(Node node) {
      if (node
          case BackreferenceNode(:final groups, :final around) ||
              GroupCheckNode(:final groups, :final around)) {
        result
          ..addAll(groups)
          ..addAll(around);
      }
      childrenOf(node).forEach(add);
    }

    add(_tree.root);
    return result;
  }();

  /// Whether [group] may be referred to while it runs, or run within itself.
  bool _usesItself(GroupNode group) =>
      (_hasCalls || _referenced.contains(group.index)) &&
      _usesGroup(group.body, group.index);

  late final bool _hasCalls = _tree.groups.any((group) => group.isCalled);

  bool _usesGroup(Node node, int group) => switch (node) {
    BackreferenceNode(:final groups) ||
    GroupCheckNode(:final groups) => groups.contains(group),
    CallNode(:final target) =>
      !_isCopied(target) || _usesGroup(target.body, group),
    _ => childrenOf(node).any((child) => _usesGroup(child, group)),
  };

  // ------------------------------------------------------------------ Repeats

  void _repeat(RepeatNode node, NextMask after) {
    final RepeatNode(:body, :min, :max, :isLazy) = node;
    if (max == 0) return;
    if (singleSetOf(body) case final set?) {
      if (!isLazy) return _run(set, min, max, after);
      if (max == null) {
        final behind = _mask(after);
        final index = _set(set);
        _add(Op.runLazy, [index, min, behind]);
        _add(Op.runLazyMore, [index, behind]);
        return;
      }
    }
    final inside = _next.before(body, NextMask.all());
    final size = _sizeOf(body);
    final canBeEmpty = _widths.of(body).min == 0;
    if (max == null &&
        (min <= 1 || (size * min <= _kMaxCopied && !canBeEmpty))) {
      final again = inside | after;
      // A single round that has to be is one of the loop, which begins in it.
      final isInLoop = min == 1;
      for (var i = 0; !isInLoop && i < min; i++) {
        _emit(body, again);
      }
      final head = isInLoop ? null : _fork(inside, after, isLazy: isLazy);
      final start = _code.length;
      final exits = _loopBody(body, again, canBeEmpty: canBeEmpty);
      // The test for the next round stands at the end, which saves a jump.
      final tail = _fork(inside, after, isLazy: isLazy);
      _code[tail.inside] = start;
      _land(tail.after);
      if (head != null) _land(head.after);
      exits.forEach(_land);
    } else if (max == 1 ||
        (max != null && size * max <= _kMaxCopied && !canBeEmpty)) {
      final again = inside | after;
      for (var i = 0; i < min; i++) {
        _emit(body, again);
      }
      final exits = [
        for (var i = min; i < max!; i++)
          () {
            final fork = _fork(inside, after, isLazy: isLazy);
            _emit(body, again);
            return fork.after;
          }(),
      ];
      exits.forEach(_land);
    } else {
      final register = _register();
      _add(Op.countStart, [register]);
      final start = _code.length;
      final loop = _add(Op.countLoop, [
        ...[register, min, max ?? _kNoMax, _kOpen, _bit(isLazy)],
      ]);
      _add(Op.countMore, [register]);
      final exits = _loopBody(body, NextMask.all(), canBeEmpty: canBeEmpty);
      _add(Op.jump, [start]);
      _land(loop + 3);
      exits.forEach(_land);
    }
  }

  /// Writes a choice between what follows and what stands behind a repeat.
  /// Returns the operands for both, of which the first is right already.
  ({int inside, int after}) _fork(
    NextMask inside,
    NextMask after, {
    required bool isLazy,
  }) {
    final first = isLazy ? after : inside;
    final second = isLazy ? inside : after;
    final at = _add(Op.forkByNext, [
      ...[_kOpen, _kOpen, _mask(first), _mask(second)],
    ]);
    final (:into, :out) = isLazy
        ? (into: at + 1, out: at)
        : (into: at, out: at + 1);
    _land(into);
    return (inside: into, after: out);
  }

  /// Writes the body of a loop. A body that has matched nothing leaves the loop,
  /// at the operands that are returned.
  List<int> _loopBody(Node body, NextMask after, {required bool canBeEmpty}) {
    if (!canBeEmpty) {
      _emit(body, after);
      return const [];
    }
    final watched = [
      for (final group in _groupsIn(body))
        if (_referenced.contains(group) &&
            _isWatched(_tree.groups.first, group, body, isWithin: false))
          group,
    ];
    final register = _register(1 + watched.length * 2);
    _add(Op.emptyStart, [register, watched.length, ...watched]);
    _emit(body, after);
    final exit = _add(Op.emptyEnd, [
      ...[register, _kOpen, watched.length, ...watched],
    ]);
    return [exit + 1];
  }

  Iterable<int> _groupsIn(Node node) sync* {
    if (node case GroupNode(:final index)) yield index;
    for (final child in childrenOf(node)) {
      yield* _groupsIn(child);
    }
  }

  /// Whether a reference in [node] makes a loop with [body] go on when a round
  /// has matched nothing but changed [group]. One within the body does not, but
  /// Oniguruma knows only of the first of several nodes that it is within, and
  /// has another one first in an absent function.
  bool _isWatched(Node node, int group, Node body, {required bool isWithin}) {
    isWithin = isWithin || identical(node, body);
    if (node
        case BackreferenceNode(:final groups, :final around) ||
            GroupCheckNode(:final groups, :final around)) {
      return !isWithin && (groups.contains(group) || around.contains(group));
    }
    final isFirstWithin =
        isWithin && node is! AbsentNode && node is! AbsentLimitNode;
    final isSeveral = node is SequenceNode || node is AlternationNode;
    return childrenOf(node).indexed.any(
      (child) => _isWatched(
        child.$2,
        group,
        body,
        isWithin: isFirstWithin && (child.$1 == 0 || !isSeveral),
      ),
    );
  }

  void _run(CharSet set, int min, int? max, NextMask after) {
    // Where nothing in the set can stand behind it, giving back is no use.
    if ((NextMask.of(set) & after).isEmpty) {
      _add(Op.runPossessive, [_set(set), min, max ?? _kNoMax]);
      return;
    }
    final behind = _mask(after);
    _add(Op.run, [_set(set), min, max ?? _kNoMax, behind]);
    _add(Op.runBack, [behind]);
  }

  /// About how many instructions [node] has, with the copies of what it calls.
  /// What is more than [_kMaxCopied] is one more than that: repeats within each
  /// other can go beyond what a number holds.
  int _sizeOf(Node node) => math.min(_kMaxCopied + 1, _sizeWithin(node));

  int _sizeWithin(Node node) => switch (node) {
    RepeatNode(:final body, :final min, :final max)
        when singleSetOf(body) == null =>
      2 + _sizeOf(body) * (max ?? min + 1),
    AlternationNode(:final nodes) when singleSetOf(node) == null => nodes.fold(
      0,
      (sum, node) => sum + 3 + _sizeOf(node),
    ),
    CallNode(:final target) => _copiedSize(target) ?? 1,
    _ => childrenOf(node).fold(1, (sum, node) => sum + _sizeOf(node)),
  };

  // -------------------------------------------------- Atomic and looks around

  void _atomic(Node body, NextMask after) {
    if (body case RepeatNode(
      body: final one,
      :final min,
      :final max,
      isLazy: false,
    )) {
      if (singleSetOf(one) case final set?) {
        _add(Op.runPossessive, [_set(set), min, max ?? _kNoMax]);
        return;
      }
    }
    if (!_leavesChoices(body)) return _emit(body, after);
    final register = _register();
    _add(Op.mark, [register]);
    _emit(body, NextMask.all());
    _add(Op.cut, [register, _keeps(body)]);
  }

  static bool _leavesChoices(Node node) => switch (node) {
    TextNode() ||
    SetNode() ||
    AssertionNode() ||
    LookNode() ||
    AtomicNode() ||
    GroupCheckNode() ||
    KeepNode() => false,
    SequenceNode(:final nodes) => nodes.any(_leavesChoices),
    GroupNode(isCalled: false, :final body) => _leavesChoices(body),
    _ => singleSetOf(node) == null,
  };

  /// 1 if [node] changes a group or the like that has to be taken back when an
  /// earlier choice is taken again, or 0.
  static int _keeps(Node node) => switch (node) {
    GroupNode() || CallNode() || KeepNode() || AbsentLimitNode() => 1,
    _ => childrenOf(node).any((child) => _keeps(child) == 1) ? 1 : 0,
  };

  void _lookAhead(LookNode node) {
    final LookNode(:body, :isNegative) = node;
    final wasExact = _isExact;
    _isExact = false;
    if (isNegative) {
      final register = _register();
      _add(Op.mark, [register]);
      final all = NextMask.all();
      final fork = _add(Op.forkByNext, [
        ...[_kOpen, _kOpen, _mask(_next.before(body, all)), _mask(all)],
      ]);
      _land(fork);
      _emit(body, all);
      _add(Op.failToMark, [register]);
      _land(fork + 1);
      _add(Op.unmark);
    } else {
      final register = _register(2);
      _add(Op.save, [register + 1]);
      _add(Op.mark, [register]);
      _emit(body, NextMask.all());
      _add(Op.cutAndReturn, [register]);
    }
    _isExact = wasExact;
  }

  void _lookBehind(LookNode node) {
    final LookNode(:body, :isNegative) = node;
    final alternatives = switch (body) {
      AlternationNode(:final nodes) => nodes,
      _ => [body],
    };
    final wasExact = _isExact;
    _isExact = !_calls(body);
    final widths = _isExact ? _exactWidths : _widths;
    if (alternatives.length > 1 &&
        alternatives.every((node) => widths.of(node).isFixed)) {
      // Each by itself: there is only one place where it can begin.
      if (isNegative) {
        for (final node in alternatives) {
          final alone = LookNode(node, isBehind: true, isNegative: true);
          if (_isCondition(alone)) {
            _condition(alone, isWanted: true);
          } else {
            _behind(node, widths.of(node), isNegative: true);
          }
        }
      } else {
        _behindOneOf(body, alternatives, widths);
      }
    } else {
      _behind(body, widths.of(body), isNegative: isNegative);
    }
    _isExact = wasExact;
  }

  /// Writes code that matches one of [alternatives], each of one width, so that
  /// it ends here.
  void _behindOneOf(Node body, List<Node> alternatives, WidthFinder widths) {
    if (_lastOf(body) case final last?) _checkLast(last);
    final register = _register();
    _add(Op.mark, [register]);
    final ends = <int>[];
    for (final (index, node) in alternatives.indexed) {
      final isLast = index == alternatives.length - 1;
      final others = <int>[];
      final alone = LookNode(node, isBehind: true, isNegative: false);
      if (_isCondition(alone)) {
        others.addAll(_check(alone, isWanted: true));
      } else {
        if (!isLast) {
          if (_lastOf(node) case final last?) others.add(_checkLast(last));
          final fork = _add(Op.fork, [_kOpen, _kOpen]);
          _land(fork);
          others.add(fork + 1);
        }
        _behind(node, widths.of(node), isNegative: false, isChecked: true);
      }
      if (!isLast) {
        ends.add(_add(Op.jump, [_kOpen]));
        others.forEach(_land);
      }
    }
    ends.forEach(_land);
    _add(Op.cut, [register, _keeps(body)]);
  }

  /// Writes a check of what stands before, and returns the operand for where it
  /// goes if it is something else.
  int _checkLast(({CharSet set, bool atLineStart}) last) =>
      _add(Op.previous, [
        _bit(true),
        0,
        _set(last.set),
        _bit(last.atLineStart),
      ]) +
      1;

  /// Writes code that matches [node] so that it ends here.
  ///
  /// If not [isChecked], it first looks whether the last character is one with
  /// which [node] can end, which is less work than to go back and try.
  void _behind(
    Node node,
    Width width, {
    required bool isNegative,
    bool isChecked = false,
  }) {
    final last = isChecked ? null : _lastOf(node);
    final other = last == null ? null : _checkLast(last);
    // How many choices there are, the position, how far back, and the end of the
    // text.
    final register = _register(4);
    final Width(:min, :max) = width;
    _add(Op.mark, [register]);
    final start = _add(Op.behindStart, [register, min, max ?? _kNoMax, -1]);
    final skip = _add(Op.jump, [_kOpen]);
    final more = _add(Op.behindMore, [register, max ?? _kNoMax, -1]);
    _land(skip);
    _emit(node, NextMask.all());
    _add(Op.behindEnd, [register]);
    if (isNegative) {
      _add(Op.failToMark, [register]);
      _land(start + 3);
      _land(more + 2);
      _add(Op.unmark);
      if (other != null) _land(other);
    } else {
      _add(Op.behindLeave, [register]);
      _add(Op.cut, [register, _keeps(node)]);
    }
  }

  static bool _calls(Node node) =>
      node is CallNode ||
      node is BackreferenceNode ||
      node is GroupNode && node.isCalled ||
      childrenOf(node).any(_calls);

  /// The set of what stands before a position up to which [node] matches, and what
  /// else does it as in [Op.previous]. It may hold too much. Null if nothing is
  /// known.
  ({CharSet set, bool atLineStart})? _lastOf(Node node) {
    switch (node) {
      case TextNode(codePoints: [..., final last], :final ignoreCase):
        if (!ignoreCase) return (set: CharSet.single(last), atLineStart: false);
        return _isExact
            ? (set: CaseFolding.equalTo(last), atLineStart: false)
            : null;
      case SequenceNode(:final nodes):
        for (final node in nodes.reversed) {
          if (_lastOf(node) case final last?) return last;
          if (node is! AssertionNode && node is! LookNode) return null;
        }
        return null;
      case AlternationNode(:final nodes):
        var set = CharSet.empty;
        var atLineStart = false;
        for (final node in nodes) {
          final last = _lastOf(node);
          if (last == null) return null;
          set |= last.set;
          atLineStart |= last.atLineStart;
        }
        return (set: set, atLineStart: atLineStart);
      case RepeatNode(:final body, min: > 0) ||
          GroupNode(:final body, isCalled: false) ||
          AtomicNode(:final body):
        return _lastOf(body);
      case _:
        return _previousSetOf(node);
    }
  }

  /// The set of what must stand before a position so that [node] matches up to
  /// it, if that alone decides, and what else does it as in [Op.previous].
  static ({CharSet set, bool atLineStart})? _previousSetOf(Node node) {
    switch (node) {
      case SetNode(:final set):
        return (set: set, atLineStart: false);
      case TextNode(codePoints: [final single], :final ignoreCase):
        return (
          set: ignoreCase
              ? CaseFolding.equalTo(single)
              : CharSet.single(single),
          atLineStart: false,
        );
      case AssertionNode(assertion: .lineStart):
        return (set: CharSet.empty, atLineStart: true);
      case AlternationNode(:final nodes):
        var set = CharSet.empty;
        var atLineStart = false;
        for (final node in nodes) {
          final one = _previousSetOf(node);
          if (one == null) return null;
          set |= one.set;
          atLineStart |= one.atLineStart;
        }
        return (set: set, atLineStart: atLineStart);
      case _:
        return null;
    }
  }

  // --------------------------------------------------------------- Conditions

  /// Whether [node] only looks at what is around the position, in a way that code
  /// without choices can.
  static bool _isCondition(Node node) => switch (node) {
    AssertionNode() || GroupCheckNode() => true,
    LookNode(isBehind: false, :final body) => _alternativesOf(
      body,
    ).every((node) => nextSetOf(node) != null || _plainTextOf(node) != null),
    LookNode(:final body) => _alternativesOf(body).every(
      (node) => _previousSetOf(node) != null || _plainTextOf(node) != null,
    ),
    AlternationNode(:final nodes) => nodes.every(_isCondition),
    _ => false,
  };

  static List<Node> _alternativesOf(Node node) => switch (node) {
    AlternationNode(:final nodes) => nodes,
    _ => [node],
  };

  static List<int>? _plainTextOf(Node node) => switch (node) {
    TextNode(:final codePoints, ignoreCase: false) => String.fromCharCodes(
      codePoints,
    ).codeUnits,
    _ => null,
  };

  /// Writes code that fails if [node] is not as wanted.
  void _condition(Node node, {required bool isWanted}) =>
      _check(node, isWanted: isWanted);

  /// Writes code that goes on if [node] is as wanted, and returns the operands
  /// for where it goes if not. Until they are landed, they are 0, so that it
  /// fails.
  List<int> _check(Node node, {required bool isWanted}) {
    switch (node) {
      case AssertionNode(:final assertion):
        return [_assertion(assertion, isWanted: isWanted)];
      case GroupCheckNode(:final groups):
        return [
          _add(Op.groupCheck, [_bit(isWanted), 0, groups.length, ...groups]) +
              1,
        ];
      case AlternationNode(:final nodes):
        return _checkAny(isWanted: isWanted, [
          for (final node in nodes)
            ({required isWanted}) => _check(node, isWanted: isWanted),
        ]);
      case LookNode(:final body, :final isBehind, :final isNegative):
        return _checkAny(
          isWanted: isWanted != isNegative,
          _looksAt(_alternativesOf(body), isBehind: isBehind),
        );
      case _:
        throw StateError('Not a condition: $node');
    }
  }

  static int _bit(bool value) => value ? 1 : 0;

  /// Writes code that goes on if one of [checks] is true, or if none is.
  List<int> _checkAny(
    List<List<int> Function({required bool isWanted})> checks, {
    required bool isWanted,
  }) {
    if (!isWanted) {
      return [for (final check in checks) ...check(isWanted: false)];
    }
    final found = [
      for (final check in checks.take(checks.length - 1))
        ...check(isWanted: false),
    ];
    final others = checks.last(isWanted: true);
    found.forEach(_land);
    return others;
  }

  /// What to check for a look at [nodes], with one check for all sets.
  List<List<int> Function({required bool isWanted})> _looksAt(
    List<Node> nodes, {
    required bool isBehind,
  }) {
    final sets = <Node>[];
    final texts = <List<int>>[];
    for (final node in nodes) {
      final hasSet = isBehind
          ? _previousSetOf(node) != null
          : nextSetOf(node) != null;
      hasSet ? sets.add(node) : texts.add(_plainTextOf(node)!);
    }
    return [
      if (sets.isNotEmpty)
        ({required isWanted}) {
          final all = AlternationNode(sets);
          if (isBehind) {
            final (:set, :atLineStart) = _previousSetOf(all)!;
            return [
              _add(Op.previous, [
                    _bit(isWanted),
                    0,
                    _set(set),
                    _bit(atLineStart),
                  ]) +
                  1,
            ];
          }
          final (:set, :atEnd) = nextSetOf(all)!;
          return [
            _add(Op.next, [_bit(isWanted), 0, _set(set), _bit(atEnd)]) + 1,
          ];
        },
      for (final text in texts)
        ({required isWanted}) => [
          _add(isBehind ? Op.textPrevious : Op.textNext, [
                _bit(isWanted),
                0,
                text.length,
                ...text,
              ]) +
              1,
        ],
    ];
  }

  int _assertion(Assertion assertion, {required bool isWanted}) {
    final (op, set, isOpposite) = switch (assertion) {
      .lineStart => (Op.lineStart, null, false),
      .lineEnd => (Op.lineEnd, null, false),
      .textStart => (Op.textStart, null, false),
      .textEnd => (Op.textEnd, null, false),
      .textEndOrLastLineBreak => (Op.textEndOrLastLineBreak, null, false),
      .searchStart => (Op.searchStart, null, false),
      .wordBoundary => (Op.wordBoundary, Unicode.word, false),
      .noWordBoundary => (Op.wordBoundary, Unicode.word, true),
      .asciiWordBoundary => (Op.wordBoundary, _asciiWord, false),
      .noAsciiWordBoundary => (Op.wordBoundary, _asciiWord, true),
    };
    return _add(op, [
          _bit(isWanted != isOpposite),
          0,
          if (set != null) _set(set),
        ]) +
        1;
  }

  static final _asciiWord = Unicode.word & CharSet.range(0x30, 0x7a);

  void _choice(ConditionNode node, NextMask after) {
    final ConditionNode(:condition, :then, :otherwise) = node;
    if (_isCondition(condition)) {
      final others = _check(condition, isWanted: true);
      _emit(then, after);
      final end = _add(Op.jump, [_kOpen]);
      others.forEach(_land);
      _emit(otherwise, after);
      _land(end);
      return;
    }
    final register = _register();
    _add(Op.mark, [register]);
    final fork = _add(Op.fork, [_kOpen, _kOpen]);
    _land(fork);
    _emit(condition, NextMask.all());
    _add(Op.cut, [register, _keeps(condition)]);
    _emit(then, after);
    final end = _add(Op.jump, [_kOpen]);
    _land(fork + 1);
    _add(Op.unmark);
    _emit(otherwise, after);
    _land(end);
  }

  /// Writes code that sets the end of the text to where [absent] matches first.
  void _limit(Node absent) {
    // How many choices there are, the position, and where it is looked for.
    final register = _register(3);
    _add(Op.mark, [register]);
    _add(Op.absentStart, [register]);
    final skip = _add(Op.jump, [_kOpen]);
    final more = _add(Op.absentMore, [register, _kOpen]);
    _land(skip);
    _emit(absent, NextMask.all());
    final found = _add(Op.absentFound, [register, _kOpen]);
    _land(more + 1);
    _land(found + 1);
  }
}
