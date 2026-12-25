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
import 'core/edits/text_edit.dart';
import 'core/position.dart';
import 'core/range.dart';
import 'core/ranges/offset_range.dart';
import 'diff/range_mapping.dart';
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
