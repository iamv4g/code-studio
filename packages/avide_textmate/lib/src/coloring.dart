import 'dart:async';
import 'dart:typed_data';

import 'package:dextmate/dextmate.dart' as dextmate;
import 'package:donaco/donaco.dart';
import 'package:donaco/tokenizer.dart';

import 'theme.dart';
import 'tokenization_support.dart';

/// Which grammar a language has. An extension of VS Code says the same in the
/// `grammars` of its `package.json`.
class const TextMateLanguage(
  /// The name of the language, such as `typescript`.
  final String id, {

  /// The scope of its grammar, such as `source.ts`.
  required final String scopeName,

  /// The names of the languages that stand within this one, by their scopes.
  final Map<String, String> embeddedLanguages = const {},

  /// What tokens are for the editor, by a selector for their scopes. Without it the
  /// names of the scopes say what is a comment or a string.
  final Map<String, StandardTokenType> tokenTypes = const {},

  /// The selectors of the scopes in which brackets belong together, where `*` is for
  /// all of them.
  final List<String> balancedBrackets = const ['*'],

  /// And those of the scopes in which they do not.
  final List<String> unbalancedBrackets = const [],
});

/// Colors all texts whose language has a grammar.
///
/// It gives its tokenizers and the colors of the theme to [tokenizationRegistry], which
/// all editors share. So an application has one of these. It disposes of it when it needs
/// no colors any more: the texts then lose theirs.
class TextMateColoring({
  required final ILanguageService _languages,

  /// Reads the text of the grammar with a scope, or gives null if there is none. It is
  /// JSON, or a property list in XML. It is asked when the first text in a language is
  /// opened, for its grammar and for those that this one includes.
  required Future<String?> Function(String scopeName) readGrammar,

  /// Reads what `packGrammar` gave for the grammar with a scope, or gives null if there is
  /// nothing. With a pack the first lines have their colors several times as soon. It is
  /// asked first, and without a pack that can be used [readGrammar] is. A pack has to be
  /// made from the text that would be read now, and by the application itself.
  Future<Uint8List?> Function(String scopeName)? readPackedGrammar,

  /// Is told of a pack that cannot be used, such as one from an older version. All goes on
  /// with the text, and the application can make a new pack.
  void Function(String scopeName, Object error)? onUnusablePack,

  /// The scopes of the grammars whose rules are added to those of another one, as in the
  /// `injectTo` of an extension.
  List<String> Function(String scopeName)? injectionsOf,
  required var TextMateTheme _theme,

  /// Is told of each error of a grammar. If one cannot be read, all languages that need
  /// it stay without colors. One that is not valid is only left out where another one
  /// includes it.
  final void Function(Object error, StackTrace stackTrace) _onError =
      onUnexpectedError,

  /// A line that has as many characters gets no colors, because it could take too long.
  final int _maxLineLength = 20000,
}) extends Disposable {
  this {
    _grammars = dextmate.GrammarRegistry(
      read: readGrammar,
      readPacked: readPackedGrammar,
      onUnusablePack: (scopeName, error) {
        if (!store.isDisposed) onUnusablePack?.call(scopeName, error);
      },
      injectionsOf: injectionsOf,
      onInvalid: (error) {
        final stackTrace = StackTrace.current;
        // This can be in the middle of a line, where nobody may ask for tokens.
        scheduleMicrotask(() {
          if (!store.isDisposed) _onError(error, stackTrace);
        });
      },
    );
    tokenizationRegistry.setColorMap(_theme.colorMap);
  }

  late final dextmate.GrammarRegistry _grammars;

  /// Those whose grammar was read, with their languages.
  final Map<TextMateTokenizationSupport, dextmate.GrammarConfiguration>
  _supports = {};

  /// How the code looks. After a change all texts get their colors anew.
  TextMateTheme get theme => _theme;
  set theme(TextMateTheme value) {
    if (identical(value, _theme)) return;
    _theme = value;
    if (store.isDisposed) return;
    _supports.forEach(
      (support, language) => support.encoder = _encoderFor(language),
    );
    // Now all texts ask for their tokens again.
    tokenizationRegistry.setColorMap(value.colorMap);
  }

  /// Colors the texts in [language] until the result is disposed of. The texts can be
  /// open already.
  ///
  /// If a language is added twice, only the last one counts, also after its end.
  ///
  /// A language that is not registered has no colors until it is. Those within it count
  /// if they are registered when its grammar is read. After the end of the coloring this
  /// does nothing.
  IDisposable add(TextMateLanguage language) {
    if (store.isDisposed) return Disposable.none;
    final grammar = _LazyGrammar(this, language);
    late final IDisposable added;
    added = registerDisposable(
      toDisposable(() {
        grammar.dispose();
        store.deleteAndLeak(added);
      }),
    );
    // Only now: a listener can end the coloring, because this takes the place of a
    // language that was added before.
    grammar.offer();
    return added;
  }

  dextmate.TokenEncoder _encoderFor(dextmate.GrammarConfiguration language) =>
      dextmate.TokenEncoder(_theme.tokenTheme, language);
}

/// Reads the grammar of a language when the first text needs it.
class _LazyGrammar(
  final TextMateColoring _coloring,
  final TextMateLanguage _language,
) implements ILazyTokenizationSupport<ITokenizationSupport>, IDisposable {
  bool _isDisposed = false;
  TextMateTokenizationSupport? _support;

  /// What waits for the language, or its place in the registry.
  IDisposable? _offer;

  /// Gives this to the registry as soon as the language is registered. The registry
  /// asks only once, and would keep the answer that there is no such language.
  void offer() {
    final TextMateLanguage(:id) = _language;
    final languages = _coloring._languages;
    if (!languages.isRegisteredLanguageId(id)) {
      _offer = languages.onDidChange.listen((_) {
        if (!languages.isRegisteredLanguageId(id)) return;
        _offer?.dispose();
        offer();
      });
      return;
    }
    final registration = _offer = tokenizationRegistry.registerFactory(
      id,
      this,
    );
    if (_isDisposed) {
      registration.dispose();
    } else if (languages.hasRequestedRichLanguageFeatures(id)) {
      unawaited(tokenizationRegistry.getOrCreate(id));
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _offer?.dispose();
    _coloring._supports.remove(_support);
    _support = null;
  }

  @override
  Future<ITokenizationSupport?> get tokenizationSupport async {
    final languages = _coloring._languages;
    final dextmate.Grammar? grammar;
    try {
      grammar = await _coloring._grammars.load(_language.scopeName);
    } on Object catch (error, stackTrace) {
      if (!_isDisposed) _coloring._onError(error, stackTrace);
      return null;
    }
    if (grammar == null || _isDisposed) return null;

    final codec = languages.languageIdCodec;
    final languageId = codec.encodeLanguageId(_language.id);
    final configuration = dextmate.GrammarConfiguration(
      languageId: languageId.value,
      embeddedLanguages: {
        for (final MapEntry(key: scope, value: id)
            in _language.embeddedLanguages.entries)
          if (languages.isRegisteredLanguageId(id))
            scope: codec.encodeLanguageId(id).value,
      },
      tokenTypes: {
        for (final MapEntry(key: selector, value: type)
            in _language.tokenTypes.entries)
          selector: .values[type.index],
      },
      balancedBracketSelectors: _language.balancedBrackets,
      unbalancedBracketSelectors: _language.unbalancedBrackets,
    );
    final support = _support = TextMateTokenizationSupport(
      grammar: grammar,
      encoder: _coloring._encoderFor(configuration),
      languageId: languageId,
      hasEmbeddedLanguages: configuration.embeddedLanguages.isNotEmpty,
      onEmbeddedLanguage: (languageId) => languages
          .requestBasicLanguageFeatures(codec.decodeLanguageId(languageId)),
      maxLineLength: _coloring._maxLineLength,
    );
    _coloring._supports[support] = configuration;
    return support;
  }
}
