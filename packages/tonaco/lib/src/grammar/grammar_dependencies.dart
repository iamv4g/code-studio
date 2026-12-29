/// What an include names.
sealed class const IncludeReference() {
  /// `$self` and `$base` can also stand where the name of a rule does, and with an
  /// empty name it is the whole grammar.
  factory parse(String include) {
    final (scopeName, ruleName) = switch (include.indexOf('#')) {
      -1 => (include, ''),
      final at => (include.substring(0, at), include.substring(at + 1)),
    };
    return switch ((scopeName, ruleName)) {
      (r'$base', '') || (_, r'$base') => const BaseReference(),
      (r'$self', '') || ('', r'$self') => const SelfReference(),
      ('', _) => RelativeReference(ruleName),
      (_, '' || r'$self') => TopLevelReference(scopeName),
      _ => TopLevelRepositoryReference(scopeName, ruleName),
    };
  }
}

/// `$base`, the grammar that has included this one: the one of the file.
class const BaseReference() extends IncludeReference;

/// `$self`, the grammar in which the include stands.
class const SelfReference() extends IncludeReference;

/// `#name`, a rule of the same grammar.
class const RelativeReference(final String ruleName) extends IncludeReference;

/// `source.js`, another grammar.
class const TopLevelReference(final String scopeName) extends IncludeReference;

/// `source.js#name`, a rule of another grammar.
class const TopLevelRepositoryReference(
  final String scopeName,
  final String ruleName,
) extends IncludeReference;
