import 'dart:math' as math;
import 'dart:typed_data';

import 'char_code.dart';
import 'extpath.dart';
import 'path.dart';
import 'platform.dart';
import 'strings.dart';

/// A pattern for paths. It supports a subset of glob patterns:
/// * `*` to match zero or more characters in a path segment
/// * `?` to match on one character in a path segment
/// * `**` to match any number of path segments, including none
/// * `{}` to group conditions (e.g. `*.{ts,js}` matches all TypeScript and
///   JavaScript files)
/// * `[]` to declare a range of characters to match in a path segment (e.g.,
///   `example.[0-9]` to match on `example.0`, `example.1`, …)
/// * `[!...]` to negate a range of characters to match in a path segment
///   (e.g., `example.[!0-9]` to match on `example.a`, `example.b`, but not
///   `example.0`)
///
/// A `/` in the pattern also stands for a `\` of the path. Only on Linux and
/// macOS it does not in a plain path such as `folder/file.txt` or
/// `**/folder/file.txt`.
///
/// Keep an object that is used again: it keeps what it made of the pattern.
class GlobPattern(
  final String pattern, {

  /// The folder in which [pattern] starts. Without one the pattern is for the
  /// whole path.
  ///
  /// With `/home/work/folder`, the pattern `*.js` matches
  /// `/home/work/folder/index.js`.
  final String? base,
}) {
  late final _Matcher _matcher = _parse(pattern, ignoreCase: false);
  late final _Matcher _matcherIgnoringCase = _parse(pattern, ignoreCase: true);

  GlobPattern? _normalized;

  /// The same with [base] as the paths of the user's system are written.
  GlobPattern get normalized {
    final base = this.base;
    if (base == null) {
      return this;
    }
    final normalizedBase = PathStyle.platform.normalize(base);
    if (normalizedBase == base) {
      return this;
    }
    // Another system can be set later.
    if (_normalized case final normalized?
        when normalized.base == normalizedBase) {
      return normalized;
    }
    return _normalized = GlobPattern(pattern, base: normalizedBase);
  }

  /// Whether the pattern matches the whole [path].
  ///
  /// Without [ignoreCase] the case matters in the pattern, and in [base] only
  /// on Linux.
  bool matches(String path, {bool? ignoreCase}) {
    if (base case final base?) {
      if (!isEqualOrParent(
        path,
        base,
        ignoreCase: ignoreCase ?? operatingSystem != .linux,
      )) {
        return false;
      }
      // The base may end in a separator, or be longer than the path if it has
      // a `..`.
      path = ltrim(
        path.substring(math.min(base.length, path.length)),
        PathStyle.platform.separator,
      );
    }
    final matcher = ignoreCase ?? false ? _matcherIgnoringCase : _matcher;
    return matcher(path);
  }

  @override
  String toString() => base == null ? pattern : '$base: $pattern';
}

typedef _Matcher = bool Function(String path);

/// Splits [pattern] at each [separator] outside of braces and brackets. What
/// is empty at the end is left out.
List<String> splitGlobAware(String pattern, String separator) {
  final segments = <String>[];
  final separatorCode = separator.codeUnitAt(0);
  var inBraces = false;
  var inBrackets = false;
  var start = 0;
  for (var i = 0; i < pattern.length; i++) {
    switch (pattern.codeUnitAt(i)) {
      case final code when code == separatorCode && !inBraces && !inBrackets:
        segments.add(pattern.substring(start, i));
        start = i + 1;
      case CharCode.openCurlyBrace:
        inBraces = true;
      case CharCode.closeCurlyBrace:
        inBraces = false;
      case CharCode.openSquareBracket:
        inBrackets = true;
      case CharCode.closeSquareBracket:
        inBrackets = false;
    }
  }
  if (start < pattern.length) {
    segments.add(pattern.substring(start));
  }
  return segments;
}

// Patterns for which a comparison of texts is enough
final _anyFileWithEnd = RegExp(r'^\*\*/\*\.[\w.-]+$'); // **/*.something
final _anyFileWithOneEnd = RegExp(
  r'^\*\*/\*\.\{([\w.-]+(,[\w.-]+)*)\}$', // **/*.{something,else}
);
final _anyWithName = RegExp(r'^\*\*/([\w.-]+)/?$'); // **/something
final _severalOfThese = RegExp(
  // {**/*.something,**/*.else} or {**/package.json,**/project.json}
  r'^\{\*\*/\*?[\w.-]+/?(,\*\*/\*?[\w.-]+/?)*\}$',
);
final _anyWithPathEnd = RegExp(r'^\*\*((/[\w.-]+)+)/?$'); // **/something/else
final _path = RegExp(r'^([\w.-]+(/[\w.-]+)*)/?$'); // something/else
final _metacharacters = RegExp(r'[*?{}[\]]');

_Matcher _parse(String pattern, {required bool ignoreCase}) {
  pattern = pattern.trim();
  if (pattern.isEmpty) {
    return (path) => false;
  }

  bool endsWith(String path, String end) =>
      ignoreCase ? endsWithIgnoreCase(path, end) : path.endsWith(end);

  /// Whether [path] is [end] or ends with a separator and [end].
  bool endsWithPath(
    String path,
    String end,
    bool Function(int code) isSeparator,
  ) =>
      endsWith(path, end) &&
      (path.length == end.length ||
          isSeparator(path.codeUnitAt(path.length - end.length - 1)));

  if (_anyFileWithEnd.hasMatch(pattern)) {
    final end = pattern.substring('**/*'.length);
    return (path) => endsWith(path, end);
  }
  // Upstream has an expression for these, and so a limit for their length.
  if (_anyFileWithOneEnd.firstMatch(pattern) case final match?
      when pattern.length < _Program._maxLength ~/ 4) {
    final ends = [for (final end in match[1]!.split(',')) '.$end'];
    return (path) => ends.any(
      (end) => ignoreCase ? _endsWithFolded(path, end) : path.endsWith(end),
    );
  }
  if (_anyWithName.firstMatch(pattern) case final match?) {
    final name = match[1]!;
    return (path) => endsWithPath(path, name, _isSeparator);
  }
  if (_severalOfThese.hasMatch(pattern)) {
    final matchers = [
      for (final part in pattern.substring(1, pattern.length - 1).split(','))
        _parse(part, ignoreCase: ignoreCase),
    ];
    return (path) => matchers.any((matches) => matches(path));
  }
  if (_anyWithPathEnd.firstMatch(pattern) case final match?) {
    final end = match[1]!.substring(1);
    final windowsEnd = end.replaceAll('/', r'\');
    // The system is asked each time, because it can be set later.
    return (path) =>
        endsWithPath(path, end, (code) => code == CharCode.slash) ||
        isWindows &&
            endsWithPath(
              path,
              windowsEnd,
              (code) => code == CharCode.backslash,
            );
  }
  if (_path.firstMatch(pattern) case final match?) {
    final target = match[1]!;
    final windowsTarget = target.replaceAll('/', r'\');
    return (path) =>
        equals(path, target, ignoreCase: ignoreCase) ||
        isWindows && equals(path, windowsTarget, ignoreCase: ignoreCase);
  }
  if (!pattern.contains(_metacharacters)) {
    return _parseLiterals([pattern], ignoreCase: ignoreCase);
  }
  if (pattern.startsWith('{') &&
      pattern.endsWith('}') &&
      !pattern.substring(1, pattern.length - 1).contains(_metacharacters)) {
    final choices = splitGlobAware(
      pattern.substring(1, pattern.length - 1),
      ',',
    );
    return _parseLiterals(
      choices.isEmpty ? const [''] : choices,
      ignoreCase: ignoreCase,
    );
  }
  return _Program.compile(pattern, ignoreCase: ignoreCase)?.matches ??
      (path) => false;
}

/// Matches one of the [literals]. A `/` in them also stands for a `\` of the
/// path, but not the other way round, and one at their end does not count.
_Matcher _parseLiterals(List<String> literals, {required bool ignoreCase}) {
  /// The same for all texts that differ only in what does not matter, apart
  /// from a `\` of the pattern.
  String keyOf(String text) => ignoreCase
      ? .fromCharCodes([
          for (final code in text.codeUnits)
            code == CharCode.backslash ? CharCode.slash : _foldCase(code),
        ])
      : text.replaceAll(r'\', '/');

  final targets = <String, List<String>>{};
  for (final literal in literals) {
    final target = literal.endsWith('/')
        ? literal.substring(0, literal.length - 1)
        : literal;
    (targets[keyOf(target)] ??= []).add(target);
  }

  return (path) =>
      targets[keyOf(path)]?.any((target) => _hasBackslashesOf(target, path)) ??
      false;
}

/// Whether [path], which has the length of [target], has a `\` wherever
/// [target] has one.
bool _hasBackslashesOf(String target, String path) {
  for (var i = target.indexOf(r'\'); i != -1; i = target.indexOf(r'\', i + 1)) {
    if (path.codeUnitAt(i) != CharCode.backslash) {
      return false;
    }
  }
  return true;
}

bool _isSeparator(int code) =>
    code == CharCode.slash || code == CharCode.backslash;

/// Two characters are the same without regard to case if this gives the same
/// for both, as in a regular expression of JavaScript with the flag `i`.
int _foldCase(int code) {
  if (code < 128) {
    return isLowerAsciiLetter(code) ? code - 32 : code;
  }
  final upper = String.fromCharCode(code).toUpperCase();
  return upper.length == 1 && upper.codeUnitAt(0) >= 128
      ? upper.codeUnitAt(0)
      : code;
}

/// Whether [path] ends with [end] without regard to case. `endsWithIgnoreCase`
/// also takes the Kelvin sign for a `k`.
bool _endsWithFolded(String path, String end) {
  final start = path.length - end.length;
  if (start < 0) {
    return false;
  }
  for (var i = 0; i < end.length; i++) {
    if (_foldCase(path.codeUnitAt(start + i)) != _foldCase(end.codeUnitAt(i))) {
      return false;
    }
  }
  return true;
}

/// What an instruction of a [_Program] does. Those that take a character go on
/// with the next instruction if it fits.
enum _Op {
  /// Takes the character that is the argument.
  character,

  /// Takes a `/` or a `\`.
  separator,

  /// Takes all but a separator.
  nameCharacter,

  /// Takes all but the end of a line.
  lineCharacter,
  anyCharacter,

  /// Takes a character of the class whose index is the argument.
  characterClass,

  /// Goes on with the next instruction and with the one at the argument.
  split,

  /// Goes on with the instruction at the argument.
  jump,

  /// The end of the pattern.
  end,
}

/// A pattern as a list of instructions.
///
/// [matches] follows all ways through them at the same time, one character of
/// the path after the other. A regular expression that goes back and tries the
/// next way can take a time that nobody waits for. It remembers where each
/// character led, so that the next path only looks it up.
class _Program._({required final bool _ignoreCase}) {
  /// Upstream makes a regular expression of the pattern and gives up when it is
  /// longer than this.
  static const _maxLength = 8192;

  /// The length of the expression that upstream would make.
  int _length = 0;
  bool _isValid = true;

  final List<_Op> _ops = [];
  final List<int> _arguments = [];
  final List<_CharacterClass> _classes = [];

  /// Returns null for a pattern that never matches, because it is too long or
  /// has a range in the wrong order.
  static _Program? compile(String pattern, {required bool ignoreCase}) {
    if (pattern.length > _maxLength) {
      return null;
    }
    final program = _Program._(ignoreCase: ignoreCase)
      .._addPattern(pattern)
      .._add(.end);
    return program._isValid && program._length <= _maxLength ? program : null;
  }

  /// Returns the place of the instruction.
  int _add(_Op op, [int argument = 0]) {
    _ops.add(op);
    _arguments.add(argument);
    return _ops.length - 1;
  }

  void _addPattern(String pattern) {
    // Split up into segments for each slash found
    final segments = splitGlobAware(pattern, '/');
    if (segments.isEmpty) {
      return;
    }

    // Special case where we only have globstars
    if (segments.every((segment) => segment == '**')) {
      _addStar(.lineCharacter);
      _length += '.*'.length;
      return;
    }

    for (final (index, segment) in segments.indexed) {
      if (segment == '**') {
        // if we have more than one globstar after another, just ignore it
        if (index == 0 || segments[index - 1] != '**') {
          _addGlobstar(isLast: index == segments.length - 1);
        }
        continue;
      }

      _addSegment(segment);

      // Tail: Add the slash we had split on if there is more to
      // come and the remaining pattern is not a globstar
      // For example if pattern: some/**/*.js we want the "/" after
      // some to be included to prevent a folder called
      // "something" to match as well.
      if (index < segments.length - 1 &&
          (segments[index + 1] != '**' || index + 2 < segments.length)) {
        _add(.separator);
        _length += r'[/\\]'.length;
      }
    }
  }

  /// Adds any number of characters that fit to [op].
  void _addStar(_Op op) {
    final start = _add(.split);
    _add(op);
    _arguments[start] = _add(.jump, start) + 1;
  }

  void _addGlobstar({required bool isLast}) {
    final start = _add(.split);
    if (isLast) {
      // Any number of these: a separator with or without a name behind it, or
      // a name with a separator behind it
      final choice = _add(.split);
      _add(.separator);
      final behindSeparator = _add(.split, start);
      _add(.nameCharacter);
      _add(.jump, behindSeparator);
      final name = _add(.nameCharacter);
      _arguments[choice] = name;
      _add(.split, name);
      _add(.separator);
      _arguments[start] = _add(.jump, start) + 1;
      _length += r'(?:[/\\]|[^/\\]+[/\\]|[/\\][^/\\]+)*?'.length;
    } else {
      // Nothing, or anything that ends with a separator
      _addStar(.anyCharacter);
      _arguments[start] = _add(.separator) + 1;
      _length += r'(?:[/\\]|[^/\\]+[/\\])*?'.length;
    }
  }

  void _addSegment(String segment) {
    // Where the text after an opening brace or bracket starts. What has no end
    // is left out.
    int? braceStart;
    List<int>? bracket;
    var isNegated = false;
    var previousCharWasStar = false;

    for (var i = 0; i < segment.length; i++) {
      final code = segment.codeUnitAt(i);
      if (braceStart != null && code != CharCode.closeCurlyBrace) {
        continue;
      }

      if (bracket != null &&
          // ] is literally only allowed as first character in brackets to
          // match it
          (code != CharCode.closeSquareBracket ||
              bracket.isEmpty && !isNegated)) {
        if ((code == CharCode.caret || code == CharCode.exclamationMark) &&
            bracket.isEmpty &&
            !isNegated) {
          // negation operator (only valid on first index in bracket)
          isNegated = true;
        } else if (code != CharCode.slash) {
          // glob split matching is not allowed within character ranges
          // see http://man7.org/linux/man-pages/man7/glob.7.html
          bracket.add(code);
        }
        continue;
      }

      if (code == CharCode.asterisk) {
        if (!previousCharWasStar) {
          _addStar(.nameCharacter);
          _length += r'[^/\\]*?'.length;
          previousCharWasStar = true;
        }
        continue;
      }
      previousCharWasStar = false;

      switch (code) {
        case CharCode.openCurlyBrace:
          braceStart = i + 1;
        case CharCode.openSquareBracket:
          bracket = [];
        case CharCode.closeCurlyBrace:
          _addChoices(
            splitGlobAware(segment.substring(braceStart ?? i, i), ','),
          );
          braceStart = null;
        case CharCode.closeSquareBracket:
          _addClass(bracket ?? const [], isNegated: isNegated);
          bracket = null;
          isNegated = false;
        case CharCode.questionMark:
          _add(.nameCharacter);
          _length += r'[^/\\]'.length;
        default:
          _add(.character, _ignoreCase ? _foldCase(code) : code);
          _length += _lengthOf(code);
      }
    }
  }

  void _addChoices(List<String> choices) {
    _length += '(?:)'.length;
    final jumps = <int>[];
    for (final (index, choice) in choices.indexed) {
      if (index == choices.length - 1) {
        _addPattern(choice);
      } else {
        final split = _add(.split);
        _addPattern(choice);
        jumps.add(_add(.jump));
        _arguments[split] = _ops.length;
        _length += '|'.length;
      }
    }
    for (final jump in jumps) {
      _arguments[jump] = _ops.length;
    }
  }

  void _addClass(List<int> codes, {required bool isNegated}) {
    _length += (isNegated ? '[^]' : '[]').length;
    final ranges = <({int from, int to})>[];
    for (var i = 0; i < codes.length; i++) {
      final from = codes[i];
      _length += _lengthOf(from);
      var to = from;
      if (i + 2 < codes.length && codes[i + 1] == CharCode.dash) {
        to = codes[i + 2];
        _length += '-'.length + _lengthOf(to);
        i += 2;
      }
      if (to < from) {
        _isValid = false;
      }
      ranges.add((from: from, to: to));
    }
    _add(.characterClass, _classes.length);
    _classes.add(
      _CharacterClass(ranges, isNegated: isNegated, ignoreCase: _ignoreCase),
    );
  }

  /// The length of a character in a regular expression.
  static int _lengthOf(int code) =>
      RegExp.escape(String.fromCharCode(code)).length;

  // A state is a number. It stands for all places that the program reaches
  // together with some text.
  static const _unknown = 0;

  /// The state of a text with which nothing begins that matches.
  static const _dead = 1;

  /// The state that follows each state with each of the first 128 characters, in
  /// one table for all states.
  Uint16List _next = Uint16List(16 * 128);

  /// The same for the other characters.
  final Map<(int, int), int> _nextOfOthers = {};

  /// The instructions of each state that wait for the next character, in their
  /// order.
  final List<List<int>> _places = [const [], const []];
  final Map<String, int> _states = {'': _dead};
  int _start = _unknown;
  int _knownSteps = 0;

  /// With more the program forgets all states and starts again, because some
  /// patterns have very many. Usual ones have some hundred steps.
  static const _maxKnownSteps = 4096;

  bool matches(String path) {
    if (_start == _unknown) {
      final places = <int>{};
      _reach(0, places);
      _start = _stateOf(places);
    }
    var state = _start;
    var table = _next;
    final length = path.length;
    for (var i = 0; i < length; i++) {
      final code = path.codeUnitAt(i);
      var next = code < 128
          ? table[state * 128 + code]
          : _nextOfOthers[(state, code)] ?? _unknown;
      if (next == _unknown) {
        next = _addStep(state, code);
        table = _next;
      }
      if (next == _dead) {
        return false;
      }
      state = next;
    }
    return _ops[_places[state].last] == .end;
  }

  /// Finds the state after [state] with the character [code].
  int _addStep(int state, int code) {
    final places = <int>{};
    for (final place in _places[state]) {
      if (_fits(place, code)) {
        _reach(place + 1, places);
      }
    }
    if (_knownSteps == _maxKnownSteps) {
      _knownSteps = 0;
      _start = _unknown;
      _states
        ..clear()
        ..[''] = _dead;
      _places.length = 2;
      _next = Uint16List(16 * 128);
      _nextOfOthers.clear();
      return _stateOf(places);
    }
    _knownSteps++;
    final next = _stateOf(places);
    if (code < 128) {
      _next[state * 128 + code] = next;
    } else {
      _nextOfOthers[(state, code)] = next;
    }
    return next;
  }

  int _stateOf(Set<int> reached) {
    final places = [
      for (final place in reached)
        if (_ops[place] != .split && _ops[place] != .jump) place,
    ]..sort();
    return _states.putIfAbsent(String.fromCharCodes(places), () {
      _places.add(places);
      if (_places.length * 128 > _next.length) {
        _next = Uint16List(_next.length * 2)..setAll(0, _next);
      }
      return _places.length - 1;
    });
  }

  /// Whether the instruction at [place] takes the character [code].
  bool _fits(int place, int code) => switch (_ops[place]) {
    .character => _arguments[place] == (_ignoreCase ? _foldCase(code) : code),
    .separator => _isSeparator(code),
    .nameCharacter => !_isSeparator(code),
    .lineCharacter =>
      code != CharCode.lineFeed &&
          code != CharCode.carriageReturn &&
          code != CharCode.lineSeparator &&
          code != CharCode.paragraphSeparator,
    .anyCharacter => true,
    .characterClass => _classes[_arguments[place]].contains(
      _ignoreCase ? _foldCase(code) : code,
    ),
    .split || .jump || .end => false,
  };

  /// Adds the instruction at [place] to [places], and if it takes no character
  /// also those that it leads to.
  void _reach(int place, Set<int> places) {
    while (places.add(place)) {
      switch (_ops[place]) {
        case .jump:
          place = _arguments[place];
        case .split:
          _reach(place + 1, places);
          place = _arguments[place];
        default:
          return;
      }
    }
  }
}

/// The characters between `[` and `]`.
class _CharacterClass(
  final List<({int from, int to})> _ranges, {
  required final bool isNegated,
  required final bool _ignoreCase,
}) {
  /// All characters without regard to case.
  late final Set<int> _folded = {
    for (final (:from, :to) in _ranges)
      for (var code = from; code <= to; code++) _foldCase(code),
  };

  /// [code] comes from [_foldCase] if the case does not matter.
  bool contains(int code) =>
      isNegated !=
      (_ignoreCase
          ? _folded.contains(code)
          : _ranges.any((range) => range.from <= code && code <= range.to));
}
