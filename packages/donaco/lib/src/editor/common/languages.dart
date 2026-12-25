import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../base/common/cancellation.dart';
import '../../base/common/color.dart';
import '../../base/common/data_transfer.dart';
import '../../base/common/event.dart';
import '../../base/common/hierarchical_kind.dart';
import '../../base/common/html_content.dart';
import '../../base/common/lifecycle.dart';
import '../../base/common/themables.dart';
import '../../base/common/uri.dart';
import '../../nls.dart';
import 'core/edits/text_edit.dart';
import 'core/position.dart';
import 'core/range.dart';
import 'core/ranges/offset_range.dart';
import 'diff/range_mapping.dart';
import 'encoded_token_attributes.dart';
import 'language_selector.dart';
import 'model.dart';
import 'text_model_edit_source.dart';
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

/// A place in the syntax tree of a text.
class const SyntaxNode({
  required final int startIndex,
  required final int endIndex,
  required final Position startPosition,
  required final Position endPosition,
});

/// What a query finds in the syntax tree of a text.
class const QueryCapture({
  /// The name that the query gives it, such as `keyword`.
  required final String name,
  final String? text,
  required final SyntaxNode node,

  /// The language of the text there, which can stand in another one.
  required final LanguageId encodedLanguageId,
});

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

/// A symbol in one of the two texts of a structural diff.
@immutable
class const StructuralDiffItem({
  required final String name,
  final String? detail,
  required final SymbolKind kind,
  required final Range range,

  /// Lies within [range].
  final Range? selectionRange,
});

/// What part of a symbol has changed.
enum StructuralDiffClassification {
  declaration,
  header,
  implementation,
  dependency,
  other,
}

/// A part of a change of the text, and what it means.
@immutable
class const StructuralDiffCoverage({
  /// The index of the change that the provider was given.
  required final int textChangeIndex,
  required final Range range,
  required final StructuralDiffClassification classification,
  final bool isTest = false,
});

/// A symbol in one or both texts, with its changes and those in it. The root
/// stands for the whole text, also when nothing has changed.
@immutable
class const StructuralDiffNode({
  required final String id,
  final StructuralDiffItem? originalItem,
  final StructuralDiffItem? modifiedItem,
  final List<StructuralDiffCoverage> originalChanges = const [],
  final List<StructuralDiffCoverage> modifiedChanges = const [],
  final List<StructuralDiffNode> children = const [],
});

@immutable
class const StructuralDiff({
  required final StructuralDiffNode root,
  required final bool isIncomplete,
});

/// A [StructuralDiff] with the changes of the text that it explains.
class const StructuralDiffResult({
  required super.root,
  required super.isIncomplete,
  required final List<RangeMapping> changes,
}) extends StructuralDiff;

abstract interface class IStructuralDiffProvider {
  /// Explains [changes], which are all changes between the two texts.
  ProviderResult<StructuralDiff> provideStructuralDiff(
    ITextModel originalModel,
    ITextModel modifiedModel,
    List<RangeMapping> changes,
    CancellationToken token,
  );
}

/// A part of the text that opens something.
@immutable
class const DocumentLink._(
  final Range range,

  /// A [String], a [ResourceUri] or null.
  final Object? _target,
  final String? tooltip,
) {
  /// Without a [url], or with an empty one, the editor asks
  /// [ILinkProvider.resolveLink] when the user opens the link.
  const new(Range range, {String? url, String? tooltip})
    : this._(range, url, tooltip);

  const new uri(Range range, ResourceUri uri, {String? tooltip})
    : this._(range, uri, tooltip);

  /// The target as a text, if it is not a [uri]. It can be a path or one that
  /// is not well-formed.
  String? get url => switch (_target) {
    final String url => url,
    _ => null,
  };

  ResourceUri? get uri => switch (_target) {
    final ResourceUri uri => uri,
    _ => null,
  };
}

/// Links that the editor disposes of when it needs them no longer.
///
/// A provider that has something to free then extends this class.
class DocumentLinkList(final List<DocumentLink> links) implements IDisposable {
  @override
  void dispose() {}
}

/// See [LinkProviderDefaults] for what a provider can leave out.
abstract interface class ILinkProvider {
  ProviderResult<DocumentLinkList> provideLinks(
    ITextModel model,
    CancellationToken token,
  );

  /// Finds the target of a link that has none. Null if the provider gives all
  /// of them at once.
  ProviderResult<DocumentLink> Function(
    DocumentLink link,
    CancellationToken token,
  )?
  get resolveLink;
}

mixin LinkProviderDefaults implements ILinkProvider {
  @override
  ProviderResult<DocumentLink> Function(
    DocumentLink link,
    CancellationToken token,
  )?
  get resolveLink => null;
}

/// A color in a text. All four numbers are from 0 to 1.
@immutable
class const DocumentColor({
  required final double red,
  required final double green,
  required final double blue,
  required final double alpha,
});

/// A way to write a color.
@immutable
class const ColorPresentation(
  final String label, {

  /// What to change if the user chooses this one. Null means that the [label]
  /// replaces the color.
  final TextReplacement? textEdit,
  final List<TextReplacement> additionalTextEdits = const [],
});

@immutable
class const ColorInformation(final Range range, final DocumentColor color);

abstract interface class IDocumentColorProvider {
  ProviderResult<List<ColorInformation>> provideDocumentColors(
    ITextModel model,
    CancellationToken token,
  );

  /// The ways to write the color of [colorInfo].
  ProviderResult<List<ColorPresentation>> provideColorPresentations(
    ITextModel model,
    ColorInformation colorInfo,
    CancellationToken token,
  );
}

abstract interface class ISelectionRangeProvider {
  /// For each of [positions], the ranges around it to which the selection can
  /// grow.
  ProviderResult<List<List<Range>>> provideSelectionRanges(
    ITextModel model,
    List<Position> positions,
    CancellationToken token,
  );
}

/// See [FoldingRangeProviderDefaults] for what a provider can leave out.
abstract interface class IFoldingRangeProvider {
  /// Tells an application which provider this is, when it chooses one.
  String? get id;

  /// Tells that the ranges have changed.
  Event<void> get onDidChange;

  ProviderResult<List<FoldingRange>> provideFoldingRanges(
    ITextModel model,
    CancellationToken token,
  );
}

mixin FoldingRangeProviderDefaults implements IFoldingRangeProvider {
  @override
  String? get id => null;

  @override
  Event<void> get onDidChange => Event.none;
}

/// Lines that can be folded: from the end of the line [start] to the end of the
/// line [end].
@immutable
class const FoldingRange(
  final int start,
  final int end, {

  /// Commands such as "Fold All Block Comments" go by it.
  final FoldingRangeKind? kind,
});

/// The kind of a [FoldingRange]. A provider can have others than those here.
extension type const FoldingRangeKind(String value) {
  static const comment = FoldingRangeKind('comment');
  static const imports = FoldingRangeKind('imports');

  /// Such as from `#region` to `#endregion`.
  static const region = FoldingRangeKind('region');
}

/// Something that the user can start by its name.
@immutable
class const Command({
  required final String id,
  required final String title,
  final String? tooltip,
  final List<Object?> arguments = const [],
});

/// A [command] that the editor shows above a line.
class CodeLens(
  /// The editor moves it with the text.
  var Range range, {

  /// Without it, the editor asks [ICodeLensProvider.resolveCodeLens] when the
  /// lens becomes visible, and sets it.
  var Command? command,
});

/// Code lenses that the editor disposes of when it needs them no longer.
///
/// A provider that has something to free then extends this class.
class CodeLensList(final List<CodeLens> lenses) implements IDisposable {
  @override
  void dispose() {}
}

/// See [CodeLensProviderDefaults] for what a provider can leave out.
abstract interface class ICodeLensProvider {
  /// Tells that the lenses have changed.
  Event<void> get onDidChange;

  ProviderResult<CodeLensList> provideCodeLenses(
    ITextModel model,
    CancellationToken token,
  );

  /// Finds the command of a lens that has none. Null if the provider gives all
  /// of them at once.
  ProviderResult<CodeLens> Function(
    ITextModel model,
    CodeLens codeLens,
    CancellationToken token,
  )?
  get resolveCodeLens;
}

mixin CodeLensProviderDefaults implements ICodeLensProvider {
  @override
  Event<void> get onDidChange => Event.none;

  @override
  ProviderResult<CodeLens> Function(
    ITextModel model,
    CodeLens codeLens,
    CancellationToken token,
  )?
  get resolveCodeLens => null;
}

enum InlayHintKind { type, parameter }

@immutable
class const InlayHintLabelPart(
  final String label, {
  final MarkupContent? tooltip,
  final Command? command,

  /// Where the user goes with this part.
  final Location? location,
});

/// A text that the editor shows between those of the file.
class InlayHint._(
  final Position position,

  /// A [String], or a list of [InlayHintLabelPart].
  var Object _label, {
  var MarkupContent? tooltip,

  /// What to change when the user takes the hint into the text.
  var List<TextReplacement>? textEdits,
  final InlayHintKind? kind,
  required final bool paddingLeft,
  required final bool paddingRight,
}) {
  new(
    Position position,
    String label, {
    MarkupContent? tooltip,
    List<TextReplacement>? textEdits,
    InlayHintKind? kind,
    bool paddingLeft = false,
    bool paddingRight = false,
  }) : this._(
         position,
         label,
         tooltip: tooltip,
         textEdits: textEdits,
         kind: kind,
         paddingLeft: paddingLeft,
         paddingRight: paddingRight,
       );

  new parts(
    Position position,
    List<InlayHintLabelPart> parts, {
    MarkupContent? tooltip,
    List<TextReplacement>? textEdits,
    InlayHintKind? kind,
    bool paddingLeft = false,
    bool paddingRight = false,
  }) : this._(
         position,
         parts,
         tooltip: tooltip,
         textEdits: textEdits,
         kind: kind,
         paddingLeft: paddingLeft,
         paddingRight: paddingRight,
       );

  /// The label. One that is a single text is a list of one part, which is made
  /// anew with every call.
  List<InlayHintLabelPart> get parts => switch (_label) {
    final List<InlayHintLabelPart> parts => parts,
    final label => [InlayHintLabelPart(label as String)],
  };

  /// The part of the label at [index], or all of it if it is a single text. The
  /// [index] can be older than the last [update].
  InlayHintLabelPart partAt(int index) => switch (_label) {
    final List<InlayHintLabelPart> parts => parts[index],
    final label => InlayHintLabelPart(label as String),
  };

  /// Takes over what [resolved] adds, which
  /// [IInlayHintsProvider.resolveInlayHint] gave for this hint.
  void update(InlayHint resolved) {
    tooltip = resolved.tooltip ?? tooltip;
    _label = resolved._label;
    textEdits = resolved.textEdits ?? textEdits;
  }
}

/// Hints that the editor disposes of when it needs them no longer.
///
/// A provider that has something to free then extends this class.
class InlayHintList(final List<InlayHint> hints) implements IDisposable {
  @override
  void dispose() {}
}

/// See [InlayHintsProviderDefaults] for what a provider can leave out.
abstract interface class IInlayHintsProvider {
  /// The name of the provider for the user, if it has one.
  String? get displayName;

  /// Tells that the hints have changed. Null means that they never do: the
  /// editor then takes no notice of a provider that has no hints for a text.
  Event<void>? get onDidChangeInlayHints;

  ProviderResult<InlayHintList> provideInlayHints(
    ITextModel model,
    Range range,
    CancellationToken token,
  );

  /// Finds the tooltip, the edits and the commands of a hint. Null if the
  /// provider gives all of them at once.
  ProviderResult<InlayHint> Function(InlayHint hint, CancellationToken token)?
  get resolveInlayHint;
}

mixin InlayHintsProviderDefaults implements IInlayHintsProvider {
  @override
  String? get displayName => null;

  @override
  Event<void>? get onDidChangeInlayHints => null;

  @override
  ProviderResult<InlayHint> Function(InlayHint hint, CancellationToken token)?
  get resolveInlayHint => null;
}

/// What the numbers in [SemanticTokens.data] stand for.
@immutable
class const SemanticTokensLegend({
  required final List<String> tokenTypes,
  required final List<String> tokenModifiers,
});

/// The tokens of a text, or how they differ from the last ones.
@immutable
sealed class const SemanticTokensResult(
  /// By this the provider knows the tokens again.
  final String? resultId,
);

final class const SemanticTokens(
  /// Five numbers for each token: the lines since the last one, the characters
  /// since the last one in the same line, the length, the type and the
  /// modifiers.
  final Uint32List data, {
  String? resultId,
}) extends SemanticTokensResult {
  this : super(resultId);
}

/// A change of [SemanticTokens.data].
@immutable
class const SemanticTokensEdit({
  required final int start,
  required final int deleteCount,

  /// What to insert.
  final Uint32List? data,
});

final class const SemanticTokensEdits(
  final List<SemanticTokensEdit> edits, {
  String? resultId,
}) extends SemanticTokensResult {
  this : super(resultId);
}

/// See [DocumentSemanticTokensProviderDefaults] for what a provider can leave
/// out.
abstract interface class IDocumentSemanticTokensProvider {
  /// Tells that the tokens have changed.
  Event<void> get onDidChange;

  SemanticTokensLegend get legend;

  /// With the [lastResultId] the provider can give [SemanticTokensEdits].
  ProviderResult<SemanticTokensResult> provideDocumentSemanticTokens(
    ITextModel model,
    String? lastResultId,
    CancellationToken token,
  );

  /// Tells that the editor will not ask for edits of these tokens.
  void releaseDocumentSemanticTokens(String? resultId);
}

mixin DocumentSemanticTokensProviderDefaults
    implements IDocumentSemanticTokensProvider {
  @override
  Event<void> get onDidChange => Event.none;
}

/// See [DocumentRangeSemanticTokensProviderDefaults] for what a provider can
/// leave out.
abstract interface class IDocumentRangeSemanticTokensProvider {
  /// Tells that the tokens have changed.
  Event<void> get onDidChange;

  SemanticTokensLegend get legend;

  ProviderResult<SemanticTokens> provideDocumentRangeSemanticTokens(
    ITextModel model,
    Range range,
    CancellationToken token,
  );
}

mixin DocumentRangeSemanticTokensProviderDefaults
    implements IDocumentRangeSemanticTokensProvider {
  @override
  Event<void> get onDidChange => Event.none;
}

/// What a [CompletionItem] stands for. `index` is the number of upstream, which
/// a store of the last choices can have kept.
enum CompletionItemKind(
  final String _key,
  final String _message,

  /// The icon in front of the item.
  final ThemeIcon icon,
) {
  method('method', 'Method', ThemeIcon('symbol-method')),
  function('function', 'Function', ThemeIcon('symbol-function')),
  constructor('constructor', 'Constructor', ThemeIcon('symbol-constructor')),
  field('field', 'Field', ThemeIcon('symbol-field')),
  variable('variable', 'Variable', ThemeIcon('symbol-variable')),
  classType('class', 'Class', ThemeIcon('symbol-class')),
  struct('struct', 'Struct', ThemeIcon('symbol-struct')),
  interface('interface', 'Interface', ThemeIcon('symbol-interface')),
  module('module', 'Module', ThemeIcon('symbol-module')),
  property('property', 'Property', ThemeIcon('symbol-property')),
  event('event', 'Event', ThemeIcon('symbol-event')),
  operator('operator', 'Operator', ThemeIcon('symbol-operator')),
  unit('unit', 'Unit', ThemeIcon('symbol-unit')),
  value('value', 'Value', ThemeIcon('symbol-value')),
  constant('constant', 'Constant', ThemeIcon('symbol-constant')),
  enumType('enum', 'Enum', ThemeIcon('symbol-enum')),
  enumMember('enumMember', 'Enum Member', ThemeIcon('symbol-enum-member')),
  keyword('keyword', 'Keyword', ThemeIcon('symbol-keyword')),
  text('text', 'Text', ThemeIcon('symbol-text')),
  color('color', 'Color', ThemeIcon('symbol-color')),
  file('file', 'File', ThemeIcon('symbol-file')),
  reference('reference', 'Reference', ThemeIcon('symbol-reference')),
  customColor('customcolor', 'Custom Color', ThemeIcon('symbol-customcolor')),
  folder('folder', 'Folder', ThemeIcon('symbol-folder')),
  typeParameter(
    'typeParameter',
    'Type Parameter',
    ThemeIcon('symbol-type-parameter'),
  ),
  user('user', 'User', ThemeIcon('account')),
  issue('issue', 'Issue', ThemeIcon('issues')),
  tool('tool', 'Tool', ThemeIcon('tools')),
  snippet('snippet', 'Snippet', ThemeIcon('symbol-snippet'));

  /// The name of the kind for the user.
  String get label => _kNls.localize('suggestWidget.kind.$_key', _message);

  static final Map<String, CompletionItemKind> _byName = {
    for (final kind in values)
      if (kind != user) kind._key: kind,
    'account': user,
    'enum-member': enumMember,
    'type-parameter': typeParameter,
  };

  /// The kind with the [name] of upstream, such as `enum-member`. [property]
  /// if there is none.
  static CompletionItemKind fromName(String name) =>
      _byName[name] ?? CompletionItemKind.property;
}

/// Something that can be written at the cursor, in the list of suggestions.
///
/// Lists of them are long, so that an item is flat.
@immutable
class const CompletionItem({
  /// What the list shows. It is also what the item is sorted and found by, if
  /// it has no [sortText] or [filterText].
  required final String label,

  /// Right after the label, such as the parameters of a function.
  final String? labelDetail,

  /// At the end of the line, such as the file from which the item comes.
  final String? labelDescription,
  required final CompletionItemKind kind,

  /// Shows the label crossed out.
  final bool isDeprecated = false,

  /// More about the item, such as its type. The list shows it at the end of
  /// the line if [labelDetail] and [labelDescription] are both null.
  final String? detail,
  final MarkupContent? documentation,
  final String? sortText,
  final String? filterText,

  /// Whether the list starts with this item. Of several that match equally
  /// well the first one counts.
  final bool preselect = false,
  required final String insertText,

  /// Whether [insertText] is a snippet.
  final bool insertAsSnippet = false,

  /// Whether the further lines of [insertText] keep their own indentation
  /// instead of that of the line with the cursor.
  final bool keepWhitespace = false,

  /// What the item replaces. It is on one line and contains the position at
  /// which the suggestions were asked for. Null means the word there, or its
  /// part before the position if the user inserts instead of replacing.
  final Range? range,

  /// What the item replaces if the user inserts instead of replacing: a part
  /// of [range] from its start. Null means all of [range].
  final Range? insertRange,

  /// Each accepts the item when it is typed, and is then typed itself. They
  /// have one character.
  final List<String> commitCharacters = const [],

  /// Changes elsewhere, such as an import. They touch neither each other nor
  /// [range].
  ///
  /// Null means that [ICompletionItemProvider.resolveCompletionItem] may still
  /// find some: the editor then applies them after the text. An empty list
  /// means that there are none, and it does not wait. But the item then counts
  /// as one that changes the text, as with any other list.
  final List<TextReplacement>? additionalTextEdits,

  /// Runs after the item was accepted.
  final Command? command,

  /// Goes into the menu beside the text when the item is shown there, as an
  /// inline completion.
  final Command? action,

  /// The extension from which the item comes.
  final String? extensionId,
}) {
  this : assert(insertRange == null || range != null);

  /// This item with what a provider finds later. A subclass with data of its
  /// own overrides this.
  CompletionItem copyWith({
    String? detail,
    MarkupContent? documentation,
    List<TextReplacement>? additionalTextEdits,
    Command? command,
  }) => CompletionItem(
    label: label,
    labelDetail: labelDetail,
    labelDescription: labelDescription,
    kind: kind,
    isDeprecated: isDeprecated,
    detail: detail ?? this.detail,
    documentation: documentation ?? this.documentation,
    sortText: sortText,
    filterText: filterText,
    preselect: preselect,
    insertText: insertText,
    insertAsSnippet: insertAsSnippet,
    keepWhitespace: keepWhitespace,
    range: range,
    insertRange: insertRange,
    commitCharacters: commitCharacters,
    additionalTextEdits: additionalTextEdits ?? this.additionalTextEdits,
    command: command ?? this.command,
    action: action,
    extensionId: extensionId,
  );
}

/// Suggestions that the editor disposes of when it needs them no longer.
///
/// A provider that has something to free then extends this class.
class CompletionList(
  final List<CompletionItem> suggestions, {

  /// Whether to ask again when the user goes on typing.
  final bool isIncomplete = false,

  /// How long the provider needed, if it says so.
  final Duration? duration,
}) implements IDisposable {
  @override
  void dispose() {}
}

enum CompletionTriggerKind {
  invoke,
  triggerCharacter,

  /// The user went on typing, and [CompletionList.isIncomplete] was set.
  triggerForIncompleteCompletions,
}

/// Why suggestions are asked for.
@immutable
class const CompletionContext({
  required final CompletionTriggerKind triggerKind,

  /// The character that was typed, for
  /// [CompletionTriggerKind.triggerCharacter].
  final String? triggerCharacter,
});

/// See [CompletionItemProviderDefaults] for what a provider can leave out.
abstract interface class ICompletionItemProvider {
  /// The name of the provider for whoever looks for a fault.
  String get debugDisplayName;

  /// Each asks for suggestions when it is typed.
  List<String> get triggerCharacters;

  ProviderResult<CompletionList> provideCompletionItems(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  );

  /// Finds what takes long, such as the documentation, when the user comes to
  /// the item. It gives the whole item, see [CompletionItem.copyWith], and is
  /// asked once for each. Null if the provider gives all of it at once.
  ProviderResult<CompletionItem> Function(
    CompletionItem item,
    CancellationToken token,
  )?
  get resolveCompletionItem;
}

mixin CompletionItemProviderDefaults implements ICompletionItemProvider {
  @override
  List<String> get triggerCharacters => const [];

  @override
  ProviderResult<CompletionItem> Function(
    CompletionItem item,
    CancellationToken token,
  )?
  get resolveCompletionItem => null;
}

enum InlineCompletionTriggerKind {
  /// The user typed. One completion is enough.
  automatic,

  /// The user asked for completions and can go through several.
  explicit,
}

/// The suggestion that is selected in the list while inline completions are
/// asked for.
@immutable
class const SelectedSuggestionInfo({
  required final Range range,
  required final String text,
  required final CompletionItemKind completionKind,
  required final bool isSnippetText,
}) {
  /// Compares only the ends of the ranges, so that a selection is equal to its
  /// range here.
  @override
  bool operator ==(Object other) =>
      other is SelectedSuggestionInfo &&
      range.equalsRange(other.range) &&
      text == other.text &&
      completionKind == other.completionKind &&
      isSnippetText == other.isSnippetText;

  @override
  int get hashCode => Object.hash(
    range.startLineNumber,
    range.startColumn,
    range.endLineNumber,
    range.endColumn,
    text,
    completionKind,
    isSnippetText,
  );
}

/// Why a provider asked for a new request. It gets the same object back in
/// [InlineCompletionContext.changeHint].
class const InlineCompletionChangeHint([
  /// Whatever the provider wants to know again. A command that asks for
  /// completions can give it too.
  final Object? data,
]);

/// Why and what inline completions are asked for.
@immutable
class const InlineCompletionContext({
  required final InlineCompletionTriggerKind triggerKind,
  final SelectedSuggestionInfo? selectedSuggestionInfo,

  /// Names the request, also to the other providers.
  required final String requestUuid,

  /// Whether to give those with [InlineCompletion.isInlineEdit] or
  /// [InlineCompletion.showInlineEditMenu].
  required final bool includeInlineEdits,

  /// Whether to give those with neither of them.
  required final bool includeInlineCompletions,
  required final DateTime requestIssuedAt,

  /// Nothing is shown before.
  required final DateTime earliestShownAt,

  /// Set if [IInlineCompletionsProvider.onDidChangeInlineCompletions] or a
  /// command with such a hint led to this request.
  final InlineCompletionChangeHint? changeHint,
});

/// A text that the editor shows where it would go.
///
/// It has an [insertText], a [jumpToPosition] or a [hint]. With a
/// [jumpToPosition] the [insertText] is not used.
@immutable
class const InlineCompletion({
  /// The text to insert. If it has several lines, [range] ends at the end of
  /// its line.
  final String? insertText,

  /// Whether [insertText] is a snippet. It is shown with its defaults.
  final bool insertAsSnippet = false,

  /// What [insertText] replaces, on one line. Null means from the start of the
  /// word at the position to the end of the line.
  final Range? range,

  /// Changes elsewhere, such as an import. They touch neither each other nor
  /// [range].
  final List<TextReplacement> additionalTextEdits = const [],

  /// The text to which the ranges and [jumpToPosition] belong, if it is not
  /// the one that was asked for.
  final ResourceUri? uri,

  /// Runs after the completion was accepted.
  final Command? command,

  /// Goes into the menu beside the line.
  final Command? gutterMenuLinkAction,

  /// Runs when the completion is shown for the first time. A provider in Dart
  /// has [IInlineCompletionsProvider.handleItemDidShow] for that.
  final Command? shownCommand,

  /// Whether brackets are closed that [insertText] leaves open, and those are
  /// taken away that it closes without need.
  final bool completeBracketPairs = false,

  /// Whether this changes what is there, and is shown as a change.
  final bool isInlineEdit = false,

  /// Whether to show the menu of a change. Null means only if it is shown as
  /// one.
  final bool? showInlineEditMenu,

  /// Where the cursor must be for the completion to be shown.
  final Range? showRange,
  final InlineCompletionWarning? warning,
  final InlineCompletionHint? hint,

  /// Whether the editor may make a renaming of the change.
  final bool supportsRename = false,

  /// By this the provider knows the completion again.
  final String? correlationId,

  /// Where accepting it brings the cursor instead of inserting a text.
  final Position? jumpToPosition,

  /// Keeps the completion out of the log.
  final bool doNotLog = false,
}) {
  this : assert(insertText != null || jumpToPosition != null || hint != null);
}

/// Shown with an [InlineCompletion].
@immutable
class const InlineCompletionWarning(
  final MarkupContent message, {
  final ThemeIcon? icon,
});

/// Whether a hint looks like code or like a label.
enum InlineCompletionHintStyle { code, label }

/// What is shown for an [InlineCompletion] in place of its text.
@immutable
class const InlineCompletionHint({
  /// Where it is shown, in the text that was asked for.
  required final Range range,
  required final InlineCompletionHintStyle style,
  required final String content,
});

/// A command that goes with a list of inline completions.
@immutable
class const InlineCompletionCommand(
  final Command command, {
  final ThemeIcon? icon,
});

/// The answer of an [IInlineCompletionsProvider]. The editor gives it back in
/// [IInlineCompletionsProvider.disposeInlineCompletions].
class const InlineCompletions(
  final List<InlineCompletion> items, {
  final List<InlineCompletionCommand> commands = const [],

  /// Whether the list of suggestions stays away while one of the [items] is
  /// shown. Null means that the settings decide.
  final bool? suppressSuggestions,

  /// Whether a completion stays the same while the user types its text.
  final bool enableForwardStability = false,
});

/// How much of a completion was accepted.
@immutable
class const PartialAcceptInfo({
  required final PartialAcceptTriggerKind kind,
  required final int acceptedLength,
});

enum PartialAcceptTriggerKind { word, line, suggest }

/// Why the editor needs [InlineCompletions] no longer.
enum InlineCompletionsDisposeReason {
  /// Another provider was faster.
  lostRace,
  tokenCancellation,

  /// It has no completion that can be shown.
  empty,
  notTaken,
  other,
}

/// What became of an [InlineCompletion].
@immutable
sealed class const InlineCompletionEndOfLifeReason();

final class const InlineCompletionAccepted({
  /// Whether the user took the other action that was offered.
  required final bool alternativeAction,
}) extends InlineCompletionEndOfLifeReason;

/// The user saw it and did not want it.
final class const InlineCompletionRejected()
    extends InlineCompletionEndOfLifeReason;

final class const InlineCompletionIgnored({
  final InlineCompletion? supersededBy,

  /// Whether the user typed something else.
  required final bool userTypingDisagreed,
}) extends InlineCompletionEndOfLifeReason;

/// The models among which the user can choose.
@immutable
class const InlineCompletionModelInfo({
  required final List<InlineCompletionModel> models,
  required final String currentModelId,
});

@immutable
class const InlineCompletionModel({
  required final String id,
  required final String name,
});

/// See [InlineCompletionsProviderDefaults] for what a provider can leave out.
///
/// The methods that tell what became of a completion get the objects that the
/// provider gave. One that gives a subclass can declare the parameters
/// `covariant`.
abstract interface class IInlineCompletionsProvider {
  /// The name of the provider for the user, if it has one.
  String? get displayName;
  ProviderId? get providerId;

  /// The group of the provider, for [yieldsToGroupIds] and [excludesGroupIds].
  /// Several can have the same.
  String? get groupId;

  /// The providers that go first: this one is asked only if none of them has
  /// a completion to show.
  List<String> get yieldsToGroupIds;

  /// The providers that are not asked together with this one.
  List<String> get excludesGroupIds;

  /// How long to wait after the user has typed. Null leaves it to the editor.
  Duration? get debounceDelay;

  /// Asks for a new request.
  Event<InlineCompletionChangeHint?> get onDidChangeInlineCompletions;

  /// The models of the provider, if the user can choose.
  InlineCompletionModelInfo? get modelInfo;

  ProviderResult<InlineCompletions> provideInlineCompletions(
    ITextModel model,
    Position position,
    InlineCompletionContext context,
    CancellationToken token,
  );

  /// Called when the user has chosen one of [modelInfo].
  Future<void> setModelId(String modelId);

  /// Called when [item] is shown. [updatedInsertText] is its text with the
  /// brackets of [InlineCompletion.completeBracketPairs].
  void handleItemDidShow(
    InlineCompletions completions,
    InlineCompletion item,
    String updatedInsertText,
    EditDeltaInfo editDeltaInfo,
  );

  void handlePartialAccept(
    InlineCompletions completions,
    InlineCompletion item,
    PartialAcceptInfo info,
  );

  /// Called once for each item, when it is no longer used.
  void handleEndOfLifetime(
    InlineCompletions completions,
    InlineCompletion item,
    InlineCompletionEndOfLifeReason reason,
  );

  /// Called when the editor needs [completions] no longer.
  void disposeInlineCompletions(
    InlineCompletions completions,
    InlineCompletionsDisposeReason reason,
  );
}

mixin InlineCompletionsProviderDefaults implements IInlineCompletionsProvider {
  @override
  String? get displayName => null;

  @override
  ProviderId? get providerId => null;

  @override
  String? get groupId => null;

  @override
  List<String> get yieldsToGroupIds => const [];

  @override
  List<String> get excludesGroupIds => const [];

  @override
  Duration? get debounceDelay => null;

  @override
  Event<InlineCompletionChangeHint?> get onDidChangeInlineCompletions =>
      Event.none;

  @override
  InlineCompletionModelInfo? get modelInfo => null;

  @override
  Future<void> setModelId(String modelId) async {}

  @override
  void handleItemDidShow(
    InlineCompletions completions,
    InlineCompletion item,
    String updatedInsertText,
    EditDeltaInfo editDeltaInfo,
  ) {}

  @override
  void handlePartialAccept(
    InlineCompletions completions,
    InlineCompletion item,
    PartialAcceptInfo info,
  ) {}

  @override
  void handleEndOfLifetime(
    InlineCompletions completions,
    InlineCompletion item,
    InlineCompletionEndOfLifeReason reason,
  ) {}
}

/// How to indent the text that a formatter writes.
@immutable
class const FormattingOptions({
  /// Size of a tab in spaces.
  required final int tabSize,

  /// Prefer spaces over tabs.
  required final bool insertSpaces,
});

/// What the user reads about a [ResourceEdit] before it is done.
@immutable
class const WorkspaceEditMetadata({
  /// Whether the user has to agree.
  required final bool needsConfirmation,
  required final String label,
  final String? description,
  final ThemeIcon? icon,
});

/// How a [ResourceFileEdit] is done.
@immutable
class const WorkspaceFileEditOptions({
  final bool overwrite = false,
  final bool ignoreIfNotExists = false,
  final bool ignoreIfExists = false,
  final bool recursive = false,

  /// Copies instead of moving.
  final bool copy = false,

  /// Whether it is about a folder.
  final bool folder = false,

  /// Deletes at once instead of moving to the trash.
  final bool skipTrashBin = false,

  /// In bytes.
  final int? maxSize,

  /// What a new file contains.
  final Future<Uint8List>? contents,
});

/// One change of a [WorkspaceEdit].
@immutable
sealed class const ResourceEdit({final WorkspaceEditMetadata? metadata});

/// Changes a text.
final class const ResourceTextEdit(
  final ResourceUri resource,
  final TextReplacement textEdit, {

  /// Whether the text is a snippet.
  final bool insertAsSnippet = false,

  /// Whether the further lines of a snippet keep their own indentation instead
  /// of that of the line with the cursor.
  final bool keepWhitespace = false,

  /// The version of the text for which the change was made. With another one
  /// nothing is changed.
  final int? versionId,
  super.metadata,
}) extends ResourceEdit;

/// Creates, deletes, moves or copies a file.
final class const ResourceFileEdit({
  /// Null if the file is new.
  final ResourceUri? oldResource,

  /// Null if the file is deleted.
  final ResourceUri? newResource,
  final WorkspaceFileEditOptions options = const WorkspaceFileEditOptions(),
  super.metadata,
}) extends ResourceEdit {
  this : assert(oldResource != null || newResource != null);
}

/// Changes of several texts and files.
@immutable
class const WorkspaceEdit(final List<ResourceEdit> edits)
    implements RenameEdits;

/// What an [IRenameProvider] answers: a [WorkspaceEdit] or a [Rejection].
sealed class RenameEdits;

/// What an [IRenameProvider] says about a position: a [RenameLocation] or a
/// [Rejection].
sealed class RenamePreparation;

/// Why something cannot be renamed.
@immutable
class const Rejection(
  /// For the user.
  final String reason,
) implements RenameEdits, RenamePreparation;

/// What is renamed.
@immutable
class const RenameLocation({
  required final Range range,

  /// The old name, with which the user starts.
  required final String text,
}) implements RenamePreparation;

/// See [RenameProviderDefaults] for what a provider can leave out.
abstract interface class IRenameProvider {
  /// If the answer is null or a [Rejection], the next provider is asked.
  ProviderResult<RenameEdits> provideRenameEdits(
    ITextModel model,
    Position position,
    String newName,
    CancellationToken token,
  );

  /// Finds out what is renamed at a position. If it is null, or all providers
  /// answer null, it is the word there. If none has a location and one gave a
  /// [Rejection], the user reads that instead.
  ProviderResult<RenamePreparation> Function(
    ITextModel model,
    Position position,
    CancellationToken token,
  )?
  get resolveRenameLocation;
}

mixin RenameProviderDefaults implements IRenameProvider {
  @override
  ProviderResult<RenamePreparation> Function(
    ITextModel model,
    Position position,
    CancellationToken token,
  )?
  get resolveRenameLocation => null;
}

/// Whether the user asked for new names.
enum NewSymbolNameTriggerKind { invoke, automatic }

/// A name that the user can choose for something that is renamed.
@immutable
class const NewSymbolName(
  final String newSymbolName, {
  final bool isAiGenerated = false,
});

/// See [NewSymbolNamesProviderDefaults] for what a provider can leave out.
abstract interface class INewSymbolNamesProvider {
  /// Whether the provider is also asked with
  /// [NewSymbolNameTriggerKind.automatic].
  FutureOr<bool> get supportsAutomaticTrigger;

  ProviderResult<List<NewSymbolName>> provideNewSymbolNames(
    ITextModel model,
    Range range,
    NewSymbolNameTriggerKind triggerKind,
    CancellationToken token,
  );
}

mixin NewSymbolNamesProviderDefaults implements INewSymbolNamesProvider {
  @override
  FutureOr<bool> get supportsAutomaticTrigger => false;
}

/// A change that the light bulb offers.
@immutable
class const CodeAction({
  required final String title,

  /// Such as `quickfix` or `refactor.extract`.
  final HierarchicalKind? kind,

  /// What it changes. Null if the provider finds it later, or if there is only
  /// a [command].
  final WorkspaceEdit? edit,

  /// Runs after the [edit].
  final Command? command,

  /// Where the problems are that it solves.
  final List<Range> diagnostics = const [],

  /// What it is about. The editor marks it while the user looks at the action.
  final List<Range> ranges = const [],

  /// Whether it is the best one for the problem, so that a key can start it.
  final bool isPreferred = false,
  final bool isAi = false,

  /// Why the user cannot take the action, if that is so.
  final String? disabledReason,
}) {
  /// A subclass with data of its own overrides this.
  CodeAction copyWith({WorkspaceEdit? edit, List<Range>? diagnostics}) =>
      CodeAction(
        title: title,
        kind: kind,
        edit: edit ?? this.edit,
        command: command,
        diagnostics: diagnostics ?? this.diagnostics,
        ranges: ranges,
        isPreferred: isPreferred,
        isAi: isAi,
        disabledReason: disabledReason,
      );
}

/// Actions that the editor disposes of when it needs them no longer.
///
/// A provider that has something to free then extends this class.
class CodeActionList(final List<CodeAction> actions) implements IDisposable {
  @override
  void dispose() {}
}

/// Whether the user asked for actions.
enum CodeActionTriggerType { invoke, auto }

/// Which actions are asked for.
@immutable
class const CodeActionContext({
  required final CodeActionTriggerType trigger,

  /// The kind that contains all actions that are wanted. Null means any.
  final HierarchicalKind? only,
});

/// A command that tells the user more about the actions of a kind.
@immutable
class const CodeActionDocumentation({
  required final HierarchicalKind kind,
  required final Command command,
});

/// See [CodeActionProviderDefaults] for what a provider can leave out.
abstract interface class ICodeActionProvider {
  /// The extension from which the provider comes.
  String? get extensionId;

  /// The kinds of the actions. The provider is not asked for others. Null
  /// means that it is asked for all.
  List<HierarchicalKind>? get providedCodeActionKinds;
  List<CodeActionDocumentation> get documentation;

  /// [CodeActionContext.trigger] tells whether the user asked. The [range] is
  /// often their [Selection] in both cases.
  ProviderResult<CodeActionList> provideCodeActions(
    ITextModel model,
    Range range,
    CodeActionContext context,
    CancellationToken token,
  );

  /// Finds [CodeAction.edit]. It is asked only if that is missing, and only
  /// this member of the answer counts. Null if the provider gives all of it at
  /// once.
  ProviderResult<CodeAction> Function(
    CodeAction action,
    CancellationToken token,
  )?
  get resolveCodeAction;

  /// Commands that come behind [actions] in the menu.
  Iterable<Command> getAdditionalMenuItems(
    CodeActionContext context,
    List<CodeAction> actions,
  );
}

mixin CodeActionProviderDefaults implements ICodeActionProvider {
  @override
  String? get extensionId => null;

  @override
  List<HierarchicalKind>? get providedCodeActionKinds => null;

  @override
  List<CodeActionDocumentation> get documentation => const [];

  @override
  ProviderResult<CodeAction> Function(
    CodeAction action,
    CancellationToken token,
  )?
  get resolveCodeAction => null;

  @override
  Iterable<Command> getAdditionalMenuItems(
    CodeActionContext context,
    List<CodeAction> actions,
  ) => const [];
}

/// What a formatter changes.
@immutable
class const FormattingEdits(
  final List<TextReplacement> edits, {

  /// The end of line for the whole text, if it changes.
  final EndOfLineSequence? eol,
});

/// See [DocumentFormattingEditProviderDefaults] for what a provider can leave
/// out.
abstract interface class IDocumentFormattingEditProvider {
  /// The extension from which the formatter comes.
  String? get extensionId;

  /// The name of the formatter for the user.
  String? get displayName;

  /// Formats the whole text.
  ProviderResult<FormattingEdits> provideDocumentFormattingEdits(
    ITextModel model,
    FormattingOptions options,
    CancellationToken token,
  );
}

mixin DocumentFormattingEditProviderDefaults
    implements IDocumentFormattingEditProvider {
  @override
  String? get extensionId => null;

  @override
  String? get displayName => null;
}

/// See [DocumentRangeFormattingEditProviderDefaults] for what a provider can
/// leave out.
abstract interface class IDocumentRangeFormattingEditProvider {
  /// The extension from which the formatter comes.
  String? get extensionId;

  /// The name of the formatter for the user.
  String? get displayName;

  /// Formats [range], or some more or less, such as all of a statement.
  ProviderResult<FormattingEdits> provideDocumentRangeFormattingEdits(
    ITextModel model,
    Range range,
    FormattingOptions options,
    CancellationToken token,
  );

  /// Formats several ranges at once. If it is null, the editor asks for each
  /// range, and again where the changes for two of them overlap.
  ProviderResult<FormattingEdits> Function(
    ITextModel model,
    List<Range> ranges,
    FormattingOptions options,
    CancellationToken token,
  )?
  get provideDocumentRangesFormattingEdits;
}

mixin DocumentRangeFormattingEditProviderDefaults
    implements IDocumentRangeFormattingEditProvider {
  @override
  String? get extensionId => null;

  @override
  String? get displayName => null;

  @override
  ProviderResult<FormattingEdits> Function(
    ITextModel model,
    List<Range> ranges,
    FormattingOptions options,
    CancellationToken token,
  )?
  get provideDocumentRangesFormattingEdits => null;
}

abstract interface class IOnTypeFormattingEditProvider {
  /// The characters after which the provider is asked.
  List<String> get autoFormatTriggerCharacters;

  /// Formats what belongs to [character], which was just typed at [position],
  /// such as the block before a `}`.
  ProviderResult<FormattingEdits> provideOnTypeFormattingEdits(
    ITextModel model,
    Position position,
    String character,
    FormattingOptions options,
    CancellationToken token,
  );
}

/// The next or the last value for a text, such as `false` for `true`.
@immutable
class const InplaceReplaceSupportResult(final Range range, final String value);

/// Before which other edits one stands back, see [DropOrPasteEdit.yieldTo].
@immutable
sealed class const DropYieldTo();

/// Those of this kind.
final class const DropYieldToKind(final HierarchicalKind kind)
    extends DropYieldTo;

/// Those with this [DropOrPasteEdit.handledMimeType].
final class const DropYieldToMimeType(final String mimeType)
    extends DropYieldTo;

/// A way to insert what is pasted or dropped.
@immutable
sealed class const DropOrPasteEdit({
  /// The name of the way for the user, who can choose among several.
  required final String title,
  final HierarchicalKind? kind,

  /// The type of the data from which the edit was made.
  final String? handledMimeType,

  /// The edits that come before this one.
  final List<DropYieldTo> yieldTo = const [],
  required final String insertText,

  /// Whether [insertText] is a snippet.
  final bool insertAsSnippet = false,

  /// Changes elsewhere, also of other files.
  final WorkspaceEdit? additionalEdit,
});

class const DocumentPasteEdit({
  required super.title,
  required HierarchicalKind super.kind,
  super.handledMimeType,
  super.yieldTo,
  required super.insertText,
  super.insertAsSnippet,
  super.additionalEdit,
}) extends DropOrPasteEdit {
  @override
  HierarchicalKind get kind => super.kind!;
}

class const DocumentDropEdit({
  required super.title,
  super.kind,
  super.handledMimeType,
  super.yieldTo,
  required super.insertText,
  super.insertAsSnippet,
  super.additionalEdit,
}) extends DropOrPasteEdit;

enum DocumentPasteTriggerKind {
  /// The user pasted.
  automatic,

  /// The user asked for the ways to paste.
  pasteAs,
}

/// Which ways to paste are asked for.
@immutable
class const DocumentPasteContext({
  required final DocumentPasteTriggerKind triggerKind,

  /// The kind that contains all edits that are wanted. Null means any.
  final HierarchicalKind? only,
});

/// Ways to paste that the editor disposes of when it needs them no longer.
///
/// A provider that has something to free then extends this class.
class DocumentPasteEditsSession(final List<DocumentPasteEdit> edits)
    implements IDisposable {
  @override
  void dispose() {}
}

/// See [DocumentPasteEditProviderDefaults] for what a provider can leave out.
abstract interface class IDocumentPasteEditProvider {
  /// The name by which the provider can be asked for alone.
  String? get id;

  /// The types that [prepareDocumentPaste] adds.
  List<String> get copyMimeTypes;

  /// The types of which one must be there for the provider to be asked. They
  /// can be patterns, see [IReadonlyVSDataTransfer.matches].
  List<String> get pasteMimeTypes;

  /// The kinds of the edits.
  List<HierarchicalKind> get providedPasteEditKinds;

  /// Adds more to what the user copies from [ranges]. Null if the provider
  /// only pastes.
  Future<IReadonlyVSDataTransfer?> Function(
    ITextModel model,
    List<Range> ranges,
    IReadonlyVSDataTransfer dataTransfer,
    CancellationToken token,
  )?
  get prepareDocumentPaste;

  ProviderResult<DocumentPasteEditsSession> provideDocumentPasteEdits(
    ITextModel model,
    List<Range> ranges,
    IReadonlyVSDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  );

  /// Finds the text and [DropOrPasteEdit.additionalEdit] of the edit that the
  /// user takes. Only these members of the answer count. Null if the provider
  /// gives all of it at once.
  Future<DocumentPasteEdit> Function(
    DocumentPasteEdit edit,
    CancellationToken token,
  )?
  get resolveDocumentPasteEdit;
}

mixin DocumentPasteEditProviderDefaults implements IDocumentPasteEditProvider {
  @override
  String? get id => null;

  @override
  List<String> get copyMimeTypes => const [];

  @override
  Future<IReadonlyVSDataTransfer?> Function(
    ITextModel model,
    List<Range> ranges,
    IReadonlyVSDataTransfer dataTransfer,
    CancellationToken token,
  )?
  get prepareDocumentPaste => null;

  @override
  ProviderResult<DocumentPasteEditsSession> provideDocumentPasteEdits(
    ITextModel model,
    List<Range> ranges,
    IReadonlyVSDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) => null;

  @override
  Future<DocumentPasteEdit> Function(
    DocumentPasteEdit edit,
    CancellationToken token,
  )?
  get resolveDocumentPasteEdit => null;
}

/// Ways to drop that the editor disposes of when it needs them no longer.
///
/// A provider that has something to free then extends this class.
class DocumentDropEditsSession(final List<DocumentDropEdit> edits)
    implements IDisposable {
  @override
  void dispose() {}
}

/// See [DocumentDropEditProviderDefaults] for what a provider can leave out.
abstract interface class IDocumentDropEditProvider {
  /// The types of which one must be there for the provider to be asked. They
  /// can be patterns, see [IReadonlyVSDataTransfer.matches]. Null means that
  /// it is always asked.
  List<String>? get dropMimeTypes;

  ProviderResult<DocumentDropEditsSession> provideDocumentDropEdits(
    ITextModel model,
    Position position,
    IReadonlyVSDataTransfer dataTransfer,
    CancellationToken token,
  );
}

mixin DocumentDropEditProviderDefaults implements IDocumentDropEditProvider {
  @override
  List<String>? get dropMimeTypes => null;
}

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
