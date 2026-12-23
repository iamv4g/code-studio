import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/strings.dart' as strings;
import '../../../platform/configuration/common/configuration.dart';
import '../config/editor_options.dart';
import '../core/word_helper.dart';
import '../model.dart';
import 'language.dart';
import 'language_configuration.dart';
import 'modes_registry.dart';
import 'supports/character_pair.dart';
import 'supports/electric_character.dart';
import 'supports/indent_rules.dart';
import 'supports/language_brackets_configuration.dart';
import 'supports/on_enter.dart';
import 'supports/rich_edit_brackets.dart';

/// What inserts the comments of a language.
class const CommentsConfiguration({
  final String? lineCommentToken,
  final bool lineCommentNoIndent = false,
  final String? blockCommentStartToken,
  final String? blockCommentEndToken,
});

abstract interface class ILanguageConfigurationService {
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange;

  /// Use a higher [priority] for a configuration that wins over others.
  /// Without a value it is 0.
  IDisposable register(
    String languageId,
    LanguageConfiguration configuration, {
    int priority,
  });

  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId);
}

/// The configuration of a language changed, or that of all if [languageId] is
/// null.
class const LanguageConfigurationServiceChangeEvent(final String? languageId) {
  bool affects(String languageId) =>
      this.languageId == null || this.languageId == languageId;
}

/// Joins the configuration of a language with the settings of the user.
class LanguageConfigurationService({
  required final IConfigurationService _configurationService,
  required final ILanguageService _languageService,
}) extends Disposable implements ILanguageConfigurationService {
  this {
    registerDisposable(_registry);
    registerDisposable(_onDidChange);
    registerDisposable(
      _configurationService.onDidChangeConfiguration.listen(
        _handleConfigurationChange,
      ),
    );
    registerDisposable(
      _registry.onDidChange.listen((event) => _forget(event.languageId)),
    );
  }

  final _registry = LanguageConfigurationRegistry();

  // The threshold is increased for multi-diff editors with hundreds of text
  // models.
  final _onDidChange = Emitter<LanguageConfigurationServiceChangeEvent>(
    leakWarningThreshold: 500,
    leakWarningName: 'LanguageConfigurationService.onDidChange',
  );
  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      _onDidChange.event;

  final Map<String, ResolvedLanguageConfiguration> _configurations = {};

  void _handleConfigurationChange(IConfigurationChangeEvent event) {
    bool isAffected(List<String> keys) =>
        keys.contains(_kBracketsKey) ||
        keys.contains(_kColorizedBracketPairsKey);

    final ConfigurationChange(:keys, :overrides) = event.change;
    if (isAffected(keys)) {
      _configurations.clear();
      _onDidChange.fire(const .new(null));
      return;
    }
    for (final (:overrideIdentifier, :keys) in overrides) {
      if (isAffected(keys) &&
          _languageService.isRegisteredLanguageId(overrideIdentifier)) {
        _forget(overrideIdentifier);
      }
    }
  }

  void _forget(String languageId) {
    _configurations.remove(languageId);
    _onDidChange.fire(.new(languageId));
  }

  @override
  IDisposable register(
    String languageId,
    LanguageConfiguration configuration, {
    int priority = 0,
  }) => _registry.register(languageId, configuration, priority: priority);

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _configurations[languageId] ??= _computeConfiguration(languageId);

  ResolvedLanguageConfiguration _computeConfiguration(String languageId) {
    final configuration = _registry.getLanguageConfiguration(languageId);
    if (configuration == null &&
        !_languageService.isRegisteredLanguageId(languageId)) {
      // this happens for the null language, which can be returned by monarch.
      // Instead of throwing an error, we just return a default config.
      return ResolvedLanguageConfiguration(languageId, const .new());
    }

    final overrides = ConfigurationOverrides(overrideIdentifier: languageId);
    return ResolvedLanguageConfiguration(
      languageId,
      _combineLanguageConfigurations([
        ?configuration?.underlyingConfig,
        LanguageConfiguration(
          brackets: _readBracketPairs(
            _configurationService.getValue(_kBracketsKey, overrides),
          ),
          colorizedBracketPairs: _readBracketPairs(
            _configurationService.getValue(
              _kColorizedBracketPairsKey,
              overrides,
            ),
          ),
        ),
      ]),
    );
  }
}

const _kBracketsKey = 'editor.language.brackets';
const _kColorizedBracketPairsKey = 'editor.language.colorizedBracketPairs';

/// Returns null if [data] is not a list. Whatever in it is not a pair of two
/// texts is left out.
List<CharacterPair>? _readBracketPairs(Object? data) => data is List<Object?>
    ? [
        for (final pair in data)
          if (pair case [final String open, final String close])
            (open: open, close: close),
      ]
    : null;

String getIndentationAtPosition(ITextModel model, int lineNumber, int column) {
  final indentation = strings.getLeadingWhitespace(
    model.getLineContent(lineNumber),
  );
  return indentation.substring(0, math.min(indentation.length, column - 1));
}

/// All configurations that were registered for one language.
class _ComposedLanguageConfiguration(final String _languageId) {
  /// The highest priority last, and of the same priority the newest.
  final List<_LanguageConfigurationContribution> _entries = [];
  ResolvedLanguageConfiguration? _resolved;

  IDisposable register(LanguageConfiguration configuration, int priority) {
    final entry = _LanguageConfigurationContribution(configuration, priority);
    _entries.add(entry);
    // `List.sort` does not keep the order of equal ones.
    mergeSort(_entries, compare: (a, b) => a.priority.compareTo(b.priority));
    _resolved = null;
    return markAsSingleton(
      toDisposable(() {
        _entries.remove(entry);
        _resolved = null;
      }),
    );
  }

  /// Null if there is none anymore.
  ResolvedLanguageConfiguration? get resolvedConfiguration {
    if (_entries.isEmpty) {
      return null;
    }
    return _resolved ??= ResolvedLanguageConfiguration(
      _languageId,
      _combineLanguageConfigurations([
        for (final entry in _entries) entry.configuration,
      ]),
    );
  }
}

/// Not a record, because two of the same configuration are not equal.
class _LanguageConfigurationContribution(
  final LanguageConfiguration configuration,
  final int priority,
);

/// Takes each member from the last configuration that has it.
LanguageConfiguration _combineLanguageConfigurations(
  List<LanguageConfiguration> configurations,
) => configurations.fold(
  const .new(),
  (result, entry) => LanguageConfiguration(
    comments: entry.comments ?? result.comments,
    brackets: entry.brackets ?? result.brackets,
    wordPattern: entry.wordPattern ?? result.wordPattern,
    indentationRules: entry.indentationRules ?? result.indentationRules,
    onEnterRules: entry.onEnterRules ?? result.onEnterRules,
    autoClosingPairs: entry.autoClosingPairs ?? result.autoClosingPairs,
    surroundingPairs: entry.surroundingPairs ?? result.surroundingPairs,
    // As upstream, an empty text counts as none.
    autoCloseBefore: switch (entry.autoCloseBefore) {
      final characters? when characters.isNotEmpty => characters,
      _ => result.autoCloseBefore,
    },
    folding: entry.folding ?? result.folding,
    colorizedBracketPairs:
        entry.colorizedBracketPairs ?? result.colorizedBracketPairs,
    docComment: entry.docComment ?? result.docComment,
  ),
);

class const LanguageConfigurationChangeEvent(final String languageId);

/// The configurations of the languages, without the settings of the user.
class LanguageConfigurationRegistry() extends Disposable {
  this {
    registerDisposable(_onDidChange);
    registerDisposable(
      register(kPlaintextLanguageId, _kPlaintextConfiguration),
    );
  }

  final Map<String, _ComposedLanguageConfiguration> _entries = {};

  final _onDidChange = Emitter<LanguageConfigurationChangeEvent>();
  Event<LanguageConfigurationChangeEvent> get onDidChange => _onDidChange.event;

  /// Use a higher [priority] for a configuration that wins over others.
  IDisposable register(
    String languageId,
    LanguageConfiguration configuration, {
    int priority = 0,
  }) {
    final disposable = (_entries[languageId] ??= .new(
      languageId,
    )).register(configuration, priority);
    _onDidChange.fire(.new(languageId));
    return markAsSingleton(
      toDisposable(() {
        disposable.dispose();
        _onDidChange.fire(.new(languageId));
      }),
    );
  }

  ResolvedLanguageConfiguration? getLanguageConfiguration(String languageId) =>
      _entries[languageId]?.resolvedConfiguration;
}

const _kPlaintextConfiguration = LanguageConfiguration(
  brackets: [
    (open: '(', close: ')'),
    (open: '[', close: ']'),
    (open: '{', close: '}'),
  ],
  surroundingPairs: [
    AutoClosingPair(open: '{', close: '}'),
    AutoClosingPair(open: '[', close: ']'),
    AutoClosingPair(open: '(', close: ')'),
    AutoClosingPair(open: '<', close: '>'),
    AutoClosingPair(open: '"', close: '"'),
    AutoClosingPair(open: "'", close: "'"),
    AutoClosingPair(open: '`', close: '`'),
  ],
  colorizedBracketPairs: [],
  folding: FoldingRules(offSide: true),
);

/// The configuration of a language with all that is made from it.
///
/// Immutable.
class ResolvedLanguageConfiguration._(
  final String languageId,
  final LanguageConfiguration underlyingConfig,
) {
  new(String languageId, LanguageConfiguration configuration)
    : this._(languageId, _withDefaultBrackets(configuration));

  /// A language with rules for Enter or for the indentation has brackets.
  ///
  /// Upstream's `OnEnterSupport` writes them into the configuration.
  static LanguageConfiguration _withDefaultBrackets(
    LanguageConfiguration configuration,
  ) =>
      configuration.brackets == null &&
          (configuration.indentationRules != null ||
              configuration.onEnterRules != null)
      ? _combineLanguageConfigurations([
          configuration,
          const .new(brackets: OnEnterSupport.defaultBrackets),
        ])
      : configuration;

  final CommentsConfiguration? comments = switch (underlyingConfig.comments) {
    CommentRule(:final lineComment, :final blockComment) =>
      CommentsConfiguration(
        lineCommentToken: lineComment?.comment,
        lineCommentNoIndent: lineComment?.noIndent ?? false,
        blockCommentStartToken: blockComment?.open,
        blockCommentEndToken: blockComment?.close,
      ),
    null => null,
  };

  final CharacterPairSupport characterPair = CharacterPairSupport(
    underlyingConfig,
  );

  final RegExp wordDefinition =
      underlyingConfig.wordPattern ?? kDefaultWordRegExp;

  final IndentRulesSupport? indentRulesSupport =
      switch (underlyingConfig.indentationRules) {
        final rules? => IndentRulesSupport(rules),
        null => null,
      };

  final LanguageBracketsConfiguration bracketsNew =
      LanguageBracketsConfiguration(languageId, underlyingConfig);

  final OnEnterSupport? _onEnterSupport = underlyingConfig.brackets == null
      ? null
      : OnEnterSupport(
          brackets: underlyingConfig.brackets,
          onEnterRules: underlyingConfig.onEnterRules ?? const [],
        );

  IndentationRule? get indentationRules => underlyingConfig.indentationRules;

  FoldingRules get foldingRules => underlyingConfig.folding ?? const .new();

  late final RichEditBrackets? brackets = switch (underlyingConfig.brackets) {
    final brackets? => RichEditBrackets(languageId, brackets),
    null => null,
  };

  late final electricCharacter = BracketElectricCharacterSupport(brackets);

  EnterAction? onEnter(
    EditorAutoIndentStrategy autoIndent, {
    required String previousLineText,
    required String beforeEnterText,
    required String afterEnterText,
  }) => _onEnterSupport?.onEnter(
    autoIndent,
    previousLineText: previousLineText,
    beforeEnterText: beforeEnterText,
    afterEnterText: afterEnterText,
  );

  late final autoClosingPairs = AutoClosingPairs(
    characterPair.autoClosingPairs,
  );

  String getAutoCloseBeforeSet({required bool forQuotes}) =>
      characterPair.getAutoCloseBeforeSet(forQuotes: forQuotes);

  List<AutoClosingPair> get surroundingPairs => characterPair.surroundingPairs;
}
