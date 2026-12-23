import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/languages/modes_registry.dart';
import 'package:donaco/src/editor/common/languages/null_tokenize.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/tokenization_registry.dart';
import 'package:donaco/src/platform/configuration/common/configuration.dart';

import '../scenario.dart';

const _languages = ['plaintext', 'a', 'b', 'c'];

/// Covers `languageConfigurationRegistry.ts`.
class LanguageRegistryScenario extends Scenario {
  const LanguageRegistryScenario();

  static const _pairs = [
    ['{', '}'], ['[', ']'], ['(', ')'], ['<', '>'], ['begin', 'end'], //
    ['', '}'], ["'", "'"],
  ];
  static const _patterns = [r'^\s*$', r'\{$', r'^\s*\}', 'end', r'\w+'];

  static const _keys = [
    'editor.language.brackets',
    'editor.language.colorizedBracketPairs',
    'editor.tabSize',
  ];

  @override
  String get name => 'languageRegistry';

  static Object? _maybe(Rng rng, Object? Function() create, [int most = 3]) =>
      rng.below(most) == 0 ? create() : null;

  static List<Object?> _somePairs(Rng rng) => [
    for (var i = rng.below(4); i > 0; i--) _pairs[rng.below(_pairs.length)],
  ];

  static String _pattern(Rng rng) => _patterns[rng.below(_patterns.length)];

  static Object _configuration(Rng rng) => {
    'comments': _maybe(
      rng,
      () => [
        _maybe(rng, () => ['//', '#'][rng.below(2)], 2),
        rng.below(2) == 0,
        _maybe(rng, () => ['/*', '*/'], 2),
      ],
    ),
    'brackets': _maybe(rng, () => _somePairs(rng)),
    'wordPattern': _maybe(rng, () => _pattern(rng)),
    'indentationRules': _maybe(rng, () => [_pattern(rng), _pattern(rng)], 4),
    'onEnterRules': _maybe(
      rng,
      () => [
        for (var i = rng.below(3); i > 0; i--) [_pattern(rng), rng.below(4)],
      ],
      4,
    ),
    'autoClosingPairs': _maybe(rng, () => _somePairs(rng)),
    'surroundingPairs': _maybe(rng, () => _somePairs(rng)),
    'autoCloseBefore': _maybe(rng, () => ['', ' ', ';)'][rng.below(3)]),
    'offSide': _maybe(rng, () => rng.below(2) == 0),
    'colorizedBracketPairs': _maybe(rng, () => _somePairs(rng)),
    'docComment': _maybe(rng, () => ['/**', ' */'], 5),
  };

  /// What a user can write: something that is no list, and in a list something
  /// that is no pair. Pairs of other values than texts are left out, because
  /// upstream takes them.
  static Object? _setting(Rng rng) => switch (rng.below(5)) {
    0 => null,
    1 => const [
      'text',
      3,
      {'0': '{', '1': '}'},
    ][rng.below(3)],
    _ => [
      ..._somePairs(rng),
      if (rng.below(4) == 0)
        const [
          null,
          '{}',
          ['{'],
          ['{', '}', '}'],
          <Object?>[],
        ][rng.below(5)],
      ..._somePairs(rng),
    ],
  };

  static String _language(Rng rng) => _languages[rng.below(_languages.length)];

  static List<Object?> _someKeys(Rng rng) => [
    for (final key in _keys)
      if (rng.below(4) == 0) key,
  ];

  @override
  Object? generate(Rng rng) => {
    'registered': [
      for (final language in _languages)
        if (rng.below(3) != 0) language,
    ],
    'steps': [
      for (var i = 1 + rng.below(6); i > 0; i--)
        switch (rng.below(5)) {
          0 || 1 => [
            'register',
            _language(rng),
            _configuration(rng),
            _maybe(rng, () => rng.below(5) - 2, 2),
          ],
          2 => ['dispose', rng.below(4)],
          3 => ['set', _keys[rng.below(2)], _language(rng), _setting(rng)],
          _ => [
            'change',
            _someKeys(rng),
            [
              for (var j = rng.below(3); j > 0; j--)
                [
                  rng.below(5) == 0 ? 'unknown' : _language(rng),
                  _someKeys(rng),
                ],
            ],
          ],
        },
    ],
    'enter': ['a{', '}', 'end', '  ', '('][rng.below(5)],
    'line': ['  a', '\t\tb', '', '   '][rng.below(4)],
    'column': 1 + rng.below(6),
  };

  static List<CharacterPair>? _toPairs(Object? pairs) => pairs == null
      ? null
      : [
          for (final pair in pairs as List<Object?>)
            if (pair case [final String open, final String close])
              (open: open, close: close),
        ];

  static LanguageConfiguration _toConfiguration(Object? raw) {
    raw as Map<String, Object?>;
    RegExp pattern(Object? source) => RegExp(source! as String);
    return LanguageConfiguration(
      comments: switch (raw['comments']) {
        [final String? line, final bool noIndent, final block] => CommentRule(
          lineComment: line == null
              ? null
              : LineCommentConfig(comment: line, noIndent: noIndent),
          blockComment: block == null ? null : _toPairs([block])!.single,
        ),
        _ => null,
      },
      brackets: _toPairs(raw['brackets']),
      wordPattern: raw['wordPattern'] == null
          ? null
          : pattern(raw['wordPattern']),
      indentationRules: switch (raw['indentationRules']) {
        [final increase, final decrease] => IndentationRule(
          increaseIndentPattern: pattern(increase),
          decreaseIndentPattern: pattern(decrease),
        ),
        _ => null,
      },
      onEnterRules: switch (raw['onEnterRules']) {
        final List<Object?> rules => [
          for (final rule in rules)
            if (rule case [final before, final int action])
              OnEnterRule(
                beforeText: pattern(before),
                action: EnterAction(indentAction: .values[action]),
              ),
        ],
        _ => null,
      },
      autoClosingPairs: _toPairs(raw['autoClosingPairs'])
          ?.map(
            (pair) =>
                AutoClosingPairConditional(open: pair.open, close: pair.close),
          )
          .toList(),
      surroundingPairs: _toPairs(raw['surroundingPairs'])
          ?.map((pair) => AutoClosingPair(open: pair.open, close: pair.close))
          .toList(),
      autoCloseBefore: raw['autoCloseBefore'] as String?,
      folding: switch (raw['offSide']) {
        final bool offSide => FoldingRules(offSide: offSide),
        _ => null,
      },
      colorizedBracketPairs: _toPairs(raw['colorizedBracketPairs']),
      docComment: switch (raw['docComment']) {
        [final String open, final String close] => DocComment(
          open: open,
          close: close,
        ),
        _ => null,
      },
    );
  }

  static List<Object?> _describe(
    ResolvedLanguageConfiguration config,
    String enter,
  ) => [
    config.languageId,
    switch (config.comments) {
      final comments? => [
        comments.lineCommentToken,
        comments.lineCommentNoIndent,
        comments.blockCommentStartToken,
        comments.blockCommentEndToken,
      ],
      null => null,
    },
    config.wordDefinition == kDefaultWordRegExp
        ? null
        : config.wordDefinition.pattern,
    config.indentationRules?.increaseIndentPattern.pattern,
    config.indentRulesSupport?.getIndentMetadata(enter).value,
    config.foldingRules.offSide,
    [
      for (final bracket in config.bracketsNew.openingBrackets)
        bracket.bracketText,
    ],
    [
      for (final bracket in config.bracketsNew.closingBrackets)
        [
          bracket.bracketText,
          for (final opening in bracket.openingBrackets) opening.bracketText,
          for (final opening in config.bracketsNew.openingBrackets)
            bracket.closesColorized(opening),
        ],
    ],
    config.brackets?.brackets
        .map((bracket) => [bracket.open, bracket.close])
        .toList(),
    config.electricCharacter.electricCharacters,
    config
        .onEnter(
          .full,
          previousLineText: '',
          beforeEnterText: enter,
          afterEnterText: '}',
        )
        ?.indentAction
        .index,
    config.autoClosingPairs.autoClosingPairsOpenByEnd.keys.toList(),
    [
      for (final AutoClosingPair(:open, :close) in config.surroundingPairs)
        [open, close],
    ],
    config.getAutoCloseBeforeSet(forQuotes: true),
    config.getAutoCloseBeforeSet(forQuotes: false),
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final registered = (input['registered']! as List<Object?>).toSet();
    final enter = input['enter']! as String;
    final settings = _Settings();
    final service = LanguageConfigurationService(
      configurationService: settings,
      languageService: _LanguageService(registered),
    );
    final result = <Object?>[];
    service.onDidChange.listen(
      (event) => result.add([
        event.languageId,
        for (final language in _languages) event.affects(language),
        // What a listener finds is already the new state.
        for (final language in _languages)
          _describe(service.getLanguageConfiguration(language), enter),
      ]),
    );
    final registrations = <IDisposable>[];

    void describe() {
      for (final language in [..._languages, 'unknown']) {
        final config = service.getLanguageConfiguration(language);
        result.add([
          _describe(config, enter),
          // It is only made again after a change.
          identical(config, service.getLanguageConfiguration(language)),
        ]);
      }
    }

    describe();
    for (final step in input['steps']! as List<Object?>) {
      switch (step! as List<Object?>) {
        case [
          'register',
          final String language,
          final raw,
          final int? priority,
        ]:
          registrations.add(
            // Without a priority both sides take their default.
            priority == null
                ? service.register(language, _toConfiguration(raw))
                : service.register(
                    language,
                    _toConfiguration(raw),
                    priority: priority,
                  ),
          );
        case ['dispose', final int index]:
          registrations.elementAtOrNull(index)?.dispose();
        case ['set', final String key, final String language, final value]:
          settings.values['$key $language'] = value;
        case ['change', final List<Object?> keys, final List<Object?> others]:
          settings.change(
            ConfigurationChange(
              keys: keys.cast(),
              overrides: [
                for (final other in others)
                  if (other case [final String id, final List<Object?> keys])
                    (overrideIdentifier: id, keys: keys.cast()),
              ],
            ),
          );
      }
      describe();
    }
    final last = service.getLanguageConfiguration('a');
    service.dispose();
    settings.change(
      const ConfigurationChange(
        keys: ['editor.language.brackets'],
        overrides: [],
      ),
    );

    return [
      result,
      // It does not listen anymore.
      identical(last, service.getLanguageConfiguration('a')),
      getIndentationAtPosition(
        _Line(input['line']! as String),
        1,
        input['column']! as int,
      ),
    ];
  }
}

class _Settings() implements IConfigurationService {
  final Map<String, Object?> values = {};
  final _onDidChange = Emitter<IConfigurationChangeEvent>();

  @override
  Event<IConfigurationChangeEvent> get onDidChangeConfiguration =>
      _onDidChange.event;

  @override
  Object? getValue(String section, [ConfigurationOverrides? overrides]) =>
      values['$section ${overrides?.overrideIdentifier}'];

  void change(ConfigurationChange change) =>
      _onDidChange.fire(_ChangeEvent(change));
}

class const _ChangeEvent(@override final ConfigurationChange change)
    implements IConfigurationChangeEvent;

class _LanguageService(final Set<Object?> _registered)
    implements ILanguageService {
  @override
  bool isRegisteredLanguageId(String languageId) =>
      _registered.contains(languageId);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Line(final String _text) implements ITextModel {
  @override
  String getLineContent(int lineNumber) => _text;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Covers `tokenizationRegistry.ts` without what is asynchronous, the class of
/// `modesRegistry.ts` and `nullTokenize.ts`.
class TokenizationRegistryScenario extends Scenario {
  const TokenizationRegistryScenario();

  @override
  String get name => 'tokenizationRegistry';

  @override
  Object? generate(Rng rng) => [
    for (var i = rng.below(12); i > 0; i--)
      [rng.below(7), _languages[rng.below(4)], rng.below(4)],
  ];

  @override
  Object? run(Object? input) {
    final registry = TokenizationRegistry<List<int>>();
    final modes = EditorModesRegistry();
    final result = <Object?>[];
    registry.onDidChange.listen(
      (event) => result.add([
        event.changedLanguages,
        event.changedColorMap,
        for (final language in _languages) registry.get(language)?.single,
        registry.colorMap?.length,
      ]),
    );
    modes.onDidChangeLanguages.listen(
      (_) => result.add([for (final language in modes.languages) language.id]),
    );
    final supports = [
      for (var i = 0; i < 4; i++) [i],
    ];
    final registrations = <IDisposable>[];

    for (final step in input! as List<Object?>) {
      final [kind as int, language as String, number as int] =
          step! as List<Object?>;
      switch (kind) {
        case 0 || 1:
          registrations.add(registry.register(language, supports[number]));
        case 2:
          registrations.elementAtOrNull(number)?.dispose();
        case 3:
          registrations.add(registry.registerFactory(language, _Never()));
        case 4:
          registry.setColorMap([
            for (var i = 0; i < number; i++) EditorColor(Rgba(i, 0, 0)),
          ]);
        case 5:
          registrations.add(
            modes.registerLanguage(
              LanguageExtensionPoint(id: language, aliases: ['$number']),
            ),
          );
        case _:
          registry.handleChange([language]);
      }
      result.add([
        for (final language in _languages) ...[
          registry.get(language)?.single,
          registry.isResolved(language),
        ],
        registry.colorMap?.length,
        registry.defaultBackground?.rgba.r,
        for (final language in modes.languages) language.id,
      ]);
    }

    final number = (input as List<Object?>).length;
    final tokens = nullTokenize('a', kNullState);
    final encoded = nullTokenizeEncoded(LanguageId(number), null);
    return [
      result,
      '${tokens.tokens}',
      tokens.tokens.single.language,
      encoded.tokens,
      encoded.fontInfo.length,
      identical(encoded.endState, kNullState),
      kNullState.equals(kNullState.clone()),
    ];
  }
}

class _Never() implements ILazyTokenizationSupport<List<int>> {
  @override
  Future<List<int>?> get tokenizationSupport => throw UnimplementedError();
}
