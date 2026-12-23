import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:test/test.dart';

void main() {
  /// All bits of the metadata.
  const all = 0xFFFFFFFF;

  test('each attribute has its own bits', () {
    const masks = [
      kLanguageIdMask,
      kTokenTypeMask,
      kBalancedBracketsMask,
      kFontStyleMask,
      kForegroundMask,
      kBackgroundMask,
    ];
    expect(masks.reduce((a, b) => a + b), all);

    const metadata = TokenMetadata(all);
    expect(metadata.languageId, const LanguageId(255));
    expect(metadata.tokenType, StandardTokenType.regEx);
    expect(metadata.containsBalancedBrackets, isTrue);
    expect(metadata.fontStyle, const FontStyle(15));
    expect(metadata.foreground, const ColorId(511));
    expect(metadata.background, const ColorId(255));

    for (final mask in masks) {
      final metadata = TokenMetadata(all - mask);
      expect(
        [
          metadata.languageId.value,
          metadata.tokenType.index,
          metadata.containsBalancedBrackets ? 1 : 0,
          metadata.fontStyle.value,
          metadata.foreground.value,
          metadata.background.value,
        ].where((value) => value == 0),
        hasLength(1),
      );
    }
  });

  test('the masks and places fit together', () {
    expect(
      [
        kLanguageIdMask >> kLanguageIdOffset,
        kTokenTypeMask >> kTokenTypeOffset,
        kBalancedBracketsMask >> kBalancedBracketsOffset,
        kFontStyleMask >> kFontStyleOffset,
        kForegroundMask >> kForegroundOffset,
        kBackgroundMask >> kBackgroundOffset,
      ],
      [0xFF, 3, 1, 15, 0x1FF, 0xFF],
    );
    expect(
      kItalicMask + kBoldMask + kUnderlineMask + kStrikethroughMask,
      kFontStyleMask,
    );
    expect(
      [
        for (final mask in [
          kItalicMask,
          kBoldMask,
          kUnderlineMask,
          kStrikethroughMask,
        ])
          TokenMetadata(mask).fontStyle,
      ],
      const [
        FontStyle.italic,
        FontStyle.bold,
        FontStyle.underline,
        FontStyle.strikethrough,
      ],
    );
    expect(
      const [
        kSemanticUseItalic,
        kSemanticUseBold,
        kSemanticUseUnderline,
        kSemanticUseStrikethrough,
        kSemanticUseForeground,
        kSemanticUseBackground,
      ],
      [1, 2, 4, 8, 16, 32],
    );
  });

  test('the numbers that upstream gives out', () {
    expect(LanguageId.nullLanguage, const LanguageId(0));
    expect(LanguageId.plainText, const LanguageId(1));
    expect(ColorId.none, const ColorId(0));
    expect(ColorId.defaultForeground, const ColorId(1));
    expect(ColorId.defaultBackground, const ColorId(2));
    expect(FontStyle.notSet, const FontStyle(-1));
    expect(FontStyle.none, const FontStyle(0));
    expect(StandardTokenType.values.map((type) => type.name), [
      'other',
      'comment',
      'string',
      'regEx',
    ]);
  });

  test('font styles combine', () {
    final style = FontStyle.italic | .underline;
    expect(style, const FontStyle(5));
    expect(style.contains(.italic), isTrue);
    expect(style.contains(.bold), isFalse);
    expect(style.contains(.underline), isTrue);
    expect(style.contains(.strikethrough), isFalse);
    expect(style.contains(.none), isFalse);
  });

  group('styles of the view', () {
    const colorMap = ['none', 'red', 'green'];
    const plain = TokenMetadata(1 << kForegroundOffset);
    const styled = TokenMetadata(2 << kForegroundOffset | kFontStyleMask);

    test('className', () {
      expect(plain.className, 'mtk1');
      expect(styled.className, 'mtk2 mtki mtkb mtku mtks');
    });

    test('getInlineStyle', () {
      expect(plain.getInlineStyle(colorMap), 'color: red;');
      expect(
        styled.getInlineStyle(colorMap),
        'color: green;font-style: italic;font-weight: bold;'
        'text-decoration: underline line-through;',
      );
      expect(
        const TokenMetadata(kStrikethroughMask).getInlineStyle(colorMap),
        'color: none;text-decoration: line-through;',
      );
    });

    test('presentation', () {
      for (var i = 0; i < 16; i++) {
        final metadata = TokenMetadata(i << kFontStyleOffset);
        expect(metadata.presentation, (
          foreground: ColorId.none,
          italic: i & 1 != 0,
          bold: i & 2 != 0,
          underline: i & 4 != 0,
          strikethrough: i & 8 != 0,
        ));
      }
      expect(styled.presentation.foreground, const ColorId(2));
    });
  });
}
