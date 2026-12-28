/// The number of a language, given out at runtime.
extension type const LanguageId(int value) {
  static const nullLanguage = LanguageId(0);
  static const plainText = LanguageId(1);
}

/// A font style. Values are 2^x such that a bit mask can be used.
extension type const FontStyle(int value) {
  static const notSet = FontStyle(-1);
  static const none = FontStyle(0);
  static const italic = FontStyle(1);
  static const bold = FontStyle(2);
  static const underline = FontStyle(4);
  static const strikethrough = FontStyle(8);

  FontStyle operator |(FontStyle other) => FontStyle(value | other.value);

  /// Whether this has at least one of the styles of [other].
  bool contains(FontStyle other) => value & other.value != 0;
}

/// The place of a color in the color map, given out at runtime.
extension type const ColorId(int value) {
  static const none = ColorId(0);
  static const defaultForeground = ColorId(1);
  static const defaultBackground = ColorId(2);
}

/// A standard token type. The order is that of the numbers in the metadata.
enum StandardTokenType { other, comment, string, regEx }

// Helpers to manage the "collapsed" metadata of an entire StackElement stack.
// The following assumptions have been made:
//  - languageId < 256 => needs 8 bits
//  - unique color count < 512 => needs 9 bits
//
// The binary format is:
// - -------------------------------------------
//     3322 2222 2222 1111 1111 1100 0000 0000
//     1098 7654 3210 9876 5432 1098 7654 3210
// - -------------------------------------------
//     xxxx xxxx xxxx xxxx xxxx xxxx xxxx xxxx
//     bbbb bbbb ffff ffff fFFF FBTT LLLL LLLL
// - -------------------------------------------
//  - L = LanguageId (8 bits)
//  - T = StandardTokenType (2 bits)
//  - B = Balanced bracket (1 bit)
//  - F = FontStyle (4 bits)
//  - f = foreground color (9 bits)
//  - b = background color (8 bits)

const kLanguageIdMask = 0x000000FF;
const kTokenTypeMask = 0x00000300;
const kBalancedBracketsMask = 0x00000400;
const kFontStyleMask = 0x00007800;
const kForegroundMask = 0x00FF8000;
const kBackgroundMask = 0xFF000000;

const kItalicMask = 0x00000800;
const kBoldMask = 0x00001000;
const kUnderlineMask = 0x00002000;
const kStrikethroughMask = 0x00004000;

// Semantic tokens cannot set the language id, so we can
// use the first 8 bits for control purposes
const kSemanticUseItalic = 0x00000001;
const kSemanticUseBold = 0x00000002;
const kSemanticUseUnderline = 0x00000004;
const kSemanticUseStrikethrough = 0x00000008;
const kSemanticUseForeground = 0x00000010;
const kSemanticUseBackground = 0x00000020;

const kLanguageIdOffset = 0;
const kTokenTypeOffset = 8;
const kBalancedBracketsOffset = 10;
const kFontStyleOffset = 11;
const kForegroundOffset = 15;
const kBackgroundOffset = 24;

/// The attributes of a token in 32 bits, as the lists of tokens store them.
extension type const TokenMetadata(int value) implements int {
  // The language is in the lowest bits, at kLanguageIdOffset 0.
  LanguageId get languageId => LanguageId(value & kLanguageIdMask);

  StandardTokenType get tokenType =>
      StandardTokenType.values[(value & kTokenTypeMask) >>> kTokenTypeOffset];

  bool get containsBalancedBrackets => value & kBalancedBracketsMask != 0;

  FontStyle get fontStyle =>
      FontStyle((value & kFontStyleMask) >>> kFontStyleOffset);

  ColorId get foreground =>
      ColorId((value & kForegroundMask) >>> kForegroundOffset);

  ColorId get background =>
      ColorId((value & kBackgroundMask) >>> kBackgroundOffset);

  /// The CSS classes for the foreground and the font style.
  String get className => [
    'mtk${foreground.value}',
    if (fontStyle.contains(.italic)) 'mtki',
    if (fontStyle.contains(.bold)) 'mtkb',
    if (fontStyle.contains(.underline)) 'mtku',
    if (fontStyle.contains(.strikethrough)) 'mtks',
  ].join(' ');

  /// Returns the CSS for the foreground, if [colorMap] has the color, and the
  /// font style.
  String getInlineStyle(List<String> colorMap) {
    final textDecoration = [
      if (fontStyle.contains(.underline)) ' underline',
      if (fontStyle.contains(.strikethrough)) ' line-through',
    ].join();
    return [
      if (colorMap.elementAtOrNull(foreground.value) case final color?)
        'color: $color;',
      if (fontStyle.contains(.italic)) 'font-style: italic;',
      if (fontStyle.contains(.bold)) 'font-weight: bold;',
      if (textDecoration.isNotEmpty) 'text-decoration:$textDecoration;',
    ].join();
  }

  TokenPresentation get presentation => (
    foreground: foreground,
    italic: fontStyle.contains(.italic),
    bold: fontStyle.contains(.bold),
    underline: fontStyle.contains(.underline),
    strikethrough: fontStyle.contains(.strikethrough),
  );
}

/// What a token looks like.
typedef TokenPresentation = ({
  ColorId foreground,
  bool italic,
  bool bold,
  bool underline,
  bool strikethrough,
});
