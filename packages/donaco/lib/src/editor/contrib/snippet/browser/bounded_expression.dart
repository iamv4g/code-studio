import 'dart:math';

import '../../../../base/common/strings.dart';

/// Where a match is: twice for each group, the first of which is all of it, where it
/// begins and ends. -1 if a group has nothing.
typedef ExpressionMatch = List<int>;

/// Finds what a [RegExp] finds, but counts its steps and gives up when there are too many.
///
/// A [RegExp] goes back and tries another way when something does not match, for hours with
/// some expressions, and cannot be stopped. Here each way that is left waits in a list, so
/// that there is also no depth at which the stack ends. Only for a single character or
/// place a [RegExp] is asked.
class BoundedExpression._(
  final List<_Step> _steps, {
  required final int _groupCount,
  required final int _slotCount,
  required final bool _isUnicode,
}) {
  /// Null if it does not know something in [expression].
  static BoundedExpression? of(RegExp expression) {
    final parser = _Parser(expression);
    final root = parser.parse();
    if (root == null) return null;
    final compiler = _Compiler(parser._groupCount)..addAll(root);
    return ._(
      compiler.steps,
      groupCount: parser._groupCount,
      slotCount: compiler.slotCount,
      isUnicode: expression.isUnicode,
    );
  }

  /// The first match in [text] that begins at [start] or after it, or only at [start] with
  /// [isSticky], and how many steps it took. Null if it takes more than [limit].
  ({int steps, ExpressionMatch? match})? find(
    String text,
    int start, {
    required int limit,
    required bool isSticky,
  }) {
    final run = _Run(
      _steps,
      text,
      limit,
      slotCount: _slotCount,
      isUnicode: _isUnicode,
    );
    final last = isSticky ? start : text.length;
    try {
      for (var at = start; at <= last; at += run.lengthAt(at)) {
        if (run.match(at)) {
          return (
            steps: run.count,
            match: run.slots.sublist(0, 2 * _groupCount + 2),
          );
        }
      }
    } on _TooMany {
      return null;
    }
    return (steps: run.count, match: null);
  }
}

class const _TooMany() implements Exception;

/// A part of an expression.
sealed class const _Node();

/// One character.
class _Character(final RegExp _test) extends _Node {
  /// For each character whether it matches: 0 if that is not known yet, 1 if not, or 2.
  final List<int> _known = .filled(128, 0);
  final Map<int, bool> _others = {};

  bool matches(String text, int start, int length) {
    final sign = length == 1
        ? text.codeUnitAt(start)
        : computeCodePoint(text.codeUnitAt(start), text.codeUnitAt(start + 1));
    bool ask() => _test.hasMatch(text.substring(start, start + length));
    if (sign >= _known.length) return _others[sign] ??= ask();
    if (_known[sign] == 0) _known[sign] = ask() ? 2 : 1;
    return _known[sign] == 2;
  }
}

/// A place, such as the beginning of a line.
class const _Place(final RegExp test) extends _Node;

class const _Sequence(final List<_Node> parts) extends _Node;

class const _Alternatives(final List<_Node> parts) extends _Node;

class const _Group(final _Node part, final int index) extends _Node;

class const _Look(
  final _Node part, {
  required final bool isBehind,
  required final bool isNegative,
}) extends _Node;

/// What a group has matched. Of several with one name only one can have.
class const _Reference(
  final List<int> groups, {

  /// Matches two characters that are the same but for their case. Null if that counts.
  required final RegExp? sameLetters,
}) extends _Node;

class const _Repetition(
  final _Node part, {
  required final int min,
  required final int max,
  required final bool isGreedy,

  /// The groups in [part], which each round forgets.
  required final int firstGroup,
  required final int endGroup,
}) extends _Node;

/// Not a step, a place, or the end of a group.
const _kNone = -1;

/// Whether the two at [index] are one character.
bool isPairAt(String text, int index) =>
    index >= 0 &&
    index + 1 < text.length &&
    isHighSurrogate(text.codeUnitAt(index)) &&
    isLowSurrogate(text.codeUnitAt(index + 1));

/// More than any text has. A shift goes only to 32 bits on the web.
const _kEndless = 0x10000000000000;

/// What to do at a place of the text, and then mostly the step after it.
sealed class const _Step();

class const _TakeCharacter(
  final _Character character, {
  required final bool isBackward,
}) extends _Step;

class const _TakeCharacters(
  final _Character character, {
  required final int min,
  required final int max,
  required final bool isGreedy,
  required final bool isBackward,
}) extends _Step;

class const _CheckPlace(final RegExp test) extends _Step;

class const _TakeReference(
  final _Reference reference, {
  required final bool isBackward,
}) extends _Step;

/// Keeps the place in a slot.
class const _Keep(final int slot) extends _Step;

class _Jump() extends _Step {
  late final int target;
}

/// Goes on, and to [other] if nothing comes of it.
class _Split() extends _Step {
  late final int other;
}

/// Begins to look ahead or behind. Its two slots keep how many ways were left and the
/// place.
class _BeginLook(final int slot, {required final bool isNegative})
    extends _Step {
  late final int after;
}

class const _EndLook(final int slot, {required final bool isNegative})
    extends _Step;

/// Begins a repetition. Its two slots keep how many rounds are done, and where the last one
/// began.
class const _BeginRounds(final int slot) extends _Step;

class _NextRound(
  final int slot, {
  required final int min,
  required final int max,
  required final bool isGreedy,
}) extends _Step {
  late final int exit;
}

class const _BeginRound(
  final int slot, {
  required final int firstGroup,
  required final int endGroup,
}) extends _Step;

/// Goes back to [next], unless the round was for nothing.
class const _EndRound(
  final int slot, {
  required final int min,
  required final int next,
}) extends _Step;

class const _Done() extends _Step;

class _Compiler(int groupCount) {
  /// Those of the groups come first.
  int slotCount = 2 * groupCount + 2;
  final List<_Step> steps = [];

  int _newSlots() {
    slotCount += 2;
    return slotCount - 2;
  }

  void addAll(_Node root) {
    steps.add(const _Keep(0));
    _add(root, isBackward: false);
    steps.addAll(const [_Keep(1), _Done()]);
  }

  /// Nodes lie in one another only as deep as the groups of an expression, for which
  /// there is a limit.
  void _add(_Node node, {required bool isBackward}) {
    switch (node) {
      case _Character():
        steps.add(_TakeCharacter(node, isBackward: isBackward));
      case _Place(:final test):
        steps.add(_CheckPlace(test));
      case _Reference():
        steps.add(_TakeReference(node, isBackward: isBackward));
      case _Sequence(:final parts):
        for (final part in isBackward ? parts.reversed : parts) {
          _add(part, isBackward: isBackward);
        }
      case _Alternatives(:final parts):
        final [...others, last] = parts;
        final jumps = <_Jump>[];
        for (final part in others) {
          final split = _Split();
          final jump = _Jump();
          steps.add(split);
          _add(part, isBackward: isBackward);
          steps.add(jump);
          jumps.add(jump);
          split.other = steps.length;
        }
        _add(last, isBackward: isBackward);
        for (final jump in jumps) {
          jump.target = steps.length;
        }
      case _Group(:final part, :final index):
        final (first, second) = isBackward ? (1, 0) : (0, 1);
        steps.add(_Keep(2 * index + first));
        _add(part, isBackward: isBackward);
        steps.add(_Keep(2 * index + second));
      case _Look(:final part, :final isBehind, :final isNegative):
        final slot = _newSlots();
        final begin = _BeginLook(slot, isNegative: isNegative);
        steps.add(begin);
        _add(part, isBackward: isBehind);
        steps.add(_EndLook(slot, isNegative: isNegative));
        begin.after = steps.length;
      case _Repetition(part: final _Character part):
        steps.add(
          _TakeCharacters(
            part,
            min: node.min,
            max: node.max,
            isGreedy: node.isGreedy,
            isBackward: isBackward,
          ),
        );
      case _Repetition(:final part, :final min):
        final slot = _newSlots();
        steps.add(_BeginRounds(slot));
        final next = steps.length;
        final head = _NextRound(
          slot,
          min: min,
          max: node.max,
          isGreedy: node.isGreedy,
        );
        steps
          ..add(head)
          ..add(
            _BeginRound(
              slot,
              firstGroup: node.firstGroup,
              endGroup: node.endGroup,
            ),
          );
        _add(part, isBackward: isBackward);
        steps.add(_EndRound(slot, min: min, next: next));
        head.exit = steps.length;
    }
  }
}

class _Run(
  final List<_Step> _steps,
  final String _text,
  final int _limit, {
  required int slotCount,
  required final bool _isUnicode,
}) {
  /// To fill the slots, which goes fast, counts too.
  int count = slotCount ~/ 4;

  /// Where the groups begin and end, and what the steps keep.
  final List<int> slots = .filled(slotCount, _kNone);

  /// The slots that were set and what they were before, to take it back.
  final List<int> _before = [];

  /// The ways that are left, the next one last: a step, a place, the length of [_before],
  /// and for [_TakeCharacters] what it can still do, or else [_kNone].
  final List<int> _ways = [];

  /// 32 MB for each of the two lists.
  static const _maxLength = 1 << 22;

  void _count(int steps) {
    if ((count += steps) > _limit) throw const _TooMany();
  }

  void _set(int slot, int value) {
    if (slots[slot] == value) return;
    if (_before.length >= _maxLength) throw const _TooMany();
    _before
      ..add(slot)
      ..add(slots[slot]);
    slots[slot] = value;
  }

  void _addWay(int step, int at, [int rest = _kNone]) {
    if (_ways.length >= _maxLength) throw const _TooMany();
    _ways
      ..add(step)
      ..add(at)
      ..add(_before.length)
      ..add(rest);
  }

  void _takeBack(int length) {
    while (_before.length > length) {
      final value = _before.removeLast();
      slots[_before.removeLast()] = value;
    }
  }

  /// Whether there is a match that begins at [start]. If not, all slots are as before.
  bool match(int start) {
    var at = start;
    // The next step, or [_kNone] if the way ends here.
    var next = 0;
    while (true) {
      _count(1);
      if (next < 0) {
        if (_ways.isEmpty) {
          _takeBack(0);
          return false;
        }
        final rest = _ways.removeLast();
        _takeBack(_ways.removeLast());
        at = _ways.removeLast();
        next = _ways.removeLast();
        if (rest < 0) continue;
        final step = _steps[next] as _TakeCharacters;
        if (step.isGreedy) {
          at = step.isBackward ? at + lengthAt(at) : at - _lengthBefore(at);
          if (at != rest) _addWay(next, at, rest);
        } else {
          at = _after(step.character, at, isBackward: step.isBackward);
          if (at < 0) {
            next = _kNone;
            continue;
          }
          if (rest > 1) _addWay(next, at, rest - 1);
        }
        next++;
        continue;
      }
      switch (_steps[next]) {
        case _TakeCharacter(:final character, :final isBackward):
          at = _after(character, at, isBackward: isBackward);
          next = at < 0 ? _kNone : next + 1;
        case final _TakeCharacters step:
          at = _takeCharacters(step, next, at);
          next = at < 0 ? _kNone : next + 1;
        case _CheckPlace(:final test):
          next = test.matchAsPrefix(_text, at) == null ? _kNone : next + 1;
        case _TakeReference(:final reference, :final isBackward):
          at = _afterReference(reference, at, isBackward: isBackward);
          next = at < 0 ? _kNone : next + 1;
        case _Keep(:final slot):
          _set(slot, at);
          next++;
        case _Jump(:final target):
          next = target;
        case _Split(:final other):
          _addWay(other, at);
          next++;
        case _BeginLook(:final slot, :final isNegative, :final after):
          _set(slot, _ways.length);
          _set(slot + 1, at);
          if (isNegative) _addWay(after, at);
          next++;
        case _EndLook(:final slot, :final isNegative):
          // It does not come back to look for another way in there.
          _ways.length = slots[slot];
          at = slots[slot + 1];
          next = isNegative ? _kNone : next + 1;
        case _BeginRounds(:final slot):
          _set(slot, 0);
          next++;
        case _NextRound(
          :final slot,
          :final min,
          :final max,
          :final isGreedy,
          :final exit,
        ):
          final rounds = slots[slot];
          if (rounds < min) {
            next++;
          } else if (rounds >= max) {
            next = exit;
          } else if (isGreedy) {
            _addWay(exit, at);
            next++;
          } else {
            _addWay(next + 1, at);
            next = exit;
          }
        case _BeginRound(:final slot, :final firstGroup, :final endGroup):
          _count(endGroup - firstGroup);
          for (var i = 2 * firstGroup; i < 2 * endGroup; i++) {
            _set(i, _kNone);
          }
          _set(slot + 1, at);
          next++;
        case _EndRound(:final slot, :final min, next: final head):
          final rounds = slots[slot];
          if (at == slots[slot + 1] && rounds >= min) {
            next = _kNone;
          } else {
            _set(slot, rounds + 1);
            next = head;
          }
        case _Done():
          return true;
      }
    }
  }

  /// How long the character is that begins at [at]. With the flag u no place is in the
  /// middle of one.
  int lengthAt(int at) => _isUnicode && isPairAt(_text, at) ? 2 : 1;
  int _lengthBefore(int at) => lengthAt(at - 2);

  /// Where [character] ends that begins at [at], or [_kNone] if it is not there.
  int _after(_Character character, int at, {required bool isBackward}) {
    if (at == (isBackward ? 0 : _text.length)) return _kNone;
    final length = isBackward ? _lengthBefore(at) : lengthAt(at);
    final start = isBackward ? at - length : at;
    if (!character.matches(_text, start, length)) return _kNone;
    return isBackward ? start : start + length;
  }

  int _takeCharacters(_TakeCharacters step, int index, int at) {
    final _TakeCharacters(:character, :min, :max, :isGreedy, :isBackward) =
        step;
    var taken = 0;
    for (; taken < min; taken++) {
      _count(1);
      at = _after(character, at, isBackward: isBackward);
      if (at < 0) return _kNone;
    }
    if (!isGreedy) {
      if (max > min) _addWay(index, at, max - min);
      return at;
    }
    final least = at;
    for (; taken < max; taken++) {
      _count(1);
      final end = _after(character, at, isBackward: isBackward);
      if (end < 0) break;
      at = end;
    }
    if (at != least) _addWay(index, at, least);
    return at;
  }

  int _afterReference(
    _Reference reference,
    int at, {
    required bool isBackward,
  }) {
    for (final index in reference.groups) {
      final start = slots[2 * index];
      final end = slots[2 * index + 1];
      if (min(start, end) < 0) continue;
      final length = end - start;
      _count(length);
      final first = isBackward ? at - length : at;
      if (first < 0 || first + length > _text.length) return _kNone;
      if (_lengthBefore(first + 1) == 2) return _kNone;
      for (var i = 0; i < length;) {
        final size = lengthAt(start + i);
        // With the flag u it cannot end or begin in the middle of a character there.
        if (lengthAt(first + i) != size ||
            !_isSame(start + i, first + i, size, reference)) {
          return _kNone;
        }
        i += size;
      }
      return isBackward ? first : first + length;
    }
    return at;
  }

  bool _isSame(int a, int b, int length, _Reference reference) {
    final there = _text.substring(a, a + length);
    final here = _text.substring(b, b + length);
    return there == here ||
        (reference.sameLetters?.hasMatch('$there$here') ?? false);
  }
}

/// Reads the source of a regular expression that is valid. A single character or place is
/// left to a [RegExp] of its own.
class _Parser(final RegExp _expression) {
  final String _source = _expression.pattern;
  late final bool _isUnicode = _expression.isUnicode;
  int _at = 0;
  int _nextGroup = 1;

  /// How many groups there are, and which have a name.
  late final int _groupCount;
  final Map<String, List<int>> _names = {};

  _Node? parse() {
    _findGroups();
    try {
      final result = _parseAlternatives();
      return _at == _source.length ? result : null;
    } on FormatException {
      return null;
    }
  }

  static final _groupStart = RegExp(
    r'\\[^]|\[(?:\\[^]|[^\]\\])*\]|\((?!\?)|\(\?<(?![=!])([^>]*)>',
  );

  void _findGroups() {
    var count = 0;
    for (final match in _groupStart.allMatches(_source)) {
      if (match[0]!.startsWith('(')) {
        count++;
        if (match[1] case final name?) {
          (_names[_withoutEscapes(name)] ??= []).add(count);
        }
      }
    }
    _groupCount = count;
  }

  bool _takes(String text) {
    final isThere = _source.startsWith(text, _at);
    if (isThere) _at += text.length;
    return isThere;
  }

  Match? _take(RegExp expression) {
    final match = expression.matchAsPrefix(_source, _at);
    if (match != null) _at = match.end;
    return match;
  }

  // The flags at [_at], which a group can change.
  late bool _isMultiLine = _expression.isMultiLine;
  late bool _isCaseSensitive = _expression.isCaseSensitive;
  late bool _isDotAll = _expression.isDotAll;

  RegExp _only(String source) => RegExp(
    source,
    multiLine: _isMultiLine,
    caseSensitive: _isCaseSensitive,
    unicode: _isUnicode,
    dotAll: _isDotAll,
  );

  /// The same ones are there only once.
  _Character _character(String source) =>
      _characters[(source, _isCaseSensitive, _isDotAll)] ??= _Character(
        _only(source),
      );
  final Map<(String, bool, bool), _Character> _characters = {};

  _Node _parseAlternatives() {
    final parts = [_parseSequence()];
    while (_takes('|')) {
      parts.add(_parseSequence());
    }
    return parts.length == 1 ? parts.single : _Alternatives(parts);
  }

  _Node _parseSequence() {
    final parts = <_Node>[];
    while (_at < _source.length &&
        !_source.startsWith('|', _at) &&
        !_source.startsWith(')', _at)) {
      final firstGroup = _nextGroup;
      final part = _parsePart();
      final quantifier = _take(_quantifier);
      if (quantifier == null) {
        parts.add(part);
        continue;
      }
      // One that is too large for an `int` is as good as none.
      int numberOf(String digits) => int.tryParse(digits) ?? _kEndless;
      final (min, max) = switch (quantifier[1]!) {
        '*' => (0, _kEndless),
        '+' => (1, _kEndless),
        '?' => (0, 1),
        _ => (
          numberOf(quantifier[2]!),
          switch (quantifier[3]) {
            null => numberOf(quantifier[2]!),
            '' => _kEndless,
            final digits => numberOf(digits),
          },
        ),
      };
      parts.add(
        _Repetition(
          part,
          min: min,
          max: max,
          isGreedy: quantifier[4]!.isEmpty,
          firstGroup: firstGroup,
          endGroup: _nextGroup,
        ),
      );
    }
    return parts.length == 1 ? parts.single : _Sequence(parts);
  }

  static final _quantifier = RegExp(r'([*+?]|\{(\d+)(?:,(\d*))?\})(\??)');
  static final _characterClass = RegExp(r'\[(?:\\[^]|[^\]\\])*\]');
  static final _look = RegExp(r'\(\?(<?)([=!])');
  static final _groupOpening = RegExp(r'\((?:\?<[^>]*>|(?!\?))');

  /// With the flags that it changes, as in `(?i-s:a)`.
  static final _plainOpening = RegExp(r'\(\?([ims]*)(?:-([ims]*))?:');

  _Node _parsePart() {
    if (_take(_look) case final match?) {
      final part = _parseAlternatives();
      _close();
      return _Look(
        part,
        isBehind: match[1] == '<',
        isNegative: match[2] == '!',
      );
    }
    if (_take(_plainOpening) case final match?) {
      final (wasMultiLine, wasCaseSensitive, wasDotAll) = (
        _isMultiLine,
        _isCaseSensitive,
        _isDotAll,
      );
      final [on, off] = [match[1]!, match[2] ?? ''];
      bool change(String flag, {required bool from}) =>
          on.contains(flag) || from && !off.contains(flag);
      _isMultiLine = change('m', from: _isMultiLine);
      _isCaseSensitive = !change('i', from: !_isCaseSensitive);
      _isDotAll = change('s', from: _isDotAll);
      final part = _parseAlternatives();
      _isMultiLine = wasMultiLine;
      _isCaseSensitive = wasCaseSensitive;
      _isDotAll = wasDotAll;
      _close();
      return part;
    }
    if (_take(_groupOpening) != null) {
      final index = _nextGroup++;
      final part = _parseAlternatives();
      _close();
      return _Group(part, index);
    }
    if (_take(_characterClass) case final match?) {
      return _character(match[0]!);
    }
    if (_source.startsWith('(', _at)) {
      throw const FormatException('Something new');
    }
    if (_source.startsWith(r'\', _at)) return _parseEscape();
    final end = _at + (_isUnicode && isPairAt(_source, _at) ? 2 : 1);
    final text = _source.substring(_at, end);
    _at = end;
    return switch (text) {
      '^' || r'$' => _Place(_only(text)),
      '.' => _character(text),
      _ => _character(RegExp.escape(text)),
    };
  }

  /// A name can be written with escapes, here and not there: `(?<a>.)\k<\u0061>`.
  static String _withoutEscapes(String name) => name.replaceAllMapped(
    _nameEscape,
    (match) => String.fromCharCode(int.parse(match[1] ?? match[2]!, radix: 16)),
  );
  static final _nameEscape = RegExp(
    r'\\u(?:([\da-fA-F]{4})|\{([\da-fA-F]+)\})',
  );

  void _close() {
    if (!_takes(')')) throw const FormatException('There is no end');
  }

  static final _numberedReference = RegExp(r'\\([1-9]\d*)');
  static final _namedReference = RegExp(r'\\k<([^>]*)>');
  static final _place = RegExp(r'\\[bB]');

  /// With the flag `u`.
  static final _unicodeEscape = RegExp(
    r'\\(?:u[dD][89abAB][\da-fA-F]{2}\\u[dD][c-fC-F][\da-fA-F]{2}|u[\da-fA-F]{4}|u\{[\da-fA-F]+\}|'
    r'x[\da-fA-F]{2}|c[a-zA-Z]|[pP]\{[^}]*\}|[^])',
  );

  /// Without it, where what makes no sense is a character too.
  static final _plainEscape = RegExp(
    r'\\(?:u[\da-fA-F]{4}|x[\da-fA-F]{2}|c[a-zA-Z]|[0-3][0-7]{0,2}|[4-7][0-7]?|(?=c)|[^])',
  );

  _Node _parseEscape() {
    final sameLetters = _isCaseSensitive ? null : _only(r'^([^])\1$');
    if (_names.isNotEmpty) {
      if (_take(_namedReference) case final match?) {
        return _Reference(
          _names[_withoutEscapes(match[1]!)] ?? [],
          sameLetters: sameLetters,
        );
      }
    }
    final number = _numberedReference.matchAsPrefix(_source, _at);
    if (number != null) {
      final index = int.tryParse(number[1]!);
      if (index != null && index <= _groupCount) {
        _at = number.end;
        return _Reference([index], sameLetters: sameLetters);
      }
    }
    if (_take(_place) case final match?) return _Place(_only(match[0]!));
    final escape = _take(_isUnicode ? _unicodeEscape : _plainEscape);
    if (escape == null) throw const FormatException('Something new');
    // A `\` before a `c` that is no such escape is a character itself.
    return _character(escape[0]! == r'\' ? r'\\' : escape[0]!);
  }
}
