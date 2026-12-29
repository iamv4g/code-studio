import '../matcher.dart';
import '../rule.dart';
import 'scope_attributes.dart';

/// A rule that is added wherever the scopes match a selector.
class const Injection(final ScopeSelector selector, final Rule rule);

/// The name of a scope, within those around it.
///
/// Scopes with the same names around them are nearly always one object: a line
/// asks for few new ones. So what is worked out for one, such as its color, can be
/// kept with it.
class Scope._(
  final Scope? parent,
  final String name,

  /// All rules that the grammar adds to scopes, those that win first.
  final List<Injection> _allInjections,
) {
  new root(String name, List<Injection> injections)
    : this._(null, name, injections);

  /// How many names there are, with this one.
  final int depth = parent == null ? 1 : parent.depth + 1;

  /// Null for the many scopes that have none within them.
  Map<String, Scope>? _inner;

  /// The most scopes that are kept in one. A grammar can take a part of the text
  /// into a name, so that there is no end of them.
  static const _mostKept = 1000;

  /// The scope [names] within this one. With blanks between them they are several
  /// scopes, each within the one before. For null it is this one.
  Scope push(String? names) {
    if (names == null) return this;
    final inner = _inner ??= {};
    if (inner[names] case final known?) return known;
    var result = this;
    for (final name in names.split(' ')) {
      result = Scope._(result, name, _allInjections);
    }
    if (inner.length == _mostKept) inner.clear();
    return inner[names] = result;
  }

  /// The names from the outermost one on.
  List<String> get names => namesWithin(null);

  /// The names from [outer] on, without that one. It must be this scope or one
  /// around it.
  List<String> namesWithin(Scope? outer) {
    final result = <String>[];
    for (
      Scope? scope = this;
      scope != null && !identical(scope, outer);
      scope = scope.parent
    ) {
      result.add(scope.name);
    }
    return result.reversed.toList();
  }

  /// What the last `TokenEncoder` that came here has made of this scope.
  ScopeAttributes? attributes;

  List<Injection>? _injections;

  /// The rules that are added here, those that win first.
  List<Injection> get injections {
    if (_allInjections.isEmpty) return const [];
    if (_injections case final known?) return known;
    final names = this.names;
    return _injections = [
      for (final injection in _allInjections)
        if (injection.selector.matches(names)) injection,
    ];
  }

  /// How many names have to be looked at to find the [injections]: none once they
  /// are known.
  int get namesToMatch =>
      _injections == null ? depth * _allInjections.length : 0;

  /// Whether the names are the same as those of [other], from here out to [outer]
  /// and from there out to [otherOuter], or all of them.
  bool equals(Scope other, {Scope? outer, Scope? otherOuter}) {
    var (Scope? a, Scope? b) = (this, other);
    while (!identical(a, outer) && !identical(b, otherOuter)) {
      if (a == null || b == null || a.name != b.name) return false;
      (a, b) = (a.parent, b.parent);
    }
    return identical(a, outer) && identical(b, otherOuter);
  }

  @override
  String toString() => names.join(' ');
}
