typedef _Json = Map<String, Object?>;

/// A rule where it stands: in the grammar with this number, and within the names
/// that a `repository` of a rule around it hides.
typedef _Place = (_Json rule, int grammar, _Json? hidden);

/// Changes the blocks in the grammars of [input] that have only missing patterns
/// and are reached from their own captures. They lose these patterns.
///
/// A rule can stand in places with other hidden names. Upstream makes it once, for
/// the place that it comes to first. Here it counts if it is of this kind in one of
/// them, so that a few blocks change that are not of it where upstream makes them.
///
/// Upstream keeps such a block or leaves it out by which rule it comes to first,
/// and the port always leaves it out, see `port/notes/coloring.md`.
void takeOutKnownDifference(Map<String, Object?> input) {
  final grammars = (input['grammars']! as List<Object?>).cast<_Json>();
  final injected = (input['injected']! as List<Object?>).length;
  _Graph(grammars, grammars.length - injected).takeOut();
}

class _Graph(
  final List<_Json> _grammars,

  /// The number of the first one that is injected.
  final int _injected,
) {
  void takeOut() {
    // A block that is there again can be a pattern of another one.
    while (true) {
      final empty = _emptyPlaces();
      final found = empty.where(
        (place) =>
            place.$1.containsKey('begin') &&
            _reachedFrom(_capturesOf(place))
                .any((other) => identical(other.$1, place.$1)),
      );
      if (found.isEmpty) return;
      found.first.$1.remove('patterns');
    }
  }

  /// The places of the rules that are left out because all their patterns are
  /// missing or left out.
  Set<_Place> _emptyPlaces() {
    final all = _reachedFrom([
      for (final (index, grammar) in _grammars.indexed) ...[
        (grammar, index, null),
        for (final rules in [grammar['repository'], grammar['injections']])
          for (final rule in (rules as _Json? ?? const {}).values)
            (rule! as _Json, index, null),
      ],
    ]);
    final empty = <_Place>{};
    int length;
    do {
      length = empty.length;
      for (final place in all) {
        final patterns = _patternsOf(place);
        if (patterns.isNotEmpty &&
            patterns.every((other) => other == null || empty.contains(other))) {
          empty.add(place);
        }
      }
    } while (empty.length > length);
    return empty;
  }

  Set<_Place> _reachedFrom(List<_Place> places) {
    final result = <_Place>{};
    final open = [...places];
    while (open.isNotEmpty) {
      final place = open.removeLast();
      if (!result.add(place)) continue;
      open
        ..addAll(_patternsOf(place).nonNulls)
        ..addAll(_capturesOf(place));
    }
    return result;
  }

  /// What the patterns of a rule are. Those that are missing are null.
  List<_Place?> _patternsOf(_Place place) {
    final (rule, grammar, hidden) = place;
    if (rule.containsKey('match')) return const [];
    final isGrammar = identical(rule, _grammars[grammar]);
    final names = isGrammar ? hidden : rule['repository'] as _Json? ?? hidden;
    return [
      for (final pattern in rule['patterns'] as List<Object?>? ?? const [])
        _resolved(pattern! as _Json, grammar, names),
    ];
  }

  _Place? _resolved(_Json pattern, int grammar, _Json? hidden) {
    final include = pattern['include'] as String?;
    if (include == null) return (pattern, grammar, hidden);
    if (include == r'$self') return (_grammars[grammar], grammar, hidden);
    if (include == r'$base') {
      final base = grammar < _injected ? 0 : grammar;
      return (_grammars[base], base, null);
    }
    final [scope, ...rest] = include.split('#');
    final other = scope.isEmpty
        ? grammar
        : _grammars.indexWhere((grammar) => grammar['scopeName'] == scope);
    if (other < 0) return null;
    if (rest.isEmpty) return (_grammars[other], other, null);
    final names = scope.isEmpty ? hidden : null;
    final rule =
        names?[rest.single] ??
        (_grammars[other]['repository'] as _Json?)?[rest.single];
    return rule == null ? null : (rule as _Json, other, names);
  }

  /// The rules of the captures, which are those with patterns.
  List<_Place> _capturesOf(_Place place) {
    final (rule, grammar, hidden) = place;
    // As in upstream an empty `match` or `while` is none, but an empty `begin` is
    // one.
    final keys = !rule.containsKey('begin')
        ? [if (rule['match'] != '') 'captures']
        : [
            'beginCaptures',
            (rule['while'] ?? '') == '' ? 'endCaptures' : 'whileCaptures',
          ];
    return [
      for (final key in keys)
        for (final capture
            in (rule[key] as _Json? ?? rule['captures'] as _Json? ?? const {})
                .values)
          if (capture case final _Json capture
              when capture.containsKey('patterns'))
            (capture, grammar, hidden),
    ];
  }
}
