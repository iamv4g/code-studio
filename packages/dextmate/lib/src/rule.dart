import 'grammar/grammar_dependencies.dart';
import 'raw_grammar.dart';
import 'regex/expression.dart';
import 'regex/machine.dart';
import 'regex/scanner.dart';
import 'utils.dart';

/// Where the grammars are that others include.
abstract interface class IGrammarRepository {
  /// Whether [lookup] finds a grammar, without the work of reading it.
  bool has(String scopeName);

  RawGrammar? lookup(String scopeName);

  /// The grammars whose patterns are added to that of [scopeName].
  List<String> injections(String scopeName);
}

/// The expressions of grammars, by their sources. Many rules have the same ones,
/// also in different grammars.
class ExpressionCache() {
  final Map<String, Expression?> _expressions = {};

  /// Null if [source] is not valid. VS Code is silent about that, too, but then
  /// finds none of the expressions that it looks for together with this one.
  Expression? of(String source) =>
      _expressions.putIfAbsent(source, () => read(source));

  /// Takes what [make] gives as the expression of [source], if that is not known. It
  /// has to be the same as [of] would make.
  void offer(String source, Expression? Function() make) =>
      _expressions.putIfAbsent(source, make);

  /// What [of] gives for a [source] that is not known.
  static Expression? read(String source) {
    try {
      return Expression(source);
    } on FormatException {
      return null;
    }
  }
}

/// The source of an expression as it stands in a grammar.
extension type const RegExpSource._(String text) {
  /// In a grammar `\z` is not the end of a line, because each line ends with a
  /// line break. It only matches where a capture is colored by itself.
  new(String source)
    : text = _hasEscape(source, (unit) => unit == 0x7a)
          ? source.replaceAllMapped(
              _escaped,
              (match) => match[0] == r'\z' ? r'$(?!\n)(?<!\n)' : match[0]!,
            )
          : source;

  static final _escaped = RegExp(r'\\[^]');
  static final _backReference = RegExp(r'\\(\d+)');

  /// Whether the end of a block has something of its start in it.
  bool get hasBackReferences =>
      _hasEscape(text, (unit) => unit >= 0x30 && unit <= 0x39);

  /// Whether a character that [isWanted] stands behind a `\`. This is asked for each
  /// expression of a grammar, for which a [RegExp] takes several times as long.
  static bool _hasEscape(String text, bool Function(int unit) isWanted) {
    for (var i = text.length - 2; i >= 0; i--) {
      if (text.codeUnitAt(i) == 0x5c && isWanted(text.codeUnitAt(i + 1))) {
        return true;
      }
    }
    return false;
  }

  /// With what the groups of [match], the start of the block, have in [line].
  String resolveBackReferences(String line, ScanMatch match) =>
      text.replaceAllMapped(_backReference, (reference) {
        final group = int.tryParse(reference[1]!);
        return group == null || group >= match.groupCount
            ? ''
            : escapeRegExpCharacters(match.textOf(group, line));
      });
}

/// Makes the rules of [grammar] and of those that it includes, each when it is
/// asked for: most are never reached.
class RuleFactory(
  final IGrammarRepository _repository,
  final ExpressionCache _expressions,
  final RawGrammar grammar,
) {
  late final GrammarRules _root = ._(this, grammar, null);
  final Map<(String, GrammarRules), GrammarRules?> _included = {};
  late final _FirstUses _firstUses = ._(this);

  /// The rule that is at work at the start of a file.
  Rule get root => _root.self;

  /// The rules that are added to some scopes, by the selector of these: first
  /// those in the grammar itself.
  late final List<(String, Rule)> injections = [
    for (final (selector, rules, rule) in _injections)
      (selector, rules._ruleOf(rule)),
  ];

  late final List<(String, GrammarRules, RawRule)> _injections = [
    for (final (selector, rule) in grammar.injections) (selector, _root, rule),
    if (grammar.scopeName case final scopeName?)
      for (final name in _repository.injections(scopeName))
        if (_repository.lookup(name) case final injected?)
          if (injected.injectionSelector case final selector?)
            if (GrammarRules._(this, injected, null) case final rules)
              (selector, rules, rules._self),
  ];

  /// The grammar [scopeName] as one with the `$base` [base] includes it.
  GrammarRules? _include(String scopeName, GrammarRules base) {
    // One that is injected is its own base. What includes the grammar of the file
    // gets it once more, as in upstream, where a rule that begins again and again
    // at one place then stops a round later.
    if (base != _root && base.grammar.scopeName == scopeName) return base;
    return _included.putIfAbsent(
      (scopeName, base),
      () => switch (_repository.lookup(scopeName)) {
        final grammar? => GrammarRules._(this, grammar, base),
        null => null,
      },
    );
  }
}

/// The rules of one grammar.
class GrammarRules._(
  final RuleFactory _factory,
  final RawGrammar grammar,
  final GrammarRules? _base,
) {
  final RawRepository _names = grammar.repository;
  final RawRule _self = grammar.self;
  final Map<Map<String, Object?>, Rule> _rules = Map.identity();

  /// What `$self` means here.
  late final Rule self = _ruleOf(_self);

  /// What `$base` means here.
  GrammarRules get base => _base ?? this;

  Rule _ruleOf(RawRule raw) => _rules[raw.json] ??= Rule._of(this, raw);

  /// The rule that [pattern] is or includes, where [parent] has it. Null if there
  /// is none.
  Rule? _targetOf(RawRule pattern, RawRule parent) => switch (_find(
    pattern,
    (name) => _hiddenNames.contains(name)
        ? _factory._firstUses.namesFor(this, parent)
        : _names,
  )) {
    (final rules, final rule) => rules._ruleOf(rule),
    null => null,
  };

  /// Where the rule stands that [pattern] is or includes. [namesFor] has the ones
  /// among which a name is looked for.
  (GrammarRules, RawRule)? _find(
    RawRule pattern,
    RawRepository Function(String name) namesFor,
  ) {
    final include = pattern.include;
    if (include == null) return (this, pattern);
    final (rules, rule) = switch (IncludeReference.parse(include)) {
      BaseReference() => (base, base._self),
      SelfReference() => (this, _self),
      RelativeReference(:final ruleName) => (
        this,
        namesFor(ruleName)[ruleName],
      ),
      TopLevelReference(:final scopeName) => switch (_factory._include(
        scopeName,
        base,
      )) {
        final rules => (rules, rules?._self),
      },
      TopLevelRepositoryReference(:final scopeName, :final ruleName) =>
        switch (_factory._include(scopeName, base)) {
          final rules => (rules, rules?._names[ruleName]),
        },
    };
    return rules == null || rule == null ? null : (rules, rule);
  }

  /// Whether [pattern] leads to a rule that can do something.
  bool _isThere(RawRule pattern, RawRule parent) => switch (pattern.include) {
    // Without reading the whole of another grammar.
    final include?
        when !include.startsWith('#') &&
            !include.startsWith(r'$') &&
            !include.contains('#') =>
      _factory._repository.has(include),
    _ => switch (_targetOf(pattern, parent)) {
      null || Rule(_patterns: _Patterns(isMissing: true)) => false,
      _ => true,
    },
  };

  late final Set<String> _hiddenNames = grammar.hiddenNames;
}

/// Among which names the includes of a rule look, where that is not always the
/// same.
///
/// Upstream makes all rules at once, from the first pattern of the grammar of the
/// file on, and each only once: with the names of the place that came first. In
/// the grammar for HTML `math` has an `attribute` of its own and leads to
/// `tags-invalid`, which then has that `attribute` for all places. Here a line
/// makes only the rules that it reaches. So this goes through the JSON in the
/// order of upstream, but no further than it has to. That of an injected grammar
/// comes after that of the file; `port/notes/coloring.md` has what differs there.
class _FirstUses._(final RuleFactory _factory) {
  final Map<GrammarRules, Map<Map<String, Object?>, RawRepository>> _found = {};

  /// What still has to be looked at, the next one last. It is a list, so that no
  /// grammar is too deep.
  late final List<_Use> _left = [
    for (final (_, rules, rule) in _factory._injections.reversed)
      (rules: rules, rule: rule, names: rules._names, include: null),
    (
      rules: _factory._root,
      rule: _factory._root._self,
      names: _factory._root._names,
      include: null,
    ),
  ];

  RawRepository namesFor(GrammarRules rules, RawRule rule) {
    while (true) {
      final names = _found[rules]?[rule.json];
      if (names != null) return names;
      // Upstream makes every rule that something here can reach.
      if (_left.isEmpty) return rules._names;
      _lookAt(_left.removeLast());
    }
  }

  void _lookAt(_Use use) {
    var (:rules, :rule, :names, :include) = use;
    if (include != null) {
      final target = rules._find(rule, (_) => names);
      if (target == null) return;
      // Within a grammar the names go on, also to a rule from outside of the one
      // that has them.
      if (!include.startsWith('#') && !include.startsWith(r'$')) {
        names = target.$1._names;
      }
      (rules, rule) = target;
    }
    final found = _found[rules] ??= Map.identity();
    if (found.containsKey(rule.json)) return;
    final inner = rule.repository;
    if (inner != null && rule.match == null && rule.begin == null) {
      names = names.within(inner);
    }
    found[rule.json] = names;

    void add(RawRule rule, String? include) =>
        _left.add((rules: rules, rule: rule, names: names, include: include));
    for (final pattern in rule.ownPatterns.reversed) {
      add(pattern, pattern.include);
    }
    for (final (group: _, rule: captured) in rule.allCaptures.reversed) {
      if (captured.hasPatterns) add(captured, null);
    }
  }
}

/// A place where a [rule] stands, or a pattern with an [include].
typedef _Use = ({
  GrammarRules rules,
  RawRule rule,
  RawRepository names,
  String? include,
});

/// What a grammar does at a place, and which scopes it gives.
///
/// Two are the same rule only when they are identical.
sealed class Rule._(
  /// The scopes of all that the rule covers.
  final RuleName name,

  /// Those of what is between the start and the end.
  final RuleName contentName,
  final _Patterns? _patterns,
) {
  factory _of(GrammarRules grammar, RawRule raw) {
    final name = RuleName(raw.name);
    if (raw.match case final match?) {
      return MatchRule._(
        grammar._factory._expressions,
        name,
        match: RegExpSource(match),
        captures: _capturesOf(grammar, raw.captures),
      );
    }

    final contentName = RuleName(raw.contentName);
    final patterns = _Patterns(grammar, raw);
    final begin = raw.begin;
    if (begin == null) return IncludeOnlyRule._(name, contentName, patterns);

    final beginCaptures = _capturesOf(grammar, raw.beginCaptures);
    if (raw.whileSource case final source?) {
      return BeginWhileRule._(
        name,
        contentName,
        patterns,
        begin: RegExpSource(begin),
        beginCaptures: beginCaptures,
        whileSource: RegExpSource(source),
        whileCaptures: _capturesOf(grammar, raw.whileCaptures),
      );
    }
    return BeginEndRule._(
      name,
      contentName,
      patterns,
      begin: RegExpSource(begin),
      beginCaptures: beginCaptures,
      end: RegExpSource(raw.end),
      endCaptures: _capturesOf(grammar, raw.endCaptures),
      appliesEndPatternLast: raw.appliesEndPatternLast,
    );
  }

  static List<Capture> _capturesOf(
    GrammarRules grammar,
    List<RawCapture> captures,
  ) => [
    for (final (:group, :rule) in captures) Capture._(grammar, group, rule),
  ];

  /// Adds the expressions that begin this rule, for a rule that includes it.
  /// Nothing is added of a rule that [seen] has: the first of two that are the
  /// same always wins, and a rule can include itself.
  void _addTo(List<RulePattern> patterns, Set<Rule> seen);

  /// What is looked for while this rule is at work. [end] is what ends it, for one
  /// whose end has something of its start in it.
  CompiledRule compile([String? end]);
}

/// An expression, and the [rule] that is at work when it has matched. That is null
/// for the end of the rule that looks for it.
class const RulePattern(final RegExpSource source, final Rule? rule);

/// The patterns of a rule.
class _Patterns(final GrammarRules _grammar, final RawRule _rule) {
  final List<RawRule> _raw = _rule.ownPatterns;

  /// The expressions of the patterns, and of all that these include.
  late final List<RulePattern> all = _collect();

  List<RulePattern> _collect() {
    final result = <RulePattern>[];
    addTo(result, {});
    return result;
  }

  void addTo(List<RulePattern> patterns, Set<Rule> seen) {
    for (final pattern in _raw) {
      if (!_grammar._isThere(pattern, _rule)) continue;
      final rule = _grammar._targetOf(pattern, _rule);
      if (rule != null && seen.add(rule)) rule._addTo(patterns, seen);
    }
  }

  /// Whether there are patterns, but all of them include what is not there. A
  /// rule with such patterns is left out, also when it has a start and an end.
  bool get isMissing {
    if (_isMissing case final known?) return known;
    // One that leads back to itself is there.
    _isMissing = false;
    return _isMissing =
        _raw.isNotEmpty &&
        !_raw.any((pattern) => _grammar._isThere(pattern, _rule));
  }

  bool? _isMissing;

  CompiledRule compile(List<RulePattern> patterns) =>
      CompiledRule._of(_grammar._factory._expressions, patterns);
}

/// What happens with what the group [group] has matched.
class Capture._(
  final GrammarRules _grammar,
  final int group,
  final RawRule _raw,
) {
  late final RuleName name = RuleName(_raw.name);
  late final RuleName contentName = RuleName(_raw.contentName);

  /// The rule that is at work in it, if it has patterns.
  late final Rule? rule = _raw.hasPatterns ? _grammar._ruleOf(_raw) : null;
}

/// One expression, and no more after it.
class MatchRule._(
  final ExpressionCache _expressions,
  RuleName name, {
  required final RegExpSource match,
  required final List<Capture> captures,
}) extends Rule {
  this : super._(name, RuleName(null), null);

  late final CompiledRule _compiled = ._of(_expressions, [
    RulePattern(match, this),
  ]);

  @override
  void _addTo(List<RulePattern> patterns, Set<Rule> seen) =>
      patterns.add(RulePattern(match, this));

  @override
  CompiledRule compile([String? end]) => _compiled;
}

/// Only stands for its patterns.
class IncludeOnlyRule._(super.name, super.contentName, super._patterns)
    extends Rule {
  this : super._();

  late final CompiledRule _compiled = _patterns!.compile(_patterns.all);

  @override
  void _addTo(List<RulePattern> patterns, Set<Rule> seen) =>
      _patterns!.addTo(patterns, seen);

  @override
  CompiledRule compile([String? end]) => _compiled;
}

/// From the first match of an expression to one of another.
class BeginEndRule._(
  super.name,
  super.contentName,
  super._patterns, {
  required final RegExpSource begin,
  required final List<Capture> beginCaptures,
  required final RegExpSource end,
  required final List<Capture> endCaptures,

  /// Whether the patterns win over the end where both match.
  required final bool appliesEndPatternLast,
}) extends Rule {
  this : super._();

  late final bool endHasBackReferences = end.hasBackReferences;
  late final CompiledRule _compiled = _compile(end);
  late final _byEnd = _RecentRules((end) => _compile(RegExpSource._(end)));

  CompiledRule _compile(RegExpSource end) {
    final endPattern = RulePattern(end, null);
    return _patterns!.compile([
      if (!appliesEndPatternLast) endPattern,
      ..._patterns.all,
      if (appliesEndPatternLast) endPattern,
    ]);
  }

  @override
  void _addTo(List<RulePattern> patterns, Set<Rule> seen) =>
      patterns.add(RulePattern(begin, this));

  @override
  CompiledRule compile([String? end]) =>
      end == null || !endHasBackReferences ? _compiled : _byEnd[end];
}

/// From the first match of an expression over all lines that another one matches.
class BeginWhileRule._(
  super.name,
  super.contentName,
  super._patterns, {
  required final RegExpSource begin,
  required final List<Capture> beginCaptures,
  required final RegExpSource whileSource,
  required final List<Capture> whileCaptures,
}) extends Rule {
  this : super._();

  late final bool whileHasBackReferences = whileSource.hasBackReferences;
  late final CompiledRule _compiled = _patterns!.compile(_patterns.all);
  late final CompiledRule _while = _compileWhile(whileSource);
  late final _byWhile = _RecentRules(
    (source) => _compileWhile(RegExpSource._(source)),
  );

  CompiledRule _compileWhile(RegExpSource source) =>
      _patterns!.compile([RulePattern(source, null)]);

  @override
  void _addTo(List<RulePattern> patterns, Set<Rule> seen) =>
      patterns.add(RulePattern(begin, this));

  @override
  CompiledRule compile([String? end]) => _compiled;

  /// What a line has to match so that the rule goes on. [source] is that for one
  /// that has something of its start in it.
  CompiledRule compileWhile([String? source]) =>
      source == null || !whileHasBackReferences ? _while : _byWhile[source];
}

/// What was made last for ends that have something of their start in them. There
/// can be any number of these in a file.
class _RecentRules(final CompiledRule Function(String source) _compile) {
  final Map<String, CompiledRule> _rules = {};
  static const _most = 32;

  CompiledRule operator [](String source) {
    final rule = _rules.remove(source) ?? _compile(source);
    if (_rules.length == _most) _rules.remove(_rules.keys.first);
    return _rules[source] = rule;
  }
}

/// Finds which of several patterns matches first.
class CompiledRule._(
  final Scanner _scanner,

  /// Those with a valid expression. The others are left out.
  final List<RulePattern> patterns,
) {
  factory _of(ExpressionCache cache, List<RulePattern> all) {
    final expressions = <Expression>[];
    final patterns = <RulePattern>[];
    for (final pattern in all) {
      final expression = cache.of(pattern.source.text);
      if (expression == null) continue;
      expressions.add(expression);
      patterns.add(pattern);
    }
    return ._(Scanner(expressions), patterns);
  }

  RuleMatch? find(ScannedLine line, int start, SearchOptions options) =>
      switch (_scanner.find(line, start, options)) {
        final match? => RuleMatch(patterns[match.index].rule, match),
        null => null,
      };
}

/// Where a pattern matches. The [rule] is null for the end of the one that has
/// looked for it.
class const RuleMatch(final Rule? rule, final ScanMatch match);
