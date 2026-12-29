import 'case_folding.dart';
import 'char_set.dart';
import 'node.dart';
import 'oniguruma_rules.dart';
import 'unicode.dart';

/// Reads the syntax of Oniguruma 6.9.8, in which TextMate grammars are written.
///
/// Throws a [FormatException] where Oniguruma refuses the expression, and for
/// the few parts that no grammar needs: callouts, `\X`, `\y`, `\Y`, the
/// options `C`, `I` and `L`, and references with a level such as `\k<name+1>`.
RegexTree readOniguruma(String source) {
  final tree = _Reader(source).read();
  checkOniguruma(tree);
  return RegexTree(
    root: tree.root,
    groups: tree.groups,
    names: tree.names,
    isTriedOncePerLine: isTriedOncePerLine(tree, _notLineBreak),
  );
}

/// How deep groups, classes and repeats of repeats may stand within each other.
/// The deepest of the grammars of VS Code has 28. In Chrome the stack ends at
/// about 1000.
const _kMaxDepth = 250;
const _kMaxRepeat = 100000;

/// More than any number that has a meaning.
const _kTooBig = 1 << 30;
const _kMaxGroups = 32767;

/// The last code point that Oniguruma takes.
const _kMaxValid = 0x1fffff;

/// What `(?imxWDSP)` turns on and off.
class const _Options({
  final bool ignoreCase = false,
  final bool dotAll = false,
  final bool extended = false,
  final bool asciiWord = false,
  final bool asciiDigit = false,
  final bool asciiSpace = false,
  final bool asciiPosix = false,
}) {
  _Options with_(int letter, {required bool on}) => _Options(
    ignoreCase: letter == _c('i') ? on : ignoreCase,
    dotAll: letter == _c('m') ? on : dotAll,
    extended: letter == _c('x') ? on : extended,
    asciiWord: letter == _c('W') ? on : asciiWord,
    asciiDigit: letter == _c('D') ? on : asciiDigit,
    asciiSpace: letter == _c('S') ? on : asciiSpace,
    asciiPosix: letter == _c('P') ? on : asciiPosix,
  );
}

int _c(String letter) => letter.codeUnitAt(0);

final _notLineBreak = ~CharSet.single(0x0a);

/// The sets with names of their own in a class such as `[[:alpha:]]`.
const _kPosixNames = [
  ...['alnum', 'alpha', 'blank', 'cntrl', 'digit', 'graph', 'lower'],
  ...['print', 'punct', 'space', 'upper', 'xdigit', 'ascii', 'word'],
];

/// How two repeats that follow each other become one, by the kind of the inner
/// and then of the outer one. The kinds are `? * + ?? *? +?`.
const _kNested = [
  ['inner', '*', '*', '??', '*?', 'both'],
  ['inner', 'inner', 'inner', '+ ??', '+ ??', 'inner'],
  ['*', '*', 'inner', 'both', '+ ??', 'inner'],
  ['inner', '*?', '*?', 'inner', '*?', '*?'],
  ['inner', 'inner', 'inner', 'inner', 'inner', 'inner'],
  ['both', '*', '+', '*?', '*?', 'inner'],
];

typedef _Quantifier = ({int min, int? max, bool isLazy, bool isPossessive});

/// A group that an expression names by its number, by a relative number or by a
/// name.
typedef _Reference = ({int? number, bool isRelative, String name, int? level});

class _Reader(final String _text) {
  final List<int> _source = _text.runes.toList();
  int _at = 0;
  int _depth = 0;
  int _stacked = 0;

  /// Texts of which Oniguruma has made one string, because each character stands
  /// for itself. `a\nb` is three.
  final Set<TextNode> _strings = Set.identity();

  int _groupCount = 0;
  final Map<int, GroupNode> _groups = {};

  /// The groups whose end has not been read.
  final Set<int> _open = {};
  final Map<String, List<int>> _names = {};
  final List<(CallNode, _Reference)> _calls = [];
  int _highestBackreference = 0;

  RegexTree read() {
    final whole = GroupNode(0, _alternation(const _Options()));
    if (!_isAtEnd) _fail('unmatched close parenthesis');
    if (_highestBackreference > _groupCount) {
      _fail('invalid backref number/name');
    }
    final groups = [whole, for (var i = 1; i <= _groupCount; i++) _groups[i]!];
    for (final (call, reference) in _calls) {
      call.target = groups[_called(reference)]..isCalled = true;
    }
    return RegexTree(root: whole, groups: groups, names: _names);
  }

  int _called(_Reference reference) {
    if (reference.number case final number?) {
      if (number < 0 || number > _groupCount) {
        _fail('undefined group <${reference.name}> reference');
      }
      return number;
    }
    return switch (_names[reference.name]) {
      null => _fail('undefined name <${reference.name}> reference'),
      [final group] => group,
      _ => _fail('multiplex definition name <${reference.name}> call'),
    };
  }

  Never _fail(String message) => throw FormatException(message, _text);

  bool get _isAtEnd => _at == _source.length;

  /// The next code point, or -1 at the end.
  int get _next => _at < _source.length ? _source[_at] : -1;

  int _peek(int offset) =>
      _at + offset < _source.length ? _source[_at + offset] : -1;

  bool _skipIf(String letter) {
    if (_next != _c(letter)) return false;
    _at++;
    return true;
  }

  // ---------------------------------------------------------------- Structure

  Node _alternation(_Options options) => _oneOf(_branches(options));

  Node _oneOf(List<Node> branches) =>
      branches.length == 1 ? branches.single : AlternationNode(branches);

  /// With [wrapsFirst], Oniguruma keeps a group at the start as one, which matters
  /// for what can be repeated.
  List<Node> _branches(_Options options, {bool wrapsFirst = false}) {
    if (++_depth > _kMaxDepth) _fail('parse depth limit over');
    final result = [_branch(options, wrapsFirst: wrapsFirst)];
    while (_skipIf('|')) {
      result.add(_branch(options));
    }
    _depth--;
    return result;
  }

  Node _branch(_Options options, {bool wrapsFirst = false}) {
    final nodes = <Node>[];
    // Whether it is one string so far, and whether that is at its end.
    var isString = true;
    var isEnded = false;
    while (true) {
      _skipIgnored(options);
      final next = _next;
      if (_isAtEnd || next == _c('|') || next == _c(')')) break;
      var isGroup = next == _c('(');
      final start = _at;
      var node = _item(options);
      isString &= !isEnded && node is TextNode && _standsForItself(start);
      Node? firstGroup;
      if (wrapsFirst && isGroup && nodes.isEmpty && _isPlainGroup(start)) {
        firstGroup = node;
        node = _wrapped(node);
      }
      while (true) {
        _skipIgnored(options);
        final quantifier = _quantifier();
        if (quantifier == null) break;
        if (!_canRepeat(node)) {
          _fail('target of repeat operator is invalid');
        }
        if (!isGroup) {
          if (node case TextNode(:final codePoints, :final ignoreCase)
              when codePoints.length > 1) {
            // Only the last of them is repeated.
            final last = codePoints.length - 1;
            nodes.add(
              TextNode(codePoints.sublist(0, last), ignoreCase: ignoreCase),
            );
            node = TextNode([codePoints[last]], ignoreCase: ignoreCase);
          }
        }
        if (node is RepeatNode && ++_stacked > _kMaxDepth) {
          _fail('parse depth limit over');
        }
        final repeated = _repeat(node, quantifier);
        // `{1}` is nothing, but the string goes no further, and a group at the
        // start is not kept as one any more.
        final isNothing = identical(repeated, node);
        isString &= isNothing;
        isEnded = true;
        node = isNothing ? firstGroup ?? node : repeated;
        firstGroup = null;
        // Of `(?:ab){1}*` only the `b` is repeated.
        if (_strings.contains(node)) isGroup = false;
      }
      nodes.add(node);
    }
    final result = _sequence(nodes);
    if (isString && result is TextNode) _strings.add(result);
    return result;
  }

  /// Whether what was read from [start] on is a letter, maybe behind a `\`.
  bool _standsForItself(int start) => switch (_source[start]) {
    0x28 => false, // (
    0x5c => _at == start + 2 && _escapedValueOf(_source[start + 1]) == null,
    _ => true,
  };

  /// Joins texts that follow each other.
  static Node _sequence(List<Node> nodes) {
    final result = <Node>[];
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      if (node is! TextNode) {
        result.add(node);
        continue;
      }
      final TextNode(:codePoints, :ignoreCase) = node;
      List<int>? all;
      while (i + 1 < nodes.length) {
        final next = nodes[i + 1];
        if (next is! TextNode || next.ignoreCase != ignoreCase) break;
        (all ??= [...codePoints]).addAll(next.codePoints);
        i++;
      }
      result.add(all == null ? node : TextNode(all, ignoreCase: ignoreCase));
    }
    return switch (result) {
      [] => const TextNode([]),
      [final single] => single,
      _ => SequenceNode(result),
    };
  }

  /// Skips comments, and with the option `x` white space.
  void _skipIgnored(_Options options) {
    while (!_isAtEnd) {
      final next = _next;
      if (next == _c('(') && _peek(1) == _c('?') && _peek(2) == _c('#')) {
        _at += 3;
        while (true) {
          if (_isAtEnd) _fail('end pattern in group');
          final c = _source[_at++];
          if (c == _c(r'\')) {
            if (!_isAtEnd) _at++;
          } else if (c == _c(')')) {
            break;
          }
        }
      } else if (options.extended &&
          (next == 0x20 ||
              next == 0x09 ||
              next == 0x0a ||
              next == 0x0d ||
              next == 0x0c)) {
        _at++;
      } else if (options.extended && next == _c('#')) {
        while (!_isAtEnd && _source[_at++] != 0x0a) {}
      } else {
        return;
      }
    }
  }

  // ------------------------------------------------------------------ Repeats

  _Quantifier? _quantifier() {
    final (int, int?) range;
    var isFixed = false;
    var isInterval = false;
    var isPossessive = false;
    switch (_next) {
      case 0x2a: // *
        _at++;
        range = (0, null);
      case 0x2b: // +
        _at++;
        range = (1, null);
      case 0x3f: // ?
        _at++;
        range = (0, 1);
      case 0x7b: // {
        final interval = _interval();
        if (interval == null) return null;
        final (min, max, isExact) = interval;
        isInterval = true;
        isFixed = isExact;
        if (max != null && min > max) {
          // The other way round, it is possessive.
          isPossessive = true;
          range = (max, min);
        } else {
          range = (min, max);
        }
      case _:
        return null;
    }
    var isLazy = false;
    if (!isFixed && !isPossessive && _skipIf('?')) {
      isLazy = true;
    } else if (!isInterval && _skipIf('+')) {
      isPossessive = true;
    }
    return (
      min: range.$1,
      max: range.$2,
      isLazy: isLazy,
      isPossessive: isPossessive,
    );
  }

  /// Reads `{n,m}`, `{n,}`, `{,m}` or `{n}`. Null and nothing read if it is
  /// something else: then the `{` stands for itself.
  (int min, int? max, bool isExact)? _interval() {
    final start = _at++;
    final low = _repeatCount();
    final int? high;
    final isExact = _next != _c(',');
    if (isExact) {
      high = low;
    } else {
      _at++;
      high = _repeatCount();
    }
    if ((low == null && high == null) || !_skipIf('}')) {
      _at = start;
      return null;
    }
    return (low ?? 0, high, isExact);
  }

  int? _repeatCount() {
    final count = _decimal();
    if (count != null && count > _kMaxRepeat) {
      _fail('too big number for repeat range');
    }
    return count;
  }

  /// Reads a number. One that is too big stays at [_kTooBig].
  int? _decimal() {
    int? result;
    while (_isDigit(_next)) {
      result = (result ?? 0) * 10 + _source[_at++] - 0x30;
      if (result > _kTooBig) result = _kTooBig;
    }
    return result;
  }

  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

  bool _isPlainGroup(int at) =>
      _source[at + 1] == _c('?') && _source[at + 2] == _c(':');

  /// Makes [node] a target for a repeat, whatever it is.
  static Node _wrapped(Node node) =>
      _canRepeat(node) ? node : SequenceNode([node]);

  static bool _canRepeat(Node node) => switch (node) {
    AssertionNode() || LookNode() || KeepNode() => false,
    AlternationNode(:final nodes) => nodes.every(_canRepeat),
    _ => true,
  };

  Node _repeat(Node body, _Quantifier quantifier) {
    final (:min, :max, :isLazy, :isPossessive) = quantifier;
    if (min == 1 && max == 1) return body;
    Node result = RepeatNode(body, min: min, max: max, isLazy: isLazy);
    if (body case final RepeatNode inner) {
      final innerKind = _kind(inner.min, inner.max, isLazy: inner.isLazy);
      final kind = _kind(min, max, isLazy: isLazy);
      if (innerKind != null && kind != null) {
        result = switch (_kNested[innerKind][kind]) {
          'inner' => inner,
          '*' => RepeatNode(inner.body, min: 0, max: null),
          '+' => RepeatNode(inner.body, min: 1, max: null),
          '??' => RepeatNode(inner.body, min: 0, max: 1, isLazy: true),
          '*?' => RepeatNode(inner.body, min: 0, max: null, isLazy: true),
          '+ ??' => RepeatNode(
            RepeatNode(inner.body, min: 1, max: null),
            min: 0,
            max: 1,
            isLazy: true,
          ),
          _ => result,
        };
      } else if (min == max && inner.min == inner.max) {
        if (min * inner.min > 0x7fffffff) {
          _fail('too big number for repeat range');
        }
        result = RepeatNode(
          inner.body,
          min: min * inner.min,
          max: min * inner.min,
        );
      } else if ((innerKind == 1 || innerKind == 2) &&
          max != null &&
          max > 1 &&
          !isLazy) {
        // One time takes as much as several.
        result = RepeatNode(inner, min: min, max: min == 0 ? 1 : min);
      }
    }
    return isPossessive ? AtomicNode(result) : result;
  }

  static int? _kind(int min, int? max, {required bool isLazy}) {
    final kind = switch ((min, max)) {
      (0, 1) => 0,
      (0, null) => 1,
      (1, null) => 2,
      _ => null,
    };
    return kind == null || !isLazy ? kind : kind + 3;
  }

  // -------------------------------------------------------------------- Items

  Node _item(_Options options) {
    final c = _source[_at++];
    switch (c) {
      case 0x28: // (
        return _group(options);
      case 0x5b: // [
        return _classNode(options);
      case 0x5c: // \
        return _escape(options);
      case 0x2e: // .
        return SetNode(options.dotAll ? CharSet.any : _notLineBreak);
      case 0x5e: // ^
        return const AssertionNode(.lineStart);
      case 0x24: // $
        return const AssertionNode(.lineEnd);
      case 0x2a || 0x2b || 0x3f: // * + ?
        _fail('target of repeat operator is not specified');
      case 0x7b: // {
        _at--;
        if (_interval() != null) {
          _fail('target of repeat operator is not specified');
        }
        _at++;
    }
    return TextNode([c], ignoreCase: options.ignoreCase);
  }

  Node _group(_Options options) {
    if (_isAtEnd) _fail('end pattern with unmatched parenthesis');
    if (_next == _c('*')) _fail('callouts are not supported');
    if (!_skipIf('?')) return _capture(options, null);
    if (_isAtEnd) _fail('end pattern in group');
    final c = _source[_at++];
    switch (c) {
      case 0x3a: // :
        return _body(options);
      case 0x3d: // =
        return LookNode(_body(options), isBehind: false, isNegative: false);
      case 0x21: // !
        return LookNode(_body(options), isBehind: false, isNegative: true);
      case 0x3e: // >
        return AtomicNode(_body(options));
      case 0x27: // '
        return _capture(options, _newName(0x27));
      case 0x3c: // <
        if (_skipIf('=')) {
          return LookNode(_body(options), isBehind: true, isNegative: false);
        }
        if (_skipIf('!')) {
          return LookNode(_body(options), isBehind: true, isNegative: true);
        }
        return _capture(options, _newName(_c('>')));
      case 0x7e: // ~
        return _absent(options);
      case 0x28: // (
        return _condition(options);
      case 0x7b: // {
        _fail('callouts are not supported');
      case _:
        _at--;
        return _optionGroup(options);
    }
  }

  /// Reads the rest of a group with its parenthesis.
  Node _body(_Options options) {
    final result = _alternation(options);
    _close();
    return result;
  }

  void _close() {
    if (!_skipIf(')')) _fail('end pattern with unmatched parenthesis');
  }

  Node _capture(_Options options, String? name) {
    final index = ++_groupCount;
    if (index > _kMaxGroups) _fail('too many captures');
    if (name != null) (_names[name] ??= []).add(index);
    _open.add(index);
    final body = _body(options);
    _open.remove(index);
    return _groups[index] = GroupNode(index, body);
  }

  Node _absent(_Options options) {
    if (_isAtEnd) _fail('end pattern in group');
    if (!_skipIf('|')) {
      final absent = _oneOf(_branches(options, wrapsFirst: true));
      _close();
      return AbsentNode(absent, null);
    }
    if (_isAtEnd) _fail('end pattern in group');
    if (_skipIf(')')) return const AbsentLimitNode(null);
    final branches = _branches(options, wrapsFirst: true);
    _close();
    return branches.length == 1
        ? AbsentLimitNode(branches.single)
        : AbsentNode(branches.first, _oneOf(branches.sublist(1)));
  }

  Node _condition(_Options options) {
    if (_isAtEnd || _peek(1) == -1) _fail('end pattern in group');
    final c = _next;
    if (c == _c('*') || (c == _c('?') && _peek(1) == _c('{'))) {
      _fail('callouts are not supported');
    }
    Node? check;
    if (c == _c('<') || c == 0x27) {
      _at++;
      check = _groupCheck(_reference(c == 0x27 ? c : _c('>')));
      _close();
    } else if (_isDigit(c) || c == _c('-') || c == _c('+')) {
      final start = _at;
      _Reference? reference;
      try {
        reference = _reference(_c(')'));
      } on FormatException {
        _at = start;
      }
      if (reference != null) check = _groupCheck(reference);
    }
    final condition = check ?? _body(options);
    if (_isAtEnd) _fail('end pattern in group');
    if (_skipIf(')')) {
      return check ?? _fail('invalid if-else syntax');
    }
    final hasThen = !_skipIf('|');
    final branches = _branches(options, wrapsFirst: true);
    _close();
    if (!hasThen) {
      return ConditionNode(condition, const TextNode([]), _oneOf(branches));
    }
    final [then, ...others] = branches;
    return ConditionNode(
      condition,
      then,
      others.isEmpty ? const TextNode([]) : _oneOf(others),
    );
  }

  GroupCheckNode _groupCheck(_Reference reference) =>
      GroupCheckNode(_withoutOpen(_referenced(reference)));

  /// What [body] is in Oniguruma, which keeps the options around it.
  Node _withOptions(Node body) {
    _strings.remove(body);
    return _wrapped(body);
  }

  Node _optionGroup(_Options options) {
    if (_next == _c(')')) _fail('undefined group option');
    var on = true;
    while (true) {
      if (_isAtEnd) _fail('end pattern in group');
      final c = _source[_at++];
      switch (c) {
        case 0x29: // )
          // It holds up to the end of the group around it, over each `|`.
          return _withOptions(_alternation(options));
        case 0x3a: // :
          return _withOptions(_body(options));
        case 0x2d: // -
          on = false;
        case 0x69 || 0x6d || 0x78 || 0x57 || 0x44 || 0x53 || 0x50: // imxWDSP
          options = options.with_(c, on: on);
        case 0x79: // y
          if (!on ||
              !_skipIf('{') ||
              !(_skipIf('g') || _skipIf('w')) ||
              !_skipIf('}')) {
            _fail('undefined group option');
          }
        case 0x43 || 0x49 || 0x4c: // CIL
          _fail('the options C, I and L are not supported');
        case _:
          _fail('undefined group option');
      }
    }
  }

  // --------------------------------------------------------------- References

  /// Reads the name of a new group, up to [end].
  String _newName(int end) {
    final name = _name(end);
    // Oniguruma lets any sign follow, and the grammar for Razor has a `-`.
    if (_isDigit(name.codeUnitAt(0)) || !_startsWord(name)) {
      _fail('invalid group name <$name>');
    }
    return name;
  }

  static bool _startsWord(String text) =>
      Unicode.word.contains(text.runes.first);

  static bool _isWord(String text) => text.runes.every(Unicode.word.contains);

  String _name(int end) {
    final start = _at;
    while (!_isAtEnd && _next != end && _next != _c(')')) {
      _at++;
    }
    final name = String.fromCharCodes(_source, start, _at);
    if (_next != end) _fail('invalid group name <$name>');
    _at++;
    if (name.isEmpty) _fail('group name is empty');
    return name;
  }

  static final _numbered = RegExp(r'^([-+]?)([0-9]+)(?:([-+])([0-9]+))?$');
  static final _leveled = RegExp(r'^(.*[^-+])([-+])([0-9]+)$', dotAll: true);

  /// Reads a reference to a group, up to [end].
  _Reference _reference(int end, {bool withLevel = true}) {
    final name = _name(end);
    int number(String digits) {
      final result = int.tryParse(digits) ?? 0x80000000;
      return result > 0x7fffffff ? _fail('too big number') : result;
    }

    if (_numbered.firstMatch(name) case final match?
        when withLevel || match[3] == null) {
      final sign = match[1]!;
      final value = number(match[2]!);
      if (sign.isNotEmpty && value == 0) _fail('invalid group name <$name>');
      final level = match[4];
      return (
        number: switch (sign) {
          '-' => _groupCount + 1 - value,
          '+' => _groupCount + value,
          _ => value,
        },
        isRelative: sign.isNotEmpty,
        name: name,
        level: level == null
            ? null
            : number(level) * (match[3] == '-' ? -1 : 1),
      );
    }
    if (!withLevel) {
      if (!_startsWord(name)) _fail('invalid group name <$name>');
      return (number: null, isRelative: false, name: name, level: null);
    }
    var text = name;
    int? level;
    if (_leveled.firstMatch(name) case final match?) {
      text = match[1]!;
      level = number(match[3]!) * (match[2] == '-' ? -1 : 1);
    }
    if (_isDigit(text.codeUnitAt(0)) || !_isWord(text)) {
      _fail('invalid group name <$name>');
    }
    return (number: null, isRelative: false, name: text, level: level);
  }

  /// The groups that [reference] means so far.
  List<int> _referenced(_Reference reference) {
    final (:number, :name, isRelative: _, :level) = reference;
    if (level != null) _fail('levels of references are not supported');
    if (number == null) {
      return [...?_names[name]].isEmpty
          ? _fail('undefined name <$name> reference')
          : [..._names[name]!];
    }
    if (number <= 0) _fail('invalid backref number/name');
    if (number > _highestBackreference) _highestBackreference = number;
    return [number];
  }

  /// Within a group Oniguruma does not know the group, also when it has matched
  /// before, as the second time in `(a|b\1)+`.
  List<int> _withoutOpen(List<int> groups) => [
    for (final group in groups)
      if (!_open.contains(group)) group,
  ];

  // ------------------------------------------------------------------ Escapes

  Node _escape(_Options options) {
    if (_isAtEnd) _fail('end pattern at escape');
    final c = _source[_at];
    if (_typeSet(c, options) case final set?) {
      _at++;
      return SetNode(set);
    }
    if (c == _c('p') || c == _c('P')) {
      if (_peek(1) == _c('{')) {
        _at++;
        return SetNode(_property(c, options));
      }
    }
    if (_isDigit(c)) {
      if (_numberedBackreference(options) case final node?) return node;
    }
    final isAsciiWord = options.asciiWord || options.asciiPosix;
    Node? result;
    switch (c) {
      case 0x62: // b
        result = AssertionNode(
          isAsciiWord ? .asciiWordBoundary : .wordBoundary,
        );
      case 0x42: // B
        result = AssertionNode(
          isAsciiWord ? .noAsciiWordBoundary : .noWordBoundary,
        );
      case 0x41: // A
        result = const AssertionNode(.textStart);
      case 0x5a: // Z
        result = const AssertionNode(.textEndOrLastLineBreak);
      case 0x7a: // z
        result = const AssertionNode(.textEnd);
      case 0x47: // G
        result = const AssertionNode(.searchStart);
      case 0x4b: // K
        result = const KeepNode();
      case 0x4e: // N
        result = SetNode(_notLineBreak);
      case 0x4f: // O
        result = SetNode(CharSet.any);
      case 0x52: // R
        result = _lineBreak;
      case 0x58 || 0x79 || 0x59: // X y Y
        _fail('text segments are not supported');
      case 0x6b || 0x67: // k g
        final open = _peek(1);
        if (open != _c('<') && open != 0x27) break;
        _at += 2;
        final end = open == 0x27 ? open : _c('>');
        if (c == _c('g')) {
          final call = CallNode();
          _calls.add((call, _reference(end, withLevel: false)));
          return call;
        }
        final reference = _reference(end);
        return _backreference(_referenced(reference), options);
    }
    if (result != null) {
      _at++;
      return result;
    }
    final start = _at;
    // Oniguruma takes these two bytes, which are in no text.
    if (_rawByte() case 0xfe || 0xff) return SetNode(CharSet.empty);
    _at = start;
    final codePoints = _escapedText();
    return codePoints.any((codePoint) => codePoint > kMaxCodePoint)
        ? SetNode(CharSet.empty)
        : TextNode(codePoints, ignoreCase: options.ignoreCase);
  }

  static final _lineBreak = AtomicNode(
    AlternationNode([
      const TextNode([0x0d, 0x0a]),
      SetNode(CharSet([(0x0a, 0x0d), (0x85, 0x85), (0x2028, 0x2029)])),
    ]),
  );

  /// Reads `\1` and the like. Null if the digits are an octal number.
  Node? _numberedBackreference(_Options options) {
    final start = _at;
    final number = _next == 0x30 ? null : _decimal();
    if (number != null && (number <= 9 || number <= _groupCount)) {
      if (number > _highestBackreference) _highestBackreference = number;
      return _backreference([number], options);
    }
    _at = start;
    return null;
  }

  BackreferenceNode _backreference(List<int> groups, _Options options) =>
      BackreferenceNode(
        _withoutOpen(groups),
        ignoreCase: options.ignoreCase,
        isWithin: groups.any((group) => _groups[group] == null),
      );

  /// The set that `\w`, `\d`, `\s`, `\h` and their opposites stand for.
  CharSet? _typeSet(int c, _Options options) => switch (c) {
    0x77 => _word(options),
    0x57 => ~_word(options),
    0x64 => _digit(options),
    0x44 => ~_digit(options),
    0x73 => _space(options),
    0x53 => ~_space(options),
    0x68 => Unicode.hexDigit,
    0x48 => ~Unicode.hexDigit,
    _ => null,
  };

  static CharSet _ascii(CharSet set, {required bool only}) =>
      only ? set & CharSet.range(0, 0x7f) : set;

  CharSet _word(_Options options) =>
      _ascii(Unicode.word, only: options.asciiWord || options.asciiPosix);

  CharSet _digit(_Options options) =>
      _ascii(Unicode.digit, only: options.asciiDigit || options.asciiPosix);

  CharSet _space(_Options options) =>
      _ascii(Unicode.space, only: options.asciiSpace || options.asciiPosix);

  /// The set [name] with those of its letters that the options leave.
  CharSet? _named(String name, _Options options) {
    final set = Unicode.property(name);
    if (set == null) return null;
    final isAscii = switch (Unicode.keyOf(name)) {
      'word' => options.asciiWord || options.asciiPosix,
      'digit' => options.asciiDigit || options.asciiPosix,
      'space' => options.asciiSpace || options.asciiPosix,
      final key => options.asciiPosix && _kPosixNames.contains(key),
    };
    return _ascii(set, only: isAscii);
  }

  /// Reads `{Name}` or `{^Name}` after `\p` or, with [letter], `\P`.
  CharSet _property(int letter, _Options options) {
    _at++;
    final isNegative = _skipIf('^') != (letter == _c('P'));
    final end = _source.indexOf(_c('}'), _at);
    if (end < 0) _fail('invalid character property name {}');
    final name = String.fromCharCodes(_source, _at, end);
    _at = end + 1;
    final set =
        _named(name, options) ??
        _fail('invalid character property name {$name}');
    return isNegative ? ~set : set;
  }

  /// Reads an escape that stands for one or more code points, from the letter
  /// after the backslash.
  List<int> _escapedText() {
    if (_rawByte() case final byte?) return [_rawCodePoint(byte)];
    if (_codePoints() case final items?) {
      return [
        for (final (first, last) in items)
          last == null ? _checked(first) : _fail('invalid code point value'),
      ];
    }
    return [_escapedValue()];
  }

  /// Reads the byte of `\x41` or of an octal number such as `\101`.
  int? _rawByte({bool isInClass = false}) {
    final c = _next;
    if (c >= 0x30 && c <= 0x37) {
      var value = 0;
      for (var i = 0; i < 3 && _next >= 0x30 && _next <= 0x37; i++) {
        value = value * 8 + _source[_at++] - 0x30;
      }
      if (value > 0xff && isInClass) _fail('too big number');
      // Outside of a class, Oniguruma keeps one byte of `\400`.
      return value & 0xff;
    }
    if (c != _c('x') || _peek(1) == -1 || _peek(1) == _c('{')) return null;
    _at++;
    return _hexadecimal(2) ?? 0;
  }

  /// Whether no character begins with [byte] in UTF-8.
  static bool _isStrayByte(int byte) =>
      byte >= 0x80 && (byte < 0xc0 || byte >= 0xfe);

  /// Joins [first] with the bytes that follow it to a code point in UTF-8.
  int _rawCodePoint(int first) {
    if (first < 0x80) return first;
    final (length, start) = switch (first) {
      >= 0xc2 && < 0xe0 => (2, first & 0x1f),
      >= 0xe0 && < 0xf0 => (3, first & 0x0f),
      >= 0xf0 && < 0xf5 => (4, first & 0x07),
      _ => _fail('invalid code point value'),
    };
    var value = start;
    for (var i = 1; i < length; i++) {
      final byte = _skipIf(r'\') ? _rawByte() : null;
      if (byte == null) _fail('too short multibyte code string');
      if (byte & 0xc0 != 0x80) _fail('invalid code point value');
      value = value << 6 | byte & 0x3f;
    }
    return _checked(value);
  }

  /// Oniguruma takes what has four bytes in UTF-8, also behind the last code point
  /// of Unicode, and what is half of a character in a string.
  int _checked(int codePoint) =>
      codePoint > _kMaxValid ? _fail('invalid code point value') : codePoint;

  int? _hexadecimal(int most) {
    int? result;
    for (var i = 0; i < most; i++) {
      final digit = _hexValue(_next);
      if (digit == null) break;
      result = (result ?? 0) * 16 + digit;
      _at++;
    }
    return result;
  }

  static int? _hexValue(int c) => switch (c) {
    >= 0x30 && <= 0x39 => c - 0x30,
    >= 0x41 && <= 0x46 => c - 0x41 + 10,
    >= 0x61 && <= 0x66 => c - 0x61 + 10,
    _ => null,
  };

  /// Reads `\x{41}`, `\x{41 42 50-59}`, `\o{101}` or `\u0041`: the code points,
  /// each with the end of its range if it has one. Null and nothing read if it is
  /// something else.
  List<(int, int?)>? _codePoints() {
    final c = _next;
    if (c == _c('u') && _peek(1) != -1) {
      final start = ++_at;
      final value = _hexadecimal(4);
      if (_at - start < 4) _fail('invalid code point value');
      return [(_checked(value!), null)];
    }
    if ((c != _c('x') && c != _c('o')) || _peek(1) != _c('{')) return null;
    final start = _at;
    _at += 2;
    final isOctal = c == _c('o');
    int? number() {
      final from = _at;
      int? value;
      while (true) {
        final digit = _hexValue(_next);
        if (digit == null || (isOctal && digit > 9)) break;
        if (isOctal && digit > 7) _fail('too long wide-char value');
        value = (value ?? 0) * (isOctal ? 8 : 16) + digit;
        if (++_at - from > (isOctal ? 11 : 8)) {
          _fail('too long wide-char value');
        }
      }
      return value;
    }

    bool skipSpace() {
      final from = _at;
      while (_next == 0x20 || _next == 0x0a) {
        _at++;
      }
      return _at > from;
    }

    final first = number();
    if (first == null) {
      _at = start;
      return null;
    }
    final result = <(int, int?)>[(first, null)];
    while (!_skipIf('}')) {
      final hasSpace = skipSpace();
      if (_skipIf('-')) {
        skipSpace();
        final (from, to) = result.last;
        if (to != null) _fail('invalid code point value');
        result.last = (from, number() ?? _fail('invalid code point value'));
      } else {
        if (!hasSpace) _fail('invalid code point value');
        // Behind several, there may be space at the end.
        if (_next == _c('}') &&
            (result.length > 1 || result.single.$2 != null)) {
          continue;
        }
        final next = number() ?? _fail('invalid code point value');
        result.add((next, null));
      }
    }
    return result;
  }

  /// The character that a letter stands for behind a `\`.
  static int? _escapedValueOf(int letter) => switch (letter) {
    0x6e => 0x0a, // n
    0x74 => 0x09, // t
    0x72 => 0x0d, // r
    0x66 => 0x0c, // f
    0x61 => 0x07, // a
    0x62 => 0x08, // b
    0x76 => 0x0b, // v
    0x65 => 0x1b, // e
    _ => null,
  };

  /// Reads `\n`, `\cx` and the like, or a letter that stands for itself.
  int _escapedValue() {
    final c = _source[_at++];
    if (_escapedValueOf(c) case final value?) return value;
    switch (c) {
      case 0x4d: // M
        if (_isAtEnd) _fail('end pattern at meta');
        if (!_skipIf('-')) _fail('invalid meta-code syntax');
        if (_isAtEnd) _fail('end pattern at meta');
        return _modified() & 0xff | 0x80;
      case 0x43: // C
        if (_isAtEnd) _fail('end pattern at control');
        if (!_skipIf('-')) _fail('invalid control-code syntax');
        return _control();
      case 0x63: // c
        return _control();
      case _:
        return c;
    }
  }

  int _control() {
    if (_isAtEnd) _fail('end pattern at control');
    return _skipIf('?') ? 0x7f : _modified() & 0x9f;
  }

  int _modified() {
    if (!_skipIf(r'\')) return _source[_at++];
    if (_isAtEnd) _fail('end pattern at escape');
    return _escapedValue();
  }

  // ------------------------------------------------------------------ Classes

  Node _classNode(_Options options) {
    final (:set, :isNegative, :hasAllBytes) = _class(options);
    final closed = options.ignoreCase ? CaseFolding.close(set) : set;
    if (isNegative) {
      // `[^\x80-\xff]` matches ASCII only, but `[^é\x80-\xff]` all others, too.
      final onlyAscii = hasAllBytes && !closed.hasAnyOf(0x80, kMaxCodePoint);
      return SetNode(_ascii(~closed, only: onlyAscii));
    }
    if (!options.ignoreCase) return SetNode(closed);
    final several = [
      for (final text in CaseFolding.several(closed))
        TextNode(text.runes.toList(), ignoreCase: true),
    ];
    final node = SetNode(closed);
    return several.isEmpty ? node : AlternationNode([node, ...several]);
  }

  /// Reads a class after its bracket.
  ({CharSet set, bool isNegative, bool hasAllBytes}) _class(_Options options) {
    if (++_depth > _kMaxDepth) _fail('parse depth limit over');
    final isNegative = _skipIf('^');
    final content = _ClassContent(_fail);
    var isFirst = true;
    while (true) {
      if (_isAtEnd) _fail('premature end of char-class');
      final c = _source[_at++];
      switch (c) {
        case 0x5d when !isFirst || !_hasClassEnd(): // ]
          if (isFirst) _fail('empty char-class');
          _depth--;
          return (
            set: content.close(),
            isNegative: isNegative,
            hasAllBytes: content.hasAllBytes,
          );
        case 0x2d: // -
          final endsPart =
              _next == _c(']') || (_next == _c('&') && _peek(1) == _c('&'));
          content.addDash(isLast: endsPart);
        case 0x5b: // [
          if (_next == _c(':') && _hasPosixEnd()) {
            if (_posixBracket(options) case final set?) {
              content.addSet(set);
            } else {
              content.add(c);
            }
          } else {
            final (:set, :isNegative, hasAllBytes: _) = _class(options);
            content.addClass(isNegative ? ~set : set);
          }
        case 0x26 when _skipIf('&'): // &
          content.intersect();
        case 0x5c: // \
          if (_isAtEnd) _fail('end pattern at escape');
          _classEscape(content, options);
        case _:
          content.add(c);
      }
      isFirst = false;
    }
  }

  void _classEscape(_ClassContent content, _Options options) {
    final c = _next;
    if (_typeSet(c, options) case final set?) {
      _at++;
      content.addSet(set);
    } else if ((c == _c('p') || c == _c('P')) && _peek(1) == _c('{')) {
      _at++;
      content.addSet(_property(c, options));
    } else if (_rawByte(isInClass: true) case final byte?) {
      _isStrayByte(byte)
          ? content.add(byte, isStrayByte: true)
          : content.add(_rawCodePoint(byte));
    } else if (_codePoints() case final items?) {
      if (content.isInRange && items.first.$2 != null) {
        _fail('invalid code point value');
      }
      for (final (first, last) in items) {
        content.add(first);
        if (last != null) {
          content
            ..addDash(isLast: false)
            ..add(last);
        }
      }
    } else {
      content.add(_escapedValue());
    }
  }

  /// Whether there is another `]`, so that one at the start stands for itself.
  bool _hasClassEnd() {
    for (var i = _at; i < _source.length; i++) {
      if (_source[i] == _c(r'\')) {
        i++;
      } else if (_source[i] == _c(']')) {
        return true;
      }
    }
    return false;
  }

  /// Whether `:]` comes before the next `]`.
  bool _hasPosixEnd() {
    for (var i = _at + 1; i < _source.length; i++) {
      final c = _source[i];
      if (c == _c(r'\')) {
        i++;
      } else if (c == _c(':') &&
          i + 1 < _source.length &&
          _source[i + 1] == _c(']')) {
        return true;
      } else if (c == _c(']')) {
        return false;
      }
    }
    return false;
  }

  /// Reads `:alpha:]` or `:^alpha:]`. Null and nothing read if the bracket stands
  /// for itself.
  CharSet? _posixBracket(_Options options) {
    final start = _at++;
    final isNegative = _skipIf('^');
    for (final name in _kPosixNames) {
      final end = _at + name.length;
      if (end > _source.length ||
          String.fromCharCodes(_source, _at, end) != name) {
        continue;
      }
      _at = end;
      if (!_skipIf(':') || !_skipIf(']')) {
        _fail('invalid POSIX bracket type');
      }
      final set = _named(name, options)!;
      return isNegative ? ~set : set;
    }
    var length = 0;
    while (!_isAtEnd && _next != _c(':') && _next != _c(']') && length <= 20) {
      _at++;
      length++;
    }
    if (length <= 20 && _next == _c(':') && _peek(1) == _c(']')) {
      _fail('invalid POSIX bracket type');
    }
    _at = start;
    return null;
  }
}

enum _ClassState { start, value, range, complete }

/// What a class has so far.
class _ClassContent(final Never Function(String) _fail) {
  final List<(int, int)> _ranges = [];

  /// Whether the next code point ends a range.
  bool get isInRange => _state == .range;

  CharSet _sets = CharSet.empty;

  /// What stands before the last `&&`.
  CharSet? _before;

  _ClassState _state = .start;

  /// The last code point, which can still be the start of a range. Null after a
  /// set.
  int? _last;

  /// Whether [_last] is a byte that is no character.
  bool _isLastStray = false;

  /// Whether it has a range such as `\x80-\xff`, with every byte that begins a
  /// character of several.
  bool hasAllBytes = false;

  /// Adds a code point, or with [isStrayByte] a byte that begins no character:
  /// `[\x80-\xff]` is valid and matches nothing, `[\x00-\xff]` all of ASCII.
  void add(int codePoint, {bool isStrayByte = false}) {
    if (_state == .range) {
      final first = _last!;
      if (first > codePoint) _fail('empty range in char class');
      _state = .complete;
      if (isStrayByte && (first < 0x80 || _isLastStray)) {
        if (first < 0x80) _ranges.add((first, 0x7f));
        if (first < 0xc0 && codePoint >= 0xfe) hasAllBytes = true;
        return;
      }
      _addRange(first, codePoint);
      return;
    }
    if (codePoint > _kMaxValid) _fail('invalid code point value');
    _flush();
    _state = .value;
    _last = codePoint;
    _isLastStray = isStrayByte;
  }

  /// Adds what stands for a set of its own, such as `\w`.
  void addSet(CharSet set) {
    if (_state == .range) _fail('char-class value at end of range');
    _flush();
    _sets |= set;
    _state = .value;
    _last = null;
    _isLastStray = false;
  }

  /// Adds a class within this one.
  void addClass(CharSet set) {
    // Of `[a-[b]]` Oniguruma forgets the `a` and the `-`.
    if (_state != .range) _flush();
    _sets |= set;
    _state = .complete;
  }

  static const _dash = 0x2d;

  /// Adds a `-`, which begins a range or stands for itself. [isLast] says that
  /// nothing follows it.
  void addDash({required bool isLast}) {
    if (_state == .value && !isLast) {
      if (_last == null) _fail('unmatched range specifier in char-class');
      _state = .range;
    } else {
      add(_dash);
    }
  }

  void intersect() {
    _before = close();
    _ranges.clear();
    hasAllBytes = false;
    _sets = CharSet.empty;
    _state = .start;
  }

  CharSet close() {
    _flush();
    final result = CharSet(_ranges) | _sets;
    return switch (_before) {
      null => result,
      final before => before & result,
    };
  }

  void _addRange(int first, int last) {
    if (first > kMaxCodePoint) return;
    _ranges.add((first, last > kMaxCodePoint ? kMaxCodePoint : last));
  }

  void _flush() {
    if (_state != .value || _isLastStray) return;
    if (_last case final last?) _addRange(last, last);
  }
}
