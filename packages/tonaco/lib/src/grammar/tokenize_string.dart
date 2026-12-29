import '../regex/machine.dart';
import '../regex/scanner.dart';
import '../rule.dart';
import '../utils.dart';
import 'line_state.dart';
import 'scope.dart';

/// A part of a line with the same [scope]. It ends where the next one starts, and
/// the last one with the line.
class const LineToken(final int start, final Scope scope);

/// The tokens of a line, as they are found.
class LineTokens {
  final List<LineToken> _tokens = [];
  int _end = 0;

  /// The next token goes up to [end], where that is further.
  void add(Scope scope, int end) {
    if (_end >= end) return;
    _tokens.add(LineToken(_end, scope));
    _end = end;
  }

  /// All tokens of a line that is [length] long without its end. If it has none,
  /// it is one token with [scope].
  List<LineToken> finish(Scope scope, int length) {
    // That of the end of the line.
    if (_tokens.lastOrNull?.start == length) _tokens.removeLast();
    if (_tokens.isEmpty) _tokens.add(LineToken(0, scope));
    return _tokens;
  }
}

/// Where a rule has begun in this line.
class const _Entry(
  final int at,

  /// The entry of the rule around it. It is null if that began in a line before.
  final _Entry? outer,
);

/// Goes over a line, or over what a group has matched in it, and finds the rules
/// that are at work.
class StringTokenizer._(
  final ScannedLine _line,
  final LineTokens _tokens,

  /// The length of the text that this one goes over.
  final int _length,
  var LineState _state,
  var _Entry? _entry,
  var int _at, {

  /// Whether nothing of the file is before [_at].
  required var bool _isFileStart,

  /// How many of these are around this one.
  required final int _depth,
}) {
  /// Goes over the whole [_line].
  new(
    ScannedLine line,
    LineTokens tokens,
    LineState state, {
    required bool isFirstLine,
  }) : this._(
         line,
         tokens,
         line.text.length,
         state,
         null,
         0,
         isFileStart: isFirstLine,
         depth: 0,
       );

  /// The only place where `\G` matches.
  int? _anchor;

  /// The most groups within each other that are gone over by themselves. A group
  /// can have the rule again that it belongs to. In Chrome the stack is full at
  /// about 540, and on the VM at 960.
  static const mostDepth = 200;

  LineState get state => _state;

  /// Asks the rules that go on only as long as lines match, the outermost first.
  /// The first one that does not go on ends with all that is in it.
  void checkWhile() {
    _anchor = _state.hasLineEnd ? 0 : null;
    final states = <LineState>[];
    for (
      LineState? state = _state.rule is BeginWhileRule
          ? _state
          : _state.outerWhile;
      state != null;
      state = state.outerWhile
    ) {
      states.add(state);
    }
    for (final state in states.reversed) {
      final LineState(:rule, :parent) = state;
      // The outermost state is that of the file, which has no such rule.
      if (rule is! BeginWhileRule || parent == null) continue;
      final found = rule.compileWhile(state.end).find(_line, _at, _options);
      if (found == null) {
        _state = parent;
        return;
      }
      final match = found.match;
      _tokens.add(state.contentScope, match.start);
      _addCaptures(rule.whileCaptures, match, state, null);
      _tokens.add(state.contentScope, match.end);
      _anchor = match.end;
      _advance(match);
    }
  }

  /// Finds one rule after the other up to the end, or until the line is given up.
  void run() {
    while (_next()) {}
    if (!_line.isGivenUp) _tokens.add(_state.contentScope, _length);
  }

  void _advance(ScanMatch match) {
    if (match.end <= _at) return;
    _at = match.end;
    _isFileStart = false;
  }

  SearchOptions get _options => switch ((_isFileStart, _at == _anchor)) {
    (true, true) => const SearchOptions(),
    (true, false) => const SearchOptions(isSearchStart: false),
    (false, true) => const SearchOptions(isTextStart: false),
    (false, false) => const SearchOptions(
      isTextStart: false,
      isSearchStart: false,
    ),
  };

  /// Goes on to the next match. False if there is none, or if the grammar would
  /// come to the same place again and again.
  bool _next() {
    final found = _find();
    if (found == null) return false;
    final RuleMatch(:rule, :match) = found;
    final isStuck = match.end <= _at;
    _tokens.add(_state.contentScope, match.start);
    final goesOn = switch (rule) {
      null => _leave(match, isStuck: isStuck),
      BeginEndRule() => _enter(
        rule,
        match,
        rule.beginCaptures,
        rule.endHasBackReferences ? rule.end : null,
        isStuck: isStuck,
      ),
      BeginWhileRule() => _enter(
        rule,
        match,
        rule.beginCaptures,
        rule.whileHasBackReferences ? rule.whileSource : null,
        isStuck: isStuck,
      ),
      MatchRule() => _pass(rule, match, isStuck: isStuck),
      // It stands only for its patterns, and none of these is itself.
      IncludeOnlyRule() => false,
    };
    if (goesOn) _advance(match);
    return goesOn;
  }

  /// The first match of what the rule at work looks for, and of what is added to
  /// the scopes here.
  RuleMatch? _find() {
    final options = _options;
    final found = _state.rule.compile(_state.end).find(_line, _at, options);
    final scope = _state.contentScope;
    _line.spend(scope.namesToMatch * _stepsOfName);
    final injections = scope.injections;
    if (injections.isEmpty) return found;

    ({RuleMatch found, bool wins})? best;
    for (final Injection(:selector, :rule) in injections) {
      final wins = selector.priority == .high;
      // Only one that wins can still come before a match right here.
      if (!wins && found != null && found.match.start <= _at) break;
      final injected = rule.compile().find(_line, _at, options);
      if (injected == null) continue;
      final start = injected.match.start;
      if (best != null && start >= best.found.match.start) continue;
      best = (found: injected, wins: wins);
      if (start == _at) break;
    }
    if (best == null) return found;
    if (found == null) return best.found;
    final distance = best.found.match.start - found.match.start;
    return distance < 0 || best.wins && distance == 0 ? best.found : found;
  }

  /// To match one name with a selector takes about as long as so many steps.
  static const _stepsOfName = 2;

  /// What each character of an end costs that is made for one block, because it is
  /// an expression of its own.
  static const _stepsOfEnd = 50;

  /// The scopes that [match] gives something with [name]. A name that has
  /// something of the text is work, however little it is that comes into it.
  String? _nameOf(RuleName name, ScanMatch match) {
    final result = name.of(_line.text, match);
    final source = name.source;
    if (!identical(result, source)) {
      _line.spend(source!.length * 2 + result!.length);
    }
    return result;
  }

  /// The rule at work ends with [match].
  bool _leave(ScanMatch match, {required bool isStuck}) {
    final entry = _entry;
    final LineState(:rule, :parent) = _state;
    _state = _state.atEnd;
    // The end can also be that of a block that is added to the scopes. Then the
    // rule at work ends, whatever it is.
    if (rule is BeginEndRule) {
      _addCaptures(rule.endCaptures, match, _state, entry);
    }
    _tokens.add(_state.contentScope, match.end);
    // That of the rule around it is behind: something was matched since then.
    _anchor = null;
    if (isStuck && (entry?.at == _at || parent == null)) {
      // It began here and ends here. As in upstream it was a mistake to end it.
      return false;
    }
    if (parent != null) {
      _state = parent;
      _entry = entry?.outer;
    }
    return true;
  }

  /// A block begins with [match]. [end] is its end, or what it goes on with, if
  /// that has something of the start in it.
  bool _enter(
    Rule rule,
    ScanMatch match,
    List<Capture> captures,
    RegExpSource? end, {
    required bool isStuck,
  }) {
    final text = _line.text;
    final before = _state;
    final scope = before.contentScope.push(_nameOf(rule.name, match));
    final entry = _Entry(_at, _entry);
    _addCapturesOf(rule, captures, match, scope, entry);
    _tokens.add(scope, match.end);
    _anchor = match.end;
    // One that has begun here already would begin again and again.
    if (isStuck && _hasBegunHere(rule)) return false;
    final ownEnd = end?.resolveBackReferences(text, match);
    if (ownEnd != null) _line.spend(ownEnd.length * _stepsOfEnd);
    _state = LineState(
      before,
      rule,
      scope: scope,
      contentScope: scope.push(_nameOf(rule.contentName, match)),
      end: ownEnd,
      hasLineEnd: match.end == _length,
    );
    _entry = entry;
    return true;
  }

  /// Whether [rule] is at work since this place.
  bool _hasBegunHere(Rule rule) {
    var (LineState? state, entry) = (_state, _entry);
    while (state != null && entry?.at == _at) {
      if (identical(state.rule, rule)) return true;
      (state, entry) = (state.parent, entry?.outer);
    }
    return false;
  }

  /// A rule of one expression has the [match].
  bool _pass(MatchRule rule, ScanMatch match, {required bool isStuck}) {
    final scope = _state.contentScope.push(_nameOf(rule.name, match));
    final entry = _Entry(_at, _entry);
    _addCapturesOf(rule, rule.captures, match, scope, entry);
    _tokens.add(scope, match.end);
    if (!isStuck) return true;
    // It would match here again and again.
    if (_state.parent case final parent?) _state = parent;
    return false;
  }

  void _addCapturesOf(
    Rule rule,
    List<Capture> captures,
    ScanMatch match,
    Scope scope,
    _Entry entry,
  ) {
    if (captures.isEmpty) return;
    final state = LineState(_state, rule, scope: scope, contentScope: scope);
    _addCaptures(captures, match, state, entry);
  }

  /// The tokens of what the groups of [match] have, while [state] is at work.
  void _addCaptures(
    List<Capture> captures,
    ScanMatch match,
    LineState state,
    _Entry? entry,
  ) {
    final open = <({Scope scope, int end})>[];
    for (final capture in captures) {
      final group = capture.group;
      if (group >= match.groupCount) break;
      final start = match.startOf(group);
      final end = match.endOf(group);
      if (start == end) continue;
      // It is in a look ahead.
      if (start > match.end) break;

      while (open.isNotEmpty && open.last.end <= start) {
        final (:scope, :end) = open.removeLast();
        _tokens.add(scope, end);
      }
      final outer = open.lastOrNull?.scope ?? state.contentScope;
      _tokens.add(outer, start);

      if (capture.rule case final rule?) {
        // As in upstream without the scopes of the groups around it.
        final scope = state.contentScope.push(_nameOf(capture.name, match));
        final inner = LineState(
          state,
          rule,
          scope: scope,
          contentScope: scope.push(_nameOf(capture.contentName, match)),
        );
        _runWithin(start, end, inner, _Entry(start, entry));
      } else if (_nameOf(capture.name, match) case final name?) {
        open.add((scope: outer.push(name), end: end));
      }
    }
    for (final (:scope, :end) in open.reversed) {
      _tokens.add(scope, end);
    }
  }

  /// Goes over what is between [start] and [end], as if the line ended there.
  void _runWithin(int start, int end, LineState state, _Entry entry) {
    if (_depth == mostDepth) return _line.giveUp();
    _line.cutAt(
      end,
      () => StringTokenizer._(
        _line,
        _tokens,
        end,
        state,
        entry,
        start,
        isFileStart: _isFileStart && start == 0,
        depth: _depth + 1,
      ).run(),
    );
  }
}
