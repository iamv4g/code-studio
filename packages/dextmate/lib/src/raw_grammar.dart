/// A grammar as its JSON has it. It is only read, so that all that use a grammar
/// can share one.
///
/// Someone writes these files by hand. What has a wrong type counts as if it was
/// not there.
extension type const RawGrammar(Map<String, Object?> json) {
  String? get scopeName => json.stringAt('scopeName');

  /// To which scopes a grammar adds its patterns that another one is told to take
  /// in.
  String? get injectionSelector => json.stringAt('injectionSelector');

  /// The rules that includes can name.
  RawRepository get repository =>
      RawRepository(json.mapAt('repository') ?? const {});

  /// The rules that are added to some scopes, by the selector of these.
  Iterable<(String, RawRule)> get injections => [
    for (final MapEntry(:key, :value)
        in (json.mapAt('injections') ?? const {}).entries)
      if (value is Map<String, Object?>) (key, RawRule(value)),
  ];

  /// The names that a `repository` within a rule has. Nearly all grammars have none:
  /// then a name always means the same.
  Set<String> get hiddenNames {
    if (json case IHiddenNames(:final hiddenNames)) return hiddenNames;
    final result = <String>{};
    void collect(Object? node) {
      switch (node) {
        case final Map<String, Object?> map:
          result.addAll(RawRule(map).repository?.json.keys ?? const []);
          map.values.forEach(collect);
        case final List<Object?> list:
          list.forEach(collect);
      }
    }

    json.values.forEach(collect);
    return result;
  }

  /// The rule that `$self` means.
  RawRule get self =>
      RawRule({'name': ?json['scopeName'], 'patterns': ?json['patterns']});
}

/// The JSON of a grammar that knows [RawGrammar.hiddenNames] already.
abstract interface class IHiddenNames {
  Set<String> get hiddenNames;
}

/// Rules by their names.
extension type const RawRepository(Map<String, Object?> json) {
  RawRule? operator [](String name) => switch (json[name]) {
    final Map<String, Object?> rule => RawRule(rule),
    _ => null,
  };

  /// These rules and those of [inner], which hide others of the same name.
  RawRepository within(RawRepository inner) =>
      RawRepository({...json, ...inner.json});
}

/// A rule as the JSON of a grammar has it.
extension type const RawRule(Map<String, Object?> json) {
  new _of(Object? value)
    : json = value is Map<String, Object?> ? value : const {};

  /// What stands here instead, see `IncludeReference`.
  String? get include => json.stringAt('include');

  String? get name => json.stringAt('name');
  String? get contentName => json.stringAt('contentName');

  String? get match => json.stringAt('match');

  /// It may be empty, and then matches everywhere.
  String? get begin => switch (json['begin']) {
    final String begin => begin,
    _ => null,
  };

  String get end => json.stringAt('end') ?? '';
  String? get whileSource => json.stringAt('while');

  List<RawCapture> get captures => _capturesAt('captures');

  /// For the start, the end and the lines of a block. Without captures of their
  /// own they have [captures].
  List<RawCapture> get beginCaptures => _capturesAt('beginCaptures');
  List<RawCapture> get endCaptures => _capturesAt('endCaptures');
  List<RawCapture> get whileCaptures => _capturesAt('whileCaptures');

  /// Null if there are none, which is not the same as an empty list.
  List<RawRule>? get patterns => switch (json['patterns']) {
    final List<Object?> patterns => [
      for (final pattern in patterns)
        if (pattern is Map<String, Object?>) RawRule(pattern),
    ],
    _ => null,
  };

  bool get hasPatterns => json['patterns'] is List<Object?>;

  /// What is looked for while this rule is at work. A rule can also be an include
  /// alone.
  List<RawRule> get ownPatterns {
    if (match != null) return const [];
    return patterns ??
        [
          if (begin == null && include != null) RawRule({'include': include}),
        ];
  }

  /// Those of [match], or of [begin] and then of what goes on or ends the block.
  List<RawCapture> get allCaptures {
    if (match != null) return captures;
    if (begin == null) return const [];
    return [
      ...beginCaptures,
      ...whileSource == null ? endCaptures : whileCaptures,
    ];
  }

  /// Rules that only the includes within this one can name.
  RawRepository? get repository => switch (json.mapAt('repository')) {
    final repository? => RawRepository(repository),
    null => null,
  };

  /// Some grammars have the number 1 here.
  bool get appliesEndPatternLast => switch (json['applyEndPatternLast']) {
    null || false || 0 || '' => false,
    _ => true,
  };

  /// In the order of their groups.
  List<RawCapture> _capturesAt(String key) {
    final Map<int, RawRule> rules;
    final own = json[key];
    switch (own is Map || own is List ? own : json['captures']) {
      case final Map<String, Object?> captures:
        rules = {
          for (final MapEntry(:key, :value) in captures.entries)
            ?_groupOf(key): RawRule._of(value),
        };
      case final List<Object?> captures:
        rules = {
          for (final (group, value) in captures.indexed)
            group: RawRule._of(value),
        };
      case _:
        return const [];
    }
    final groups = rules.keys.toList()..sort();
    return [for (final group in groups) (group: group, rule: rules[group]!)];
  }

  /// Some grammars have other keys beside the numbers, such as `comment`.
  static int? _groupOf(String key) => switch (_number.firstMatch(key)) {
    final match? => int.tryParse(match[1]!),
    null => null,
  };

  static final _number = RegExp(r'^\s*\+?(\d+)');
}

/// What happens with what a group has matched.
typedef RawCapture = ({int group, RawRule rule});

extension on Map<String, Object?> {
  /// An empty text counts as none.
  String? stringAt(String key) => switch (this[key]) {
    final String text when text.isNotEmpty => text,
    _ => null,
  };

  Map<String, Object?>? mapAt(String key) => switch (this[key]) {
    final Map<String, Object?> map => map,
    _ => null,
  };
}
