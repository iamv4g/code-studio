import 'dart:async';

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
    final registration = tokenizationRegistry.registerFactory(
      language.id,
      grammar,
    );
    // A listener can have ended it, because this took the place of another one.
    if (store.isDisposed) {
      grammar.dispose();
      registration.dispose();
      return Disposable.none;
    }
    if (_languages.hasRequestedRichLanguageFeatures(language.id)) {
      unawaited(tokenizationRegistry.getOrCreate(language.id));
    }
    late final IDisposable added;
    return added = registerDisposable(
      toDisposable(() {
        grammar.dispose();
        registration.dispose();
        store.deleteAndLeak(added);
      }),
    );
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

  @override
  void dispose() {
    _isDisposed = true;
    _registration.dispose();
    _coloring._supports.remove(_support);
    _support = null;
  }

  /// Is waited for only once: who asks for the colors of a language gets one answer for
  /// all time.
  late final _registration = _Registration(_coloring._languages, _language.id);

  @override
  Future<ITokenizationSupport?> get tokenizationSupport async {
    final languages = _coloring._languages;
    await _registration.isDone;
    if (_isDisposed) return null;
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

/// Waits until a language is registered.
class _Registration(final ILanguageService _languages, final String _id)
    implements IDisposable {
  this {
    if (_isRegistered) {
      _done.complete();
    } else {
      _listener = _languages.onDidChange.listen((_) {
        if (_isRegistered) dispose();
      });
    }
  }

  bool get _isRegistered => _languages.isRegisteredLanguageId(_id);

  IDisposable? _listener;
  final _done = Completer<void>();

  /// Also after [dispose].
  Future<void> get isDone => _done.future;

  @override
  void dispose() {
    _listener?.dispose();
    if (!_done.isCompleted) _done.complete();
  }
}
