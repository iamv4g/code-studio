import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../base/common/color.dart';
import '../../base/common/event.dart';
import '../../base/common/lifecycle.dart';
import 'encoded_token_attributes.dart';
import 'model.dart';
import 'text_model_events.dart';
import 'tokenization_registry.dart';
import 'tokens/contiguous_multiline_tokens.dart';

/// Turns the names of languages into the numbers that tokens store, and back.
abstract interface class ILanguageIdCodec {
  LanguageId encodeLanguageId(String languageId);

  String decodeLanguageId(LanguageId languageId);
}

class const Token(final int offset, final String type, final String language) {
  @override
  String toString() => '($offset, $type)';
}

class const TokenizationResult(final List<Token> tokens, final IState endState);

/// The font of a part of a line. What is null is as in the rest of the editor.
class const FontToken({
  required final int startIndex,
  required final int endIndex,
  final String? fontFamily,
  final double? fontSizeMultiplier,
  final double? lineHeightMultiplier,
});

class const EncodedTokenizationResult(
  /// The tokens in binary format. Each token occupies two array indices. For
  /// token i:
  ///  - at offset 2*i => startIndex
  ///  - at offset 2*i + 1 => metadata
  final Uint32List tokens,
  final List<FontToken> fontInfo,
  final IState endState,
);

/// The state of the tokenizer between two lines.
/// It is useful to store flags such as in multiline comment, etc.
/// The model will clone the previous line's state and pass it in to tokenize
/// the next line.
abstract interface class IState {
  IState clone();

  bool equals(IState other);
}

abstract interface class ITokenizationSupport {
  /// If true, the background tokenizer will only be used to verify tokens
  /// against the default background tokenizer.
  /// Used for debugging.
  bool get backgroundTokenizerShouldOnlyVerifyTokens;

  IState getInitialState();

  TokenizationResult tokenize(
    String line,
    IState state, {
    required bool hasEol,
  });

  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  });

  /// Returns null if default background tokenization should be used.
  IBackgroundTokenizer? createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  );
}

abstract interface class IBackgroundTokenizer implements IDisposable {
  /// Instructs the background tokenizer to set the tokens for the given range
  /// again.
  ///
  /// This might be necessary if the renderer overwrote those tokens with
  /// heuristically computed ones for some viewport, when the change does not
  /// even propagate to that viewport.
  void requestTokens(int startLineNumber, int endLineNumberExclusive);

  void reportMismatchingTokens(int lineNumber);
}

abstract interface class IBackgroundTokenizationStore {
  void setTokens(List<ContiguousMultilineTokens> tokens);

  void setFontInfo(FontTokensUpdate changes);

  void setEndState(int lineNumber, IState state);

  /// Should be called to indicate that the background tokenization has finished
  /// for now.
  /// (This triggers bracket pair colorization to re-parse the bracket pairs
  /// with token information)
  void backgroundTokenizationFinished();
}

/// Who gives suggestions, or what else changes the text.
@immutable
class const ProviderId({
  final String? extensionId,
  final String? extensionVersion,
  final String? providerId,
}) {
  @override
  String toString() {
    final result = [
      ?extensionId,
      if (extensionVersion case final version? when version.isNotEmpty)
        '@$version',
      if (providerId case final id? when id.isNotEmpty) ':$id',
    ].join();
    return result.isEmpty ? 'unknown' : result;
  }

  String toStringWithoutVersion() => [
    ?extensionId,
    if (providerId case final id? when id.isNotEmpty) ':$id',
  ].join();
}

@immutable
class const VersionedExtensionId(
  final String extensionId,
  final String version,
) {
  /// Returns null if one of the two is missing or empty.
  static VersionedExtensionId? tryCreate(
    String? extensionId,
    String? version,
  ) =>
      extensionId == null ||
          extensionId.isEmpty ||
          version == null ||
          version.isEmpty
      ? null
      : VersionedExtensionId(extensionId, version);

  @override
  String toString() => '$extensionId@$version';
}

/// How to indent the text that a formatter writes.
@immutable
class const FormattingOptions({
  /// Size of a tab in spaces.
  required final int tabSize,

  /// Prefer spaces over tabs.
  required final bool insertSpaces,
});

class const TokenizationSupportChangedEvent({
  required final List<String> changedLanguages,
  final bool changedColorMap = false,
});

abstract interface class ILazyTokenizationSupport<TSupport extends Object> {
  Future<TSupport?> get tokenizationSupport;
}

abstract interface class ITokenizationRegistry<TSupport extends Object> {
  /// An event triggered when:
  ///  - a tokenization support is registered, unregistered or changed.
  ///  - the color map is changed.
  Event<TokenizationSupportChangedEvent> get onDidChange;

  /// Fire a change event for a language.
  /// This is useful for languages that embed other languages.
  void handleChange(List<String> languageIds);

  /// Register a tokenization support.
  IDisposable register(String languageId, TSupport support);

  /// Register a tokenization support factory.
  IDisposable registerFactory(
    String languageId,
    ILazyTokenizationSupport<TSupport> factory,
  );

  /// Get or create the tokenization support for a language.
  /// Returns null if not found.
  Future<TSupport?> getOrCreate(String languageId);

  /// Get the tokenization support for a language.
  /// Returns null if not found.
  TSupport? get(String languageId);

  /// Returns false if a factory is still pending.
  bool isResolved(String languageId);

  /// Set the new color map that all tokens will use in their [ColorId] binary
  /// encoded bits for foreground and background.
  void setColorMap(List<EditorColor> colorMap);

  List<EditorColor>? get colorMap;

  EditorColor? get defaultBackground;
}

final ITokenizationRegistry<ITokenizationSupport> tokenizationRegistry =
    TokenizationRegistry();
