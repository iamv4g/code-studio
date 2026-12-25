import 'dart:typed_data';

import 'package:donaco/src/base/common/cancellation.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/html_content.dart';
import 'package:donaco/src/base/common/themables.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:donaco/src/editor/common/core/edits/text_edit.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/diff/range_mapping.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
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
