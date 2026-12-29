/// To which scopes something belongs, as `L:text.html - (comment, string)` says.
///
/// Names behind each other have to be within each other, `-` stands before what
/// must not be there, and `|` or `,` in parentheses between two of which one is
/// enough.
class ScopeSelector._(
  final SelectorPriority priority,

  /// Whether it means a place with these scopes, from the outermost on.
  final bool Function(List<String> scopes) matches,
) {
  /// Commas outside of parentheses stand between selectors with a priority of
  /// their own.
  static List<ScopeSelector> parseAll(String text) => _Parser(text).selectors();
}

/// Which of several matches at the same place wins.
enum SelectorPriority {
  /// `L:`, before the rules of the grammar.
  high,
  normal,

  /// `R:`.
  low,
}

typedef _Matcher = bool Function(List<String> scopes);

class _Parser(String text) {
  final List<String> _tokens = [
    for (final match in _token.allMatches(text)) match[0]!,
  ];
  int _next = 0;

  static final _token = RegExp(r'[LR]:|[\w.:][\w.:\-]*|[,|\-()]');

  String? get _current => _next < _tokens.length ? _tokens[_next] : null;

  bool _take(String token) {
    if (_current != token) return false;
    _next++;
    return true;
  }

  List<ScopeSelector> selectors() {
    final result = <ScopeSelector>[];
    while (_current != null) {
      result.add(._(_priority(), _conjunction()));
      if (!_take(',')) break;
    }
    return result;
  }

  SelectorPriority _priority() {
    final token = _current!;
    if (token.length != 2 || !token.endsWith(':')) return .normal;
    _next++;
    return switch (token) {
      'L:' => .high,
      'R:' => .low,
      _ => .normal,
    };
  }

  /// Without anything in it, it matches all.
  _Matcher _conjunction() {
    final parts = <_Matcher>[];
    for (var part = _operand(); part != null; part = _operand()) {
      parts.add(part);
    }
    return (scopes) => parts.every((matches) => matches(scopes));
  }

  _Matcher? _operand() {
    if (_take('-')) {
      final excluded = _operand();
      return (scopes) => excluded != null && !excluded(scopes);
    }
    if (_take('(')) {
      final alternatives = [_conjunction()];
      while (_takeSeparators()) {
        alternatives.add(_conjunction());
      }
      _take(')');
      return (scopes) => alternatives.any((matches) => matches(scopes));
    }
    final names = [
      for (; _current != null && !_signs.contains(_current); _next++) _current!,
    ];
    return names.isEmpty ? null : (scopes) => _areWithin(scopes, names);
  }

  static const _signs = {',', '|', '-', '(', ')'};

  bool _takeSeparators() {
    final start = _next;
    while (_take('|') || _take(',')) {}
    return _next > start;
  }
}

/// Whether [scopes] has one for each of [names], in their order.
bool _areWithin(List<String> scopes, List<String> names) {
  var next = 0;
  for (final name in names) {
    while (next < scopes.length && !_isKindOf(scopes[next], name)) {
      next++;
    }
    if (next++ == scopes.length) return false;
  }
  return true;
}

/// Whether [scope] is [name] or a more exact one, as `string.quoted` is of
/// `string`.
bool _isKindOf(String scope, String name) =>
    scope.startsWith(name) &&
    (scope.length == name.length || scope.codeUnitAt(name.length) == 0x2e);
