import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../base/common/cancellation.dart';
import '../../base/common/color.dart';
import '../../base/common/event.dart';
import '../../base/common/html_content.dart';
import '../../base/common/lifecycle.dart';
import '../../base/common/themables.dart';
import '../../base/common/uri.dart';
import '../../nls.dart';
import 'core/position.dart';
import 'core/range.dart';
import 'core/ranges/offset_range.dart';
import 'encoded_token_attributes.dart';
import 'language_selector.dart';
import 'model.dart';
import 'text_model_events.dart';
import 'tokenization_registry.dart';
import 'tokens/contiguous_multiline_tokens.dart';

const _kNls = Nls('vs/editor/common/languages');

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

/// What a provider answers, at once or later. Null means that it has nothing.
typedef ProviderResult<T> = FutureOr<T?>;

/// More about a symbol or a word, shown next to it.
@immutable
class const Hover({
  required final List<MarkdownString> contents,

  /// What the hover is about. Without it that is the word at the position that
  /// was asked for, or the position itself.
  final Range? range,

  /// Whether the provider can say more, see [HoverVerbosityRequest].
  final bool canIncreaseVerbosity = false,

  /// Whether the provider can say less.
  final bool canDecreaseVerbosity = false,
});

abstract interface class IHoverProvider {
  /// The editor joins the hovers of several providers for the same position.
  ///
  /// With a [verbosityRequest] the user has asked for more or less than in the
  /// last hover.
  ProviderResult<Hover> provideHover(
    ITextModel model,
    Position position,
    CancellationToken token, {
    HoverVerbosityRequest? verbosityRequest,
  });
}

@immutable
class const HoverVerbosityRequest({
  /// By how many levels to say more, or less if it is negative.
  required final int verbosityDelta,

  /// The object that the provider gave for this position before.
  required final Hover previousHover,
});

enum HoverVerbosityAction { increase, decrease }

/// An expression that a debugger can evaluate, to show its value in a hover.
@immutable
class const EvaluatableExpression({
  required final Range range,

  /// What to evaluate instead of the text in [range].
  final String? expression,
});

abstract interface class IEvaluatableExpressionProvider {
  ProviderResult<EvaluatableExpression> provideEvaluatableExpression(
    ITextModel model,
    Position position,
    CancellationToken token,
  );
}

/// Where a program has stopped, for an [IInlineValuesProvider].
@immutable
class const InlineValueContext({
  required final int frameId,
  required final Range stoppedLocation,
});

/// A value that the debugger shows in the text, for what is at [range].
@immutable
sealed class const InlineValue(final Range range);

/// The [text] is what to show.
final class const InlineValueText(super.range, final String text)
    extends InlineValue;

/// Shows the value of a variable.
final class const InlineValueVariableLookup(
  super.range, {

  /// Null means the text in [range].
  final String? variableName,
  required final bool caseSensitiveLookup,
}) extends InlineValue;

/// Shows the value of an expression.
final class const InlineValueExpression(
  super.range, {

  /// Null means the text in [range].
  final String? expression,
}) extends InlineValue;

/// See [InlineValuesProviderDefaults] for what a provider can leave out.
abstract interface class IInlineValuesProvider {
  /// Tells that the values have changed.
  Event<void> get onDidChangeInlineValues;

  ProviderResult<List<InlineValue>> provideInlineValues(
    ITextModel model,
    Range viewPort,
    InlineValueContext context,
    CancellationToken token,
  );
}

mixin InlineValuesProviderDefaults implements IInlineValuesProvider {
  @override
  Event<void> get onDidChangeInlineValues => Event.none;
}

/// What a parameter is called in the label of its signature.
@immutable
sealed class const ParameterLabel();

/// The parameter is where [text] occurs in the label of the signature.
final class const ParameterName(final String text) extends ParameterLabel;

/// The parameter is at [range] in the label of the signature.
final class const ParameterOffsets(final OffsetRange range)
    extends ParameterLabel;

@immutable
class const ParameterInformation({
  required final ParameterLabel label,
  final MarkupContent? documentation,
});

/// The signature of something that can be called.
@immutable
class const SignatureInformation({
  required final String label,
  final MarkupContent? documentation,
  final List<ParameterInformation> parameters = const [],

  /// The index of the active parameter. Null means that of the
  /// [SignatureHelp].
  final int? activeParameter,
});

/// The signatures that fit a call, of which one is active.
@immutable
class const SignatureHelp({
  required final List<SignatureInformation> signatures,
  required final int activeSignature,

  /// The index of the active parameter in the active signature.
  required final int activeParameter,
}) {
  /// The same help after the user went to another signature. A provider gets it
  /// back in the [SignatureHelpContext], so that a subclass with data of its own
  /// overrides this.
  SignatureHelp copyWith({required int activeSignature}) => SignatureHelp(
    signatures: signatures,
    activeSignature: activeSignature,
    activeParameter: activeParameter,
  );
}

/// A [SignatureHelp] that the editor disposes of when it gets another answer,
/// or when it is itself disposed of. That can be long after the user closed the
/// help.
///
/// A provider that has something to free then extends this class.
class SignatureHelpResult(final SignatureHelp value) implements IDisposable {
  @override
  void dispose() {}
}

enum SignatureHelpTriggerKind { invoke, triggerCharacter, contentChange }

@immutable
class const SignatureHelpContext({
  required final SignatureHelpTriggerKind triggerKind,
  final String? triggerCharacter,

  /// Whether the help is already shown, or was asked for.
  required final bool isRetrigger,

  /// What is shown now.
  final SignatureHelp? activeSignatureHelp,
});

/// See [SignatureHelpProviderDefaults] for what a provider can leave out.
abstract interface class ISignatureHelpProvider {
  /// The characters that open the help when they are typed.
  List<String> get signatureHelpTriggerCharacters;

  /// The characters that ask again while the help is open, besides
  /// [signatureHelpTriggerCharacters].
  List<String> get signatureHelpRetriggerCharacters;

  ProviderResult<SignatureHelpResult> provideSignatureHelp(
    ITextModel model,
    Position position,
    CancellationToken token,
    SignatureHelpContext context,
  );
}

mixin SignatureHelpProviderDefaults implements ISignatureHelpProvider {
  @override
  List<String> get signatureHelpTriggerCharacters => const [];

  @override
  List<String> get signatureHelpRetriggerCharacters => const [];
}

enum DocumentHighlightKind {
  /// The same text.
  text,

  /// The symbol is read here.
  read,

  /// The symbol is written here.
  write,
}

/// A place in the text that belongs to the symbol at the cursor.
@immutable
class const DocumentHighlight(
  final Range range, {
  final DocumentHighlightKind kind = .read,
});

abstract interface class IDocumentHighlightProvider {
  /// Finds for example all uses of a variable, or all exits of a function.
  ProviderResult<List<DocumentHighlight>> provideDocumentHighlights(
    ITextModel model,
    Position position,
    CancellationToken token,
  );
}

/// Finds highlights in several texts at once, such as the cells of a notebook.
abstract interface class IMultiDocumentHighlightProvider {
  /// The texts besides the first that it is asked about.
  LanguageSelector get selector;

  /// The highlights by the address of their text.
  ProviderResult<Map<ResourceUri, List<DocumentHighlight>>>
  provideMultiDocumentHighlights(
    ITextModel primaryModel,
    Position position,
    List<ITextModel> otherModels,
    CancellationToken token,
  );
}

abstract interface class ILinkedEditingRangeProvider {
  ProviderResult<LinkedEditingRanges> provideLinkedEditingRanges(
    ITextModel model,
    Position position,
    CancellationToken token,
  );
}

/// Ranges that change together, such as the two names of an HTML element.
@immutable
class const LinkedEditingRanges(
  /// They have the same text and do not overlap.
  final List<Range> ranges, {

  /// What the ranges may contain. Null means the words of the language.
  final RegExp? wordPattern,
});

/// A place in a file.
@immutable
class const Location({
  required final ResourceUri uri,
  required final Range range,
});

/// A [Location] that also knows from where it is reached, or what to select
/// there.
class const LocationLink({
  required super.uri,

  /// All of the target, for example a function with its body.
  required super.range,

  /// What the user can click on. Null means the word at the position.
  final Range? originSelectionRange,

  /// What to select within [range], for example the name of a function. Null
  /// means [range].
  final Range? targetSelectionRange,
}) extends Location;

abstract interface class IReferenceProvider {
  /// Finds the uses of a symbol in the whole project.
  ProviderResult<List<Location>> provideReferences(
    ITextModel model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  });
}

abstract interface class IDefinitionProvider {
  ProviderResult<List<Location>> provideDefinition(
    ITextModel model,
    Position position,
    CancellationToken token,
  );
}

abstract interface class IDeclarationProvider {
  ProviderResult<List<Location>> provideDeclaration(
    ITextModel model,
    Position position,
    CancellationToken token,
  );
}

abstract interface class IImplementationProvider {
  ProviderResult<List<Location>> provideImplementation(
    ITextModel model,
    Position position,
    CancellationToken token,
  );
}

abstract interface class ITypeDefinitionProvider {
  ProviderResult<List<Location>> provideTypeDefinition(
    ITextModel model,
    Position position,
    CancellationToken token,
  );
}

/// What a symbol is. The [index] is the number that upstream gives it.
enum SymbolKind(
  final String _key,
  final String _message,

  /// The icon in front of the symbol.
  final ThemeIcon icon,
) {
  file('File', 'file', ThemeIcon('symbol-file')),
  module('Module', 'module', ThemeIcon('symbol-module')),
  namespace('Namespace', 'namespace', ThemeIcon('symbol-namespace')),
  package('Package', 'package', ThemeIcon('symbol-package')),
  classType('Class', 'class', ThemeIcon('symbol-class')),
  method('Method', 'method', ThemeIcon('symbol-method')),
  property('Property', 'property', ThemeIcon('symbol-property')),
  field('Field', 'field', ThemeIcon('symbol-field')),
  constructor('Constructor', 'constructor', ThemeIcon('symbol-constructor')),
  enumType('Enum', 'enumeration', ThemeIcon('symbol-enum')),
  interface('Interface', 'interface', ThemeIcon('symbol-interface')),
  function('Function', 'function', ThemeIcon('symbol-function')),
  variable('Variable', 'variable', ThemeIcon('symbol-variable')),
  constant('Constant', 'constant', ThemeIcon('symbol-constant')),
  string('String', 'string', ThemeIcon('symbol-string')),
  number('Number', 'number', ThemeIcon('symbol-number')),
  boolean('Boolean', 'boolean', ThemeIcon('symbol-boolean')),
  array('Array', 'array', ThemeIcon('symbol-array')),
  object('Object', 'object', ThemeIcon('symbol-object')),
  key('Key', 'key', ThemeIcon('symbol-key')),
  nullType('Null', 'null', ThemeIcon('symbol-null')),
  enumMember(
    'EnumMember',
    'enumeration member',
    ThemeIcon('symbol-enum-member'),
  ),
  struct('Struct', 'struct', ThemeIcon('symbol-struct')),
  event('Event', 'event', ThemeIcon('symbol-event')),
  operator('Operator', 'operator', ThemeIcon('symbol-operator')),
  typeParameter(
    'TypeParameter',
    'type parameter',
    ThemeIcon('symbol-type-parameter'),
  );

  /// The name of the kind for the user.
  String get label => _kNls.localize(_key, _message);

  /// What a screen reader says for a symbol of this kind called [symbolName].
  String ariaLabel(String symbolName) =>
      _kNls.localize('symbolAriaLabel', '{0} ({1})', [symbolName, label]);
}

/// A symbol that a text declares, with the symbols in it.
@immutable
class const DocumentSymbol({
  required final String name,

  /// More about the symbol, such as the signature of a function.
  final String detail = '',
  required final SymbolKind kind,
  final bool isDeprecated = false,

  /// In what the symbol lies. Null means the symbol that has it as one of its
  /// [children].
  final String? containerName,

  /// All of the symbol, with its comments and its body.
  required final Range range,

  /// What to select when the user goes to the symbol, such as its name. Lies
  /// within [range].
  required final Range selectionRange,
  final List<DocumentSymbol> children = const [],
});

/// See [DocumentSymbolProviderDefaults] for what a provider can leave out.
abstract interface class IDocumentSymbolProvider {
  /// The name of the provider for the user, if it has one.
  String? get displayName;

  ProviderResult<List<DocumentSymbol>> provideDocumentSymbols(
    ITextModel model,
    CancellationToken token,
  );
}

mixin DocumentSymbolProviderDefaults implements IDocumentSymbolProvider {
  @override
  String? get displayName => null;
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
