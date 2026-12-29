/// How the letters of a token look. Several can be joined with `|`.
extension type const FontStyle(int value) {
  /// Says nothing, so that what is around decides. [none] turns all of them
  /// off.
  static const notSet = FontStyle(-1);
  static const none = FontStyle(0);
  static const italic = FontStyle(1);
  static const bold = FontStyle(2);
  static const underline = FontStyle(4);
  static const strikethrough = FontStyle(8);

  FontStyle operator |(FontStyle other) => FontStyle(value | other.value);

  /// Whether this has at least one of the styles of [other]. [notSet] has none,
  /// and must not be asked.
  bool contains(FontStyle other) => value & other.value != 0;
}

/// What a token is for an editor, which looks for no brackets in a comment.
///
/// The order is that of the numbers in [EncodedTokenAttributes].
enum StandardTokenType { other, comment, string, regEx }

/// All that an editor has to know of a token, in 32 bits:
///
/// ```
/// bbbb bbbb ffff ffff fFFF FBTT LLLL LLLL
/// ```
///
/// `b` is the color behind it and `f` its own color, as their numbers in the
/// color map of the theme, `F` the [FontStyle], `B` whether its brackets belong
/// together, `T` the [StandardTokenType] and `L` the number of the language.
///
/// VS Code has the same layout, and so does the editor of this repository.
extension type const EncodedTokenAttributes(int value) implements int {
  static const _languageMask = 0x000000ff;
  static const _typeMask = 0x00000300;
  static const _bracketsMask = 0x00000400;
  static const _fontStyleMask = 0x00007800;
  static const _foregroundMask = 0x00ff8000;
  static const _backgroundMask = 0xff000000;

  static const _typeOffset = 8;
  static const _bracketsOffset = 10;
  static const _fontStyleOffset = 11;
  static const _foregroundOffset = 15;
  static const _backgroundOffset = 24;

  int get languageId => value & _languageMask;

  StandardTokenType get tokenType =>
      StandardTokenType.values[(value & _typeMask) >>> _typeOffset];

  bool get containsBalancedBrackets => value & _bracketsMask != 0;

  FontStyle get fontStyle =>
      FontStyle((value & _fontStyleMask) >>> _fontStyleOffset);

  int get foreground => (value & _foregroundMask) >>> _foregroundOffset;

  int get background => (value & _backgroundMask) >>> _backgroundOffset;

  /// These with what is given here. A language or a color with the number 0 and
  /// a style that is not set count as not given.
  ///
  /// A number that is too large for its place loses its upper bits and changes
  /// nothing beside it. In upstream it runs over into the next one.
  EncodedTokenAttributes copyWith({
    int languageId = 0,
    StandardTokenType? tokenType,
    bool? containsBalancedBrackets,
    FontStyle fontStyle = .notSet,
    int foreground = 0,
    int background = 0,
  }) {
    var result = value;
    if (languageId != 0) result = _put(result, _languageMask, languageId);
    if (tokenType != null) {
      result = _put(result, _typeMask, tokenType.index << _typeOffset);
    }
    if (containsBalancedBrackets != null) {
      final bit = containsBalancedBrackets ? 1 : 0;
      result = _put(result, _bracketsMask, bit << _bracketsOffset);
    }
    if (fontStyle != .notSet) {
      final bits = fontStyle.value << _fontStyleOffset;
      result = _put(result, _fontStyleMask, bits);
    }
    if (foreground != 0) {
      result = _put(result, _foregroundMask, foreground << _foregroundOffset);
    }
    if (background != 0) {
      result = _put(result, _backgroundMask, background << _backgroundOffset);
    }
    return EncodedTokenAttributes(result);
  }

  static int _put(int value, int mask, int bits) => value & ~mask | bits & mask;
}
