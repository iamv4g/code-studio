import 'dart:typed_data';

import 'package:donaco/src/base/common/cancellation.dart';
import 'package:donaco/src/base/common/data_transfer.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/hierarchical_kind.dart';
import 'package:donaco/src/base/common/html_content.dart';
import 'package:donaco/src/base/common/themables.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:donaco/src/editor/common/core/edits/text_edit.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/selection.dart';
import 'package:donaco/src/editor/common/diff/range_mapping.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/text_model_edit_source.dart';
import 'package:donaco/src/nls.dart' as nls;
import 'package:test/test.dart';

// Our own: upstream has no tests for languages.ts.

class _Signatures
    with SignatureHelpProviderDefaults
    implements ISignatureHelpProvider {
  @override
  ProviderResult<SignatureHelpResult> provideSignatureHelp(
    ITextModel model,
    Position position,
    CancellationToken token,
    SignatureHelpContext context,
  ) => null;
}

class _Symbols
    with DocumentSymbolProviderDefaults
    implements IDocumentSymbolProvider {
  @override
  ProviderResult<List<DocumentSymbol>> provideDocumentSymbols(
    ITextModel model,
    CancellationToken token,
  ) => null;
}

class _NamedSymbols extends _Symbols {
  @override
  String get displayName => 'Outline';
}

class _InlineValues
    with InlineValuesProviderDefaults
    implements IInlineValuesProvider {
  @override
  ProviderResult<List<InlineValue>> provideInlineValues(
    ITextModel model,
    Range viewPort,
    InlineValueContext context,
    CancellationToken token,
  ) => null;
}

class _Completions
    with CompletionItemProviderDefaults
    implements ICompletionItemProvider {
  @override
  String get debugDisplayName => 'test';

  @override
  ProviderResult<CompletionList> provideCompletionItems(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  ) => null;
}

class _InlineCompletions
    with InlineCompletionsProviderDefaults
    implements IInlineCompletionsProvider {
  @override
  ProviderResult<InlineCompletions> provideInlineCompletions(
    ITextModel model,
    Position position,
    InlineCompletionContext context,
    CancellationToken token,
  ) => null;

  @override
  void disposeInlineCompletions(
    InlineCompletions completions,
    InlineCompletionsDisposeReason reason,
  ) {}
}

class const _OwnInlineCompletion(final String data) extends InlineCompletion {
  this : super(insertText: 'a');
}

class _OwnInlineCompletions extends _InlineCompletions {
  final List<String> shown = [];

  @override
  void handleItemDidShow(
    InlineCompletions completions,
    covariant _OwnInlineCompletion item,
    String updatedInsertText,
    EditDeltaInfo editDeltaInfo,
  ) => shown.add(item.data);
}

const _kDelta = EditDeltaInfo(
  linesAdded: 0,
  linesRemoved: 0,
  charsAdded: 1,
  charsRemoved: 0,
);

class _Rename(final RenameEdits? answer)
    with RenameProviderDefaults
    implements IRenameProvider {
  @override
  ProviderResult<RenameEdits> provideRenameEdits(
    ITextModel model,
    Position position,
    String newName,
    CancellationToken token,
  ) => answer;
}

class _NewNames
    with NewSymbolNamesProviderDefaults
    implements INewSymbolNamesProvider {
  @override
  ProviderResult<List<NewSymbolName>> provideNewSymbolNames(
    ITextModel model,
    Range range,
    NewSymbolNameTriggerKind triggerKind,
    CancellationToken token,
  ) => const [NewSymbolName('a')];
}

class _CodeActions
    with CodeActionProviderDefaults
    implements ICodeActionProvider {
  @override
  ProviderResult<CodeActionList> provideCodeActions(
    ITextModel model,
    Range range,
    CodeActionContext context,
    CancellationToken token,
  ) => CodeActionList(const []);
}

class _Formatter
    with DocumentFormattingEditProviderDefaults
    implements IDocumentFormattingEditProvider {
  @override
  ProviderResult<FormattingEdits> provideDocumentFormattingEdits(
    ITextModel model,
    FormattingOptions options,
    CancellationToken token,
  ) => null;
}

class _RangeFormatter
    with DocumentRangeFormattingEditProviderDefaults
    implements IDocumentRangeFormattingEditProvider {
  @override
  ProviderResult<FormattingEdits> provideDocumentRangeFormattingEdits(
    ITextModel model,
    Range range,
    FormattingOptions options,
    CancellationToken token,
  ) => null;
}

class _Paste
    with DocumentPasteEditProviderDefaults
    implements IDocumentPasteEditProvider {
  @override
  List<String> get pasteMimeTypes => const ['text/html'];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => const [
    HierarchicalKind('html'),
  ];
}

class _NoModel implements ITextModel {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoData implements IReadonlyVSDataTransfer {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Drop
    with DocumentDropEditProviderDefaults
    implements IDocumentDropEditProvider {
  @override
  ProviderResult<DocumentDropEditsSession> provideDocumentDropEdits(
    ITextModel model,
    Position position,
    IReadonlyVSDataTransfer dataTransfer,
    CancellationToken token,
  ) => null;
}

class _Links with LinkProviderDefaults implements ILinkProvider {
  @override
  ProviderResult<DocumentLinkList> provideLinks(
    ITextModel model,
    CancellationToken token,
  ) => null;
}

class _ResolvingLinks extends _Links {
  @override
  ProviderResult<DocumentLink> Function(
    DocumentLink link,
    CancellationToken token,
  )
  get resolveLink => _resolve;

  DocumentLink _resolve(DocumentLink link, CancellationToken token) =>
      DocumentLink(link.range, url: 'a:b');
}

class _Folding
    with FoldingRangeProviderDefaults
    implements IFoldingRangeProvider {
  @override
  ProviderResult<List<FoldingRange>> provideFoldingRanges(
    ITextModel model,
    CancellationToken token,
  ) => null;
}

class _Lenses with CodeLensProviderDefaults implements ICodeLensProvider {
  @override
  ProviderResult<CodeLensList> provideCodeLenses(
    ITextModel model,
    CancellationToken token,
  ) => null;
}

class _Hints with InlayHintsProviderDefaults implements IInlayHintsProvider {
  @override
  ProviderResult<InlayHintList> provideInlayHints(
    ITextModel model,
    Range range,
    CancellationToken token,
  ) => null;
}

const _kLegend = SemanticTokensLegend(tokenTypes: [], tokenModifiers: []);

class _Tokens
    with DocumentSemanticTokensProviderDefaults
    implements IDocumentSemanticTokensProvider {
  @override
  SemanticTokensLegend get legend => _kLegend;

  @override
  ProviderResult<SemanticTokensResult> provideDocumentSemanticTokens(
    ITextModel model,
    String? lastResultId,
    CancellationToken token,
  ) => null;

  @override
  void releaseDocumentSemanticTokens(String? resultId) {}
}

class _RangeTokens
    with DocumentRangeSemanticTokensProviderDefaults
    implements IDocumentRangeSemanticTokensProvider {
  @override
  SemanticTokensLegend get legend => _kLegend;

  @override
  ProviderResult<SemanticTokens> provideDocumentRangeSemanticTokens(
    ITextModel model,
    Range range,
    CancellationToken token,
  ) => null;
}

void main() {
  const range = Range(1, 2, 3, 4);

  test('what a provider can leave out', () {
    final signatures = _Signatures();
    expect(signatures.signatureHelpTriggerCharacters, isEmpty);
    expect(signatures.signatureHelpRetriggerCharacters, isEmpty);
    expect(_Symbols().displayName, isNull);
    expect(_NamedSymbols().displayName, 'Outline');
    expect(_InlineValues().onDidChangeInlineValues, same(Event.none));
    expect(_Links().resolveLink, isNull);
    expect(_Folding().id, isNull);
    expect(_Folding().onDidChange, same(Event.none));
    expect(_Lenses().onDidChange, same(Event.none));
    expect(_Lenses().resolveCodeLens, isNull);
    expect(_Hints().displayName, isNull);
    // The editor forgets a provider that has no hints and no event.
    expect(_Hints().onDidChangeInlayHints, isNull);
    expect(_Hints().resolveInlayHint, isNull);
    expect(_Tokens().onDidChange, same(Event.none));
    expect(_RangeTokens().onDidChange, same(Event.none));
  });

  test('what a value has by default', () {
    const hover = Hover(contents: [MarkdownString('text')]);
    expect(hover.canIncreaseVerbosity, isFalse);
    expect(hover.canDecreaseVerbosity, isFalse);

    // Upstream paints a highlight without a kind as one that is read.
    expect(const DocumentHighlight(range).kind, DocumentHighlightKind.read);

    const symbol = DocumentSymbol(
      name: 'a',
      kind: .file,
      range: range,
      selectionRange: range,
    );
    expect(symbol.detail, isEmpty);
    expect(symbol.isDeprecated, isFalse);
    expect(symbol.children, isEmpty);

    expect(const SignatureInformation(label: 'f()').parameters, isEmpty);

    expect(const Command(id: 'a', title: 'A').arguments, isEmpty);
    expect(const ColorPresentation('red').additionalTextEdits, isEmpty);

    const node = StructuralDiffNode(id: 'a');
    expect(node.originalChanges, isEmpty);
    expect(node.modifiedChanges, isEmpty);
    expect(node.children, isEmpty);
    expect(
      const StructuralDiffCoverage(
        textChangeIndex: 0,
        range: range,
        classification: .other,
      ).isTest,
      isFalse,
    );
  });

  test('a link has a text, an address or no target yet', () async {
    final uri = ResourceUri.parse('file:///a');
    const link = DocumentLink(range, tooltip: 'tip');
    expect((link.url, link.uri, link.tooltip), (null, null, 'tip'));
    final withUri = DocumentLink.uri(range, uri, tooltip: 'tip');
    expect((withUri.url, withUri.uri), (null, uri));
    expect((withUri.range, withUri.tooltip), (range, 'tip'));

    final resolved = await _ResolvingLinks().resolveLink(link, .none);
    expect((resolved?.url, resolved?.uri), ('a:b', null));
    expect(resolved?.range, range);
  });

  test('a kind of folding is its name', () {
    expect(
      <FoldingRangeKind>[.comment, .imports, .region].map((k) => k.value),
      ['comment', 'imports', 'region'],
    );
    expect(const FoldingRangeKind('region') == .region, isTrue);
  });

  group('an inlay hint', () {
    const position = Position(1, 2);

    test('has a text or parts', () {
      expect(InlayHint(position, 'a').parts.single.label, 'a');
      const parts = [InlayHintLabelPart('a'), InlayHintLabelPart('b')];
      expect(InlayHint.parts(position, parts).parts, same(parts));
    });

    test('keeps what it is given', () {
      for (final hint in [
        InlayHint(
          position,
          'a',
          tooltip: const PlainText('tip'),
          textEdits: const [TextReplacement(range, 'x')],
          kind: .parameter,
          paddingLeft: true,
        ),
        InlayHint.parts(
          position,
          const [InlayHintLabelPart('a')],
          tooltip: const PlainText('tip'),
          textEdits: const [TextReplacement(range, 'x')],
          kind: .parameter,
          paddingLeft: true,
        ),
      ]) {
        expect(hint.position, position);
        expect(hint.tooltip?.value, 'tip');
        expect(hint.textEdits?.single.text, 'x');
        expect(hint.kind, InlayHintKind.parameter);
        expect((hint.paddingLeft, hint.paddingRight), (true, false));
      }
      for (final hint in [
        InlayHint(position, 'a', paddingRight: true),
        InlayHint.parts(position, const [], paddingRight: true),
      ]) {
        expect((hint.paddingLeft, hint.paddingRight), (false, true));
      }
    });

    test('gives the part at an index that is older than its label', () {
      final hint = InlayHint.parts(position, const [
        InlayHintLabelPart('a'),
        InlayHintLabelPart('b'),
      ]);
      expect(hint.partAt(1).label, 'b');
      hint.update(InlayHint(position, 'ab'));
      expect(hint.partAt(1).label, 'ab');
    });

    test('takes over what was resolved, and keeps the rest', () {
      final hint = InlayHint(
        position,
        'a',
        tooltip: const PlainText('old'),
        textEdits: const [TextReplacement(range, 'x')],
      );
      hint.update(InlayHint(position, 'b'));
      expect(hint.parts.single.label, 'b');
      expect(hint.tooltip?.value, 'old');
      expect(hint.textEdits, hasLength(1));

      hint.update(
        InlayHint(
          position,
          'b',
          tooltip: const MarkdownString('new'),
          textEdits: const [],
        ),
      );
      expect(hint.tooltip?.value, 'new');
      expect(hint.textEdits, isEmpty);
    });
  });

  test('a code lens can be moved and get its command', () {
    final lens = CodeLens(range);
    expect(lens.command, isNull);
    const command = Command(id: 'a', title: 'A', arguments: [1, null]);
    lens
      ..range = const Range(5, 1, 5, 1)
      ..command = command;
    expect((lens.range, lens.command), (const Range(5, 1, 5, 1), command));
    expect(CodeLens(range, command: command).command, command);
  });

  group('CompletionItemKind', () {
    test('finds a kind by the name of upstream', () {
      const names = {
        'method': CompletionItemKind.method,
        'class': CompletionItemKind.classType,
        'enum': CompletionItemKind.enumType,
        'enum-member': CompletionItemKind.enumMember,
        'enumMember': CompletionItemKind.enumMember,
        'customcolor': CompletionItemKind.customColor,
        'type-parameter': CompletionItemKind.typeParameter,
        'typeParameter': CompletionItemKind.typeParameter,
        'account': CompletionItemKind.user,
        'snippet': CompletionItemKind.snippet,
      };
      for (final MapEntry(:key, :value) in names.entries) {
        expect(CompletionItemKind.fromName(key), value, reason: key);
      }
      // As upstream, the user is only found as an account.
      for (final name in ['user', 'classType', 'Method', '']) {
        expect(CompletionItemKind.fromName(name), CompletionItemKind.property);
      }
    });

    test('asks for its translation with the key of upstream', () {
      addTearDown(() => nls.messageLookup = null);
      nls.messageLookup = (file, key) => '$file $key';
      const prefix = 'vs/editor/common/languages suggestWidget.kind.';
      const keys =
          'method function constructor field variable class struct '
          'interface module property event operator unit value constant '
          'enum enumMember keyword text color file reference customcolor '
          'folder typeParameter user issue tool snippet';
      expect(
        [for (final kind in CompletionItemKind.values) kind.label],
        [for (final key in keys.split(' ')) '$prefix$key'],
      );
    });

    test('has the numbers of upstream', () {
      expect(CompletionItemKind.method.index, 0);
      expect(CompletionItemKind.text.index, 18);
      expect(CompletionItemKind.snippet.index, 28);
    });
  });

  group('CompletionItem', () {
    const edit = TextReplacement(range, 'import');
    const command = Command(id: 'a', title: 'A');
    const item = CompletionItem(
      label: 'label',
      labelDetail: 'labelDetail',
      labelDescription: 'labelDescription',
      kind: .method,
      isDeprecated: true,
      detail: 'detail',
      documentation: PlainText('documentation'),
      sortText: 'sortText',
      filterText: 'filterText',
      preselect: true,
      insertText: 'insertText',
      insertAsSnippet: true,
      keepWhitespace: true,
      range: Range(1, 1, 1, 5),
      insertRange: Range(1, 1, 1, 3),
      commitCharacters: ['.'],
      additionalTextEdits: [edit],
      command: command,
      action: Command(id: 'b', title: 'B'),
      extensionId: 'extension',
    );

    List<Object?> fields(CompletionItem item) => [
      item.label,
      item.labelDetail,
      item.labelDescription,
      item.kind,
      item.isDeprecated,
      item.detail,
      item.documentation,
      item.sortText,
      item.filterText,
      item.preselect,
      item.insertText,
      item.insertAsSnippet,
      item.keepWhitespace,
      item.range,
      item.insertRange,
      item.commitCharacters,
      item.additionalTextEdits,
      item.command,
      item.action,
      item.extensionId,
    ];

    test('keeps in a copy what a provider does not add', () {
      expect(fields(item.copyWith()), fields(item));
      const documentation = PlainText('more');
      final edits = [edit, edit];
      const other = Command(id: 'c', title: 'C');
      final copy = item.copyWith(
        detail: 'other',
        documentation: documentation,
        additionalTextEdits: edits,
        command: other,
      );
      expect(
        fields(copy),
        fields(item)
          ..[5] = 'other'
          ..[6] = documentation
          ..[16] = edits
          ..[17] = other,
      );
    });

    test('has no flag and no range without them', () {
      const plain = CompletionItem(label: 'a', kind: .text, insertText: 'b');
      expect(fields(plain), [
        'a',
        null,
        null,
        CompletionItemKind.text,
        false,
        null,
        null,
        null,
        null,
        false,
        'b',
        false,
        false,
        null,
        null,
        isEmpty,
        null,
        null,
        null,
        null,
      ]);
    });

    test('needs a range for the one to insert at', () {
      expect(
        () => CompletionItem(
          label: 'a',
          kind: .text,
          insertText: 'a',
          insertRange: range,
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  test('a provider of completions can leave out what is optional', () {
    final ICompletionItemProvider provider = _Completions();
    expect(provider.triggerCharacters, isEmpty);
    expect(provider.resolveCompletionItem, isNull);
    final list = CompletionList(const []);
    expect((list.isIncomplete, list.duration), (false, null));
    expect(list.dispose, returnsNormally);
  });

  group('inline completions', () {
    const info = SelectedSuggestionInfo(
      range: Range(1, 1, 1, 3),
      text: 'abc',
      completionKind: .method,
      isSnippetText: false,
    );

    test('a selected suggestion is equal by what it says', () {
      const same = SelectedSuggestionInfo(
        range: Selection(1, 3, 1, 1),
        text: 'abc',
        completionKind: .method,
        isSnippetText: false,
      );
      expect(same, info);
      expect(same.hashCode, info.hashCode);
      const others = [
        SelectedSuggestionInfo(
          range: Range(1, 1, 1, 4),
          text: 'abc',
          completionKind: .method,
          isSnippetText: false,
        ),
        SelectedSuggestionInfo(
          range: Range(1, 1, 1, 3),
          text: 'ab',
          completionKind: .method,
          isSnippetText: false,
        ),
        SelectedSuggestionInfo(
          range: Range(1, 1, 1, 3),
          text: 'abc',
          completionKind: .field,
          isSnippetText: false,
        ),
        SelectedSuggestionInfo(
          range: Range(1, 1, 1, 3),
          text: 'abc',
          completionKind: .method,
          isSnippetText: true,
        ),
      ];
      for (final other in others) {
        expect(other, isNot(info));
      }
    });

    test('one shows a text, a hint or another place', () {
      const text = InlineCompletion(insertText: 'a');
      expect(
        (
          text.insertAsSnippet,
          text.completeBracketPairs,
          text.isInlineEdit,
          text.showInlineEditMenu,
          text.supportsRename,
          text.doNotLog,
        ),
        (false, false, false, null, false, false),
      );
      expect(text.additionalTextEdits, isEmpty);
      const InlineCompletion(jumpToPosition: Position(1, 1));
      const InlineCompletion(
        hint: InlineCompletionHint(range: range, style: .label, content: 'a'),
      );
      expect(InlineCompletion.new, throwsA(isA<AssertionError>()));
      const list = InlineCompletions([text]);
      expect(list.commands, isEmpty);
      expect(
        (list.suppressSuggestions, list.enableForwardStability),
        (null, false),
      );
    });

    test('a provider can leave out what is optional', () async {
      final IInlineCompletionsProvider provider = _InlineCompletions();
      expect(provider.displayName, isNull);
      expect(provider.providerId, isNull);
      expect(provider.groupId, isNull);
      expect(provider.yieldsToGroupIds, isEmpty);
      expect(provider.excludesGroupIds, isEmpty);
      expect(provider.debounceDelay, isNull);
      expect(provider.modelInfo, isNull);
      expect(provider.onDidChangeInlineCompletions, same(Event.none));
      await provider.setModelId('a');
      const item = InlineCompletion(insertText: 'a');
      const completions = InlineCompletions([item]);
      provider
        ..handleItemDidShow(completions, item, 'a', _kDelta)
        ..handlePartialAccept(
          completions,
          item,
          const PartialAcceptInfo(kind: .word, acceptedLength: 1),
        )
        ..handleEndOfLifetime(
          completions,
          item,
          const InlineCompletionRejected(),
        );
    });

    test('a provider gets its own objects back', () {
      final provider = _OwnInlineCompletions();
      const item = _OwnInlineCompletion('b');
      (provider as IInlineCompletionsProvider).handleItemDidShow(
        const InlineCompletions([item]),
        item,
        'a',
        _kDelta,
      );
      expect(provider.shown, ['b']);
    });
  });

  group('WorkspaceEdit', () {
    final uri = ResourceUri.file('/a');
    const change = TextReplacement(range, 'a');

    test('has changes of texts and of files', () {
      final text = ResourceTextEdit(uri, change);
      expect(
        (text.insertAsSnippet, text.keepWhitespace, text.versionId),
        (false, false, null),
      );
      const metadata = WorkspaceEditMetadata(
        needsConfirmation: true,
        label: 'a',
      );
      final file = ResourceFileEdit(oldResource: uri, metadata: metadata);
      final edit = WorkspaceEdit([text, file]);
      expect(
        [for (final change in edit.edits) change.metadata],
        [null, metadata],
      );
      final options = file.options;
      expect([
        options.overwrite,
        options.ignoreIfNotExists,
        options.ignoreIfExists,
        options.recursive,
        options.copy,
        options.folder,
        options.skipTrashBin,
      ], everyElement(isFalse));
      expect((options.maxSize, options.contents), (null, null));
    });

    test('a change of a file is about one', () {
      expect(ResourceFileEdit(newResource: uri).oldResource, isNull);
      expect(ResourceFileEdit.new, throwsA(isA<AssertionError>()));
    });

    test('a provider can refuse to rename', () {
      String read(RenameEdits? answer) => switch (answer) {
        WorkspaceEdit(:final edits) => '${edits.length}',
        Rejection(:final reason) => reason,
        null => 'nothing',
      };
      String prepare(RenamePreparation preparation) => switch (preparation) {
        RenameLocation(:final text) => text,
        Rejection(:final reason) => reason,
      };
      expect(read(_Rename(const WorkspaceEdit([])).answer), '0');
      expect(read(_Rename(const Rejection('no')).answer), 'no');
      expect(read(_Rename(null).answer), 'nothing');
      expect(prepare(const Rejection('no')), 'no');
      expect(prepare(const RenameLocation(range: range, text: 'a')), 'a');
      final IRenameProvider provider = _Rename(null);
      expect(provider.resolveRenameLocation, isNull);
    });
  });

  test('new names are only asked for by the user without a word', () {
    expect(_NewNames().supportsAutomaticTrigger, isFalse);
    expect(const NewSymbolName('a').isAiGenerated, isFalse);
  });

  group('CodeAction', () {
    const edit = WorkspaceEdit([]);
    const action = CodeAction(
      title: 'title',
      kind: HierarchicalKind('quickfix'),
      edit: edit,
      command: Command(id: 'a', title: 'A'),
      diagnostics: [range],
      ranges: [range, range],
      isPreferred: true,
      isAi: true,
      disabledReason: 'no',
    );

    List<Object?> fields(CodeAction action) => [
      action.title,
      action.kind,
      action.edit,
      action.command,
      action.diagnostics,
      action.ranges,
      action.isPreferred,
      action.isAi,
      action.disabledReason,
    ];

    test('keeps in a copy what is not new', () {
      expect(fields(action.copyWith()), fields(action));
      final other = WorkspaceEdit([
        ResourceTextEdit(
          ResourceUri.file('/a'),
          const TextReplacement(range, ''),
        ),
      ]);
      expect(
        fields(action.copyWith(edit: other, diagnostics: const [])),
        fields(action)
          ..[2] = other
          ..[4] = isEmpty,
      );
    });

    test('has no flag without it', () {
      expect(fields(const CodeAction(title: 'a')), [
        'a',
        null,
        null,
        null,
        isEmpty,
        isEmpty,
        false,
        false,
        null,
      ]);
    });

    test('a provider can leave out what is optional', () {
      final ICodeActionProvider provider = _CodeActions();
      expect(provider.extensionId, isNull);
      expect(provider.providedCodeActionKinds, isNull);
      expect(provider.documentation, isEmpty);
      expect(provider.resolveCodeAction, isNull);
      expect(
        provider.getAdditionalMenuItems(
          const CodeActionContext(trigger: .invoke),
          const [action],
        ),
        isEmpty,
      );
    });
  });

  test('a formatter can leave out what is optional', () {
    final IDocumentFormattingEditProvider formatter = _Formatter();
    expect((formatter.extensionId, formatter.displayName), (null, null));
    final IDocumentRangeFormattingEditProvider ranges = _RangeFormatter();
    expect((ranges.extensionId, ranges.displayName), (null, null));
    expect(ranges.provideDocumentRangesFormattingEdits, isNull);
    expect(const FormattingEdits([]).eol, isNull);
  });

  group('paste and drop', () {
    test('both have the same edits, but a pasted one has a kind', () {
      const paste = DocumentPasteEdit(
        title: 'a',
        kind: HierarchicalKind('html'),
        handledMimeType: 'text/html',
        yieldTo: [
          DropYieldToKind(HierarchicalKind('text')),
          DropYieldToMimeType('text/plain'),
        ],
        insertText: 'b',
        insertAsSnippet: true,
        additionalEdit: WorkspaceEdit([]),
      );
      const drop = DocumentDropEdit(title: 'a', insertText: 'b');
      List<Object?> fields(DropOrPasteEdit edit) => [
        edit.title,
        edit.kind,
        edit.handledMimeType,
        [
          for (final other in edit.yieldTo)
            switch (other) {
              DropYieldToKind(:final kind) => kind.value,
              DropYieldToMimeType(:final mimeType) => mimeType,
            },
        ],
        edit.insertText,
        edit.insertAsSnippet,
        edit.additionalEdit?.edits,
      ];
      expect(fields(paste), [
        'a',
        const HierarchicalKind('html'),
        'text/html',
        ['text', 'text/plain'],
        'b',
        true,
        isEmpty,
      ]);
      expect(fields(drop), ['a', null, null, isEmpty, 'b', false, null]);
      expect(const HierarchicalKind('html').contains(paste.kind), isTrue);
      final pasteSession = DocumentPasteEditsSession(const [paste]);
      expect(pasteSession.dispose, returnsNormally);
      expect(DocumentDropEditsSession(const [drop]).dispose, returnsNormally);
    });

    test('a provider can leave out what is optional', () {
      final IDocumentPasteEditProvider paste = _Paste();
      expect(paste.id, isNull);
      expect(paste.copyMimeTypes, isEmpty);
      expect(paste.prepareDocumentPaste, isNull);
      expect(paste.resolveDocumentPasteEdit, isNull);
      expect(
        paste.provideDocumentPasteEdits(
          _NoModel(),
          const [range],
          _NoData(),
          const DocumentPasteContext(triggerKind: .automatic),
          CancellationToken.none,
        ),
        isNull,
      );
      final IDocumentDropEditProvider drop = _Drop();
      expect(drop.dropMimeTypes, isNull);
    });
  });

  test('a structural diff has the changes that it explains', () {
    const changes = [RangeMapping(range, range)];
    const StructuralDiff diff = StructuralDiffResult(
      root: StructuralDiffNode(id: 'a'),
      isIncomplete: true,
      changes: changes,
    );
    expect((diff.root.id, diff.isIncomplete), ('a', true));
    expect((diff as StructuralDiffResult).changes, same(changes));
  });

  test('semantic tokens and their edits have the numbers', () {
    final data = Uint32List.fromList([1, 2, 3, 4, 5]);
    expect(SemanticTokens(data).data, same(data));
    final edits = [SemanticTokensEdit(start: 1, deleteCount: 2, data: data)];
    expect(SemanticTokensEdits(edits).edits, same(edits));
    expect(edits.single.data, same(data));
  });

  test('semantic tokens and their edits have the id of the result', () {
    final results = <SemanticTokensResult>[
      SemanticTokens(Uint32List(5), resultId: '1'),
      const SemanticTokensEdits([], resultId: '2'),
      SemanticTokens(Uint32List(0)),
    ];
    expect([for (final result in results) result.resultId], ['1', '2', null]);
  });

  test('the lists of a provider can be disposed of', () {
    for (final list in [
      DocumentLinkList(const []),
      CodeLensList(const []),
      InlayHintList(const []),
    ]) {
      list
        ..dispose()
        ..dispose();
    }
  });

  test('the help for a signature can be disposed of', () {
    const help = SignatureHelp(
      signatures: [],
      activeSignature: 0,
      activeParameter: 0,
    );
    SignatureHelpResult(help)
      ..dispose()
      ..dispose();
  });

  test('the help after the user went to another signature', () {
    const help = SignatureHelp(
      signatures: [
        SignatureInformation(label: 'f(a)'),
        SignatureInformation(label: 'f(a, b)'),
      ],
      activeSignature: 0,
      activeParameter: 2,
    );
    final next = help.copyWith(activeSignature: 1);
    expect(next.signatures, same(help.signatures));
    expect((next.activeSignature, next.activeParameter), (1, 2));
  });

  group('a kind of symbol', () {
    // The labels and the icons are compared with upstream in the scenario
    // symbolKinds.
    test('has the number of upstream', () {
      expect(SymbolKind.values, hasLength(26));
      expect(SymbolKind.file.index, 0);
      expect(SymbolKind.typeParameter.index, 25);
    });

    test('has a label and an icon', () {
      expect(SymbolKind.enumMember.label, 'enumeration member');
      expect(SymbolKind.enumMember.icon, const ThemeIcon('symbol-enum-member'));
      expect(SymbolKind.classType.ariaLabel('A'), 'A (class)');
    });

    test('asks for its translation with the key of upstream', () {
      addTearDown(() => nls.messageLookup = null);
      nls.messageLookup = (file, key) => key;
      expect(
        [for (final kind in SymbolKind.values) kind.label].join(' '),
        'File Module Namespace Package Class Method Property Field Constructor '
        'Enum Interface Function Variable Constant String Number Boolean Array '
        'Object Key Null EnumMember Struct Event Operator TypeParameter',
      );
    });

    test('is translated', () {
      addTearDown(() => nls.messageLookup = null);
      nls.messageLookup = (file, key) => switch ((file, key)) {
        ('vs/editor/common/languages', 'Class') => 'Klasse',
        ('vs/editor/common/languages', 'symbolAriaLabel') => '{1}: {0}',
        _ => null,
      };
      expect(SymbolKind.classType.label, 'Klasse');
      expect(SymbolKind.classType.ariaLabel('A'), 'Klasse: A');
      expect(SymbolKind.method.ariaLabel('b'), 'method: b');
    });
  });
}
