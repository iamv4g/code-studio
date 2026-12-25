import 'package:donaco/src/base/common/cancellation.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/html_content.dart';
import 'package:donaco/src/base/common/themables.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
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

void main() {
  const range = Range(1, 2, 3, 4);

  test('what a provider can leave out', () {
    final signatures = _Signatures();
    expect(signatures.signatureHelpTriggerCharacters, isEmpty);
    expect(signatures.signatureHelpRetriggerCharacters, isEmpty);
    expect(_Symbols().displayName, isNull);
    expect(_NamedSymbols().displayName, 'Outline');
    expect(_InlineValues().onDidChangeInlineValues, same(Event.none));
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
