// The names are those of upstream; `A` and `a` leave no room for another style.
// ignore_for_file: constant_identifier_names

// Names from https://blog.codinghorror.com/ascii-pronunciation-rules-for-programmers/

/// Useful character codes (to be used with [String.codeUnitAt]).
abstract final class CharCode {
  static const int Null = 0;

  /// The `\b` character.
  static const int Backspace = 8;

  /// The `\t` character.
  static const int Tab = 9;

  /// The `\n` character.
  static const int LineFeed = 10;

  /// The `\r` character.
  static const int CarriageReturn = 13;
  static const int Space = 32;

  /// The `!` character.
  static const int ExclamationMark = 33;

  /// The `"` character.
  static const int DoubleQuote = 34;

  /// The `#` character.
  static const int Hash = 35;

  /// The `$` character.
  static const int DollarSign = 36;

  /// The `%` character.
  static const int PercentSign = 37;

  /// The `&` character.
  static const int Ampersand = 38;

  /// The `'` character.
  static const int SingleQuote = 39;

  /// The `(` character.
  static const int OpenParen = 40;

  /// The `)` character.
  static const int CloseParen = 41;

  /// The `*` character.
  static const int Asterisk = 42;

  /// The `+` character.
  static const int Plus = 43;

  /// The `,` character.
  static const int Comma = 44;

  /// The `-` character.
  static const int Dash = 45;

  /// The `.` character.
  static const int Period = 46;

  /// The `/` character.
  static const int Slash = 47;

  static const int Digit0 = 48;
  static const int Digit1 = 49;
  static const int Digit2 = 50;
  static const int Digit3 = 51;
  static const int Digit4 = 52;
  static const int Digit5 = 53;
  static const int Digit6 = 54;
  static const int Digit7 = 55;
  static const int Digit8 = 56;
  static const int Digit9 = 57;

  /// The `:` character.
  static const int Colon = 58;

  /// The `;` character.
  static const int Semicolon = 59;

  /// The `<` character.
  static const int LessThan = 60;

  /// The `=` character.
  static const int Equals = 61;

  /// The `>` character.
  static const int GreaterThan = 62;

  /// The `?` character.
  static const int QuestionMark = 63;

  /// The `@` character.
  static const int AtSign = 64;

  static const int A = 65;
  static const int B = 66;
  static const int C = 67;
  static const int D = 68;
  static const int E = 69;
  static const int F = 70;
  static const int G = 71;
  static const int H = 72;
  static const int I = 73;
  static const int J = 74;
  static const int K = 75;
  static const int L = 76;
  static const int M = 77;
  static const int N = 78;
  static const int O = 79;
  static const int P = 80;
  static const int Q = 81;
  static const int R = 82;
  static const int S = 83;
  static const int T = 84;
  static const int U = 85;
  static const int V = 86;
  static const int W = 87;
  static const int X = 88;
  static const int Y = 89;
  static const int Z = 90;

  /// The `[` character.
  static const int OpenSquareBracket = 91;

  /// The `\` character.
  static const int Backslash = 92;

  /// The `]` character.
  static const int CloseSquareBracket = 93;

  /// The `^` character.
  static const int Caret = 94;

  /// The `_` character.
  static const int Underline = 95;

  /// The ``(`)`` character.
  static const int BackTick = 96;

  static const int a = 97;
  static const int b = 98;
  static const int c = 99;
  static const int d = 100;
  static const int e = 101;
  static const int f = 102;
  static const int g = 103;
  static const int h = 104;
  static const int i = 105;
  static const int j = 106;
  static const int k = 107;
  static const int l = 108;
  static const int m = 109;
  static const int n = 110;
  static const int o = 111;
  static const int p = 112;
  static const int q = 113;
  static const int r = 114;
  static const int s = 115;
  static const int t = 116;
  static const int u = 117;
  static const int v = 118;
  static const int w = 119;
  static const int x = 120;
  static const int y = 121;
  static const int z = 122;

  /// The `{` character.
  static const int OpenCurlyBrace = 123;

  /// The `|` character.
  static const int Pipe = 124;

  /// The `}` character.
  static const int CloseCurlyBrace = 125;

  /// The `~` character.
  static const int Tilde = 126;

  /// The &nbsp; (no-break space) character.
  /// Unicode Character 'NO-BREAK SPACE' (U+00A0)
  static const int NoBreakSpace = 160;

  static const int U_Combining_Grave_Accent = 0x0300;
  static const int U_Combining_Acute_Accent = 0x0301;
  static const int U_Combining_Circumflex_Accent = 0x0302;
  static const int U_Combining_Tilde = 0x0303;
  static const int U_Combining_Macron = 0x0304;
  static const int U_Combining_Overline = 0x0305;
  static const int U_Combining_Breve = 0x0306;
  static const int U_Combining_Dot_Above = 0x0307;
  static const int U_Combining_Diaeresis = 0x0308;
  static const int U_Combining_Hook_Above = 0x0309;
  static const int U_Combining_Ring_Above = 0x030A;
  static const int U_Combining_Double_Acute_Accent = 0x030B;
  static const int U_Combining_Caron = 0x030C;
  static const int U_Combining_Vertical_Line_Above = 0x030D;
  static const int U_Combining_Double_Vertical_Line_Above = 0x030E;
  static const int U_Combining_Double_Grave_Accent = 0x030F;
  static const int U_Combining_Candrabindu = 0x0310;
  static const int U_Combining_Inverted_Breve = 0x0311;
  static const int U_Combining_Turned_Comma_Above = 0x0312;
  static const int U_Combining_Comma_Above = 0x0313;
  static const int U_Combining_Reversed_Comma_Above = 0x0314;
  static const int U_Combining_Comma_Above_Right = 0x0315;
  static const int U_Combining_Grave_Accent_Below = 0x0316;
  static const int U_Combining_Acute_Accent_Below = 0x0317;
  static const int U_Combining_Left_Tack_Below = 0x0318;
  static const int U_Combining_Right_Tack_Below = 0x0319;
  static const int U_Combining_Left_Angle_Above = 0x031A;
  static const int U_Combining_Horn = 0x031B;
  static const int U_Combining_Left_Half_Ring_Below = 0x031C;
  static const int U_Combining_Up_Tack_Below = 0x031D;
  static const int U_Combining_Down_Tack_Below = 0x031E;
  static const int U_Combining_Plus_Sign_Below = 0x031F;
  static const int U_Combining_Minus_Sign_Below = 0x0320;
  static const int U_Combining_Palatalized_Hook_Below = 0x0321;
  static const int U_Combining_Retroflex_Hook_Below = 0x0322;
  static const int U_Combining_Dot_Below = 0x0323;
  static const int U_Combining_Diaeresis_Below = 0x0324;
  static const int U_Combining_Ring_Below = 0x0325;
  static const int U_Combining_Comma_Below = 0x0326;
  static const int U_Combining_Cedilla = 0x0327;
  static const int U_Combining_Ogonek = 0x0328;
  static const int U_Combining_Vertical_Line_Below = 0x0329;
  static const int U_Combining_Bridge_Below = 0x032A;
  static const int U_Combining_Inverted_Double_Arch_Below = 0x032B;
  static const int U_Combining_Caron_Below = 0x032C;
  static const int U_Combining_Circumflex_Accent_Below = 0x032D;
  static const int U_Combining_Breve_Below = 0x032E;
  static const int U_Combining_Inverted_Breve_Below = 0x032F;
  static const int U_Combining_Tilde_Below = 0x0330;
  static const int U_Combining_Macron_Below = 0x0331;
  static const int U_Combining_Low_Line = 0x0332;
  static const int U_Combining_Double_Low_Line = 0x0333;
  static const int U_Combining_Tilde_Overlay = 0x0334;
  static const int U_Combining_Short_Stroke_Overlay = 0x0335;
  static const int U_Combining_Long_Stroke_Overlay = 0x0336;
  static const int U_Combining_Short_Solidus_Overlay = 0x0337;
  static const int U_Combining_Long_Solidus_Overlay = 0x0338;
  static const int U_Combining_Right_Half_Ring_Below = 0x0339;
  static const int U_Combining_Inverted_Bridge_Below = 0x033A;
  static const int U_Combining_Square_Below = 0x033B;
  static const int U_Combining_Seagull_Below = 0x033C;
  static const int U_Combining_X_Above = 0x033D;
  static const int U_Combining_Vertical_Tilde = 0x033E;
  static const int U_Combining_Double_Overline = 0x033F;
  static const int U_Combining_Grave_Tone_Mark = 0x0340;
  static const int U_Combining_Acute_Tone_Mark = 0x0341;
  static const int U_Combining_Greek_Perispomeni = 0x0342;
  static const int U_Combining_Greek_Koronis = 0x0343;
  static const int U_Combining_Greek_Dialytika_Tonos = 0x0344;
  static const int U_Combining_Greek_Ypogegrammeni = 0x0345;
  static const int U_Combining_Bridge_Above = 0x0346;
  static const int U_Combining_Equals_Sign_Below = 0x0347;
  static const int U_Combining_Double_Vertical_Line_Below = 0x0348;
  static const int U_Combining_Left_Angle_Below = 0x0349;
  static const int U_Combining_Not_Tilde_Above = 0x034A;
  static const int U_Combining_Homothetic_Above = 0x034B;
  static const int U_Combining_Almost_Equal_To_Above = 0x034C;
  static const int U_Combining_Left_Right_Arrow_Below = 0x034D;
  static const int U_Combining_Upwards_Arrow_Below = 0x034E;
  static const int U_Combining_Grapheme_Joiner = 0x034F;
  static const int U_Combining_Right_Arrowhead_Above = 0x0350;
  static const int U_Combining_Left_Half_Ring_Above = 0x0351;
  static const int U_Combining_Fermata = 0x0352;
  static const int U_Combining_X_Below = 0x0353;
  static const int U_Combining_Left_Arrowhead_Below = 0x0354;
  static const int U_Combining_Right_Arrowhead_Below = 0x0355;
  static const int U_Combining_Right_Arrowhead_And_Up_Arrowhead_Below = 0x0356;
  static const int U_Combining_Right_Half_Ring_Above = 0x0357;
  static const int U_Combining_Dot_Above_Right = 0x0358;
  static const int U_Combining_Asterisk_Below = 0x0359;
  static const int U_Combining_Double_Ring_Below = 0x035A;
  static const int U_Combining_Zigzag_Above = 0x035B;
  static const int U_Combining_Double_Breve_Below = 0x035C;
  static const int U_Combining_Double_Breve = 0x035D;
  static const int U_Combining_Double_Macron = 0x035E;
  static const int U_Combining_Double_Macron_Below = 0x035F;
  static const int U_Combining_Double_Tilde = 0x0360;
  static const int U_Combining_Double_Inverted_Breve = 0x0361;
  static const int U_Combining_Double_Rightwards_Arrow_Below = 0x0362;
  static const int U_Combining_Latin_Small_Letter_A = 0x0363;
  static const int U_Combining_Latin_Small_Letter_E = 0x0364;
  static const int U_Combining_Latin_Small_Letter_I = 0x0365;
  static const int U_Combining_Latin_Small_Letter_O = 0x0366;
  static const int U_Combining_Latin_Small_Letter_U = 0x0367;
  static const int U_Combining_Latin_Small_Letter_C = 0x0368;
  static const int U_Combining_Latin_Small_Letter_D = 0x0369;
  static const int U_Combining_Latin_Small_Letter_H = 0x036A;
  static const int U_Combining_Latin_Small_Letter_M = 0x036B;
  static const int U_Combining_Latin_Small_Letter_R = 0x036C;
  static const int U_Combining_Latin_Small_Letter_T = 0x036D;
  static const int U_Combining_Latin_Small_Letter_V = 0x036E;
  static const int U_Combining_Latin_Small_Letter_X = 0x036F;

  /// Unicode Character 'LINE SEPARATOR' (U+2028)
  /// http://www.fileformat.info/info/unicode/char/2028/index.htm
  static const int LINE_SEPARATOR = 0x2028;

  /// Unicode Character 'PARAGRAPH SEPARATOR' (U+2029)
  /// http://www.fileformat.info/info/unicode/char/2029/index.htm
  static const int PARAGRAPH_SEPARATOR = 0x2029;

  /// Unicode Character 'NEXT LINE' (U+0085)
  /// http://www.fileformat.info/info/unicode/char/0085/index.htm
  static const int NEXT_LINE = 0x0085;

  // http://www.fileformat.info/info/unicode/category/Sk/list.htm
  static const int U_CIRCUMFLEX = 0x005E;
  static const int U_GRAVE_ACCENT = 0x0060;
  static const int U_DIAERESIS = 0x00A8;
  static const int U_MACRON = 0x00AF;
  static const int U_ACUTE_ACCENT = 0x00B4;
  static const int U_CEDILLA = 0x00B8;
  static const int U_MODIFIER_LETTER_LEFT_ARROWHEAD = 0x02C2;
  static const int U_MODIFIER_LETTER_RIGHT_ARROWHEAD = 0x02C3;
  static const int U_MODIFIER_LETTER_UP_ARROWHEAD = 0x02C4;
  static const int U_MODIFIER_LETTER_DOWN_ARROWHEAD = 0x02C5;
  static const int U_MODIFIER_LETTER_CENTRED_RIGHT_HALF_RING = 0x02D2;
  static const int U_MODIFIER_LETTER_CENTRED_LEFT_HALF_RING = 0x02D3;
  static const int U_MODIFIER_LETTER_UP_TACK = 0x02D4;
  static const int U_MODIFIER_LETTER_DOWN_TACK = 0x02D5;
  static const int U_MODIFIER_LETTER_PLUS_SIGN = 0x02D6;
  static const int U_MODIFIER_LETTER_MINUS_SIGN = 0x02D7;
  static const int U_BREVE = 0x02D8;
  static const int U_DOT_ABOVE = 0x02D9;
  static const int U_RING_ABOVE = 0x02DA;
  static const int U_OGONEK = 0x02DB;
  static const int U_SMALL_TILDE = 0x02DC;
  static const int U_DOUBLE_ACUTE_ACCENT = 0x02DD;
  static const int U_MODIFIER_LETTER_RHOTIC_HOOK = 0x02DE;
  static const int U_MODIFIER_LETTER_CROSS_ACCENT = 0x02DF;
  static const int U_MODIFIER_LETTER_EXTRA_HIGH_TONE_BAR = 0x02E5;
  static const int U_MODIFIER_LETTER_HIGH_TONE_BAR = 0x02E6;
  static const int U_MODIFIER_LETTER_MID_TONE_BAR = 0x02E7;
  static const int U_MODIFIER_LETTER_LOW_TONE_BAR = 0x02E8;
  static const int U_MODIFIER_LETTER_EXTRA_LOW_TONE_BAR = 0x02E9;
  static const int U_MODIFIER_LETTER_YIN_DEPARTING_TONE_MARK = 0x02EA;
  static const int U_MODIFIER_LETTER_YANG_DEPARTING_TONE_MARK = 0x02EB;
  static const int U_MODIFIER_LETTER_UNASPIRATED = 0x02ED;
  static const int U_MODIFIER_LETTER_LOW_DOWN_ARROWHEAD = 0x02EF;
  static const int U_MODIFIER_LETTER_LOW_UP_ARROWHEAD = 0x02F0;
  static const int U_MODIFIER_LETTER_LOW_LEFT_ARROWHEAD = 0x02F1;
  static const int U_MODIFIER_LETTER_LOW_RIGHT_ARROWHEAD = 0x02F2;
  static const int U_MODIFIER_LETTER_LOW_RING = 0x02F3;
  static const int U_MODIFIER_LETTER_MIDDLE_GRAVE_ACCENT = 0x02F4;
  static const int U_MODIFIER_LETTER_MIDDLE_DOUBLE_GRAVE_ACCENT = 0x02F5;
  static const int U_MODIFIER_LETTER_MIDDLE_DOUBLE_ACUTE_ACCENT = 0x02F6;
  static const int U_MODIFIER_LETTER_LOW_TILDE = 0x02F7;
  static const int U_MODIFIER_LETTER_RAISED_COLON = 0x02F8;
  static const int U_MODIFIER_LETTER_BEGIN_HIGH_TONE = 0x02F9;
  static const int U_MODIFIER_LETTER_END_HIGH_TONE = 0x02FA;
  static const int U_MODIFIER_LETTER_BEGIN_LOW_TONE = 0x02FB;
  static const int U_MODIFIER_LETTER_END_LOW_TONE = 0x02FC;
  static const int U_MODIFIER_LETTER_SHELF = 0x02FD;
  static const int U_MODIFIER_LETTER_OPEN_SHELF = 0x02FE;
  static const int U_MODIFIER_LETTER_LOW_LEFT_ARROW = 0x02FF;
  static const int U_GREEK_LOWER_NUMERAL_SIGN = 0x0375;
  static const int U_GREEK_TONOS = 0x0384;
  static const int U_GREEK_DIALYTIKA_TONOS = 0x0385;
  static const int U_GREEK_KORONIS = 0x1FBD;
  static const int U_GREEK_PSILI = 0x1FBF;
  static const int U_GREEK_PERISPOMENI = 0x1FC0;
  static const int U_GREEK_DIALYTIKA_AND_PERISPOMENI = 0x1FC1;
  static const int U_GREEK_PSILI_AND_VARIA = 0x1FCD;
  static const int U_GREEK_PSILI_AND_OXIA = 0x1FCE;
  static const int U_GREEK_PSILI_AND_PERISPOMENI = 0x1FCF;
  static const int U_GREEK_DASIA_AND_VARIA = 0x1FDD;
  static const int U_GREEK_DASIA_AND_OXIA = 0x1FDE;
  static const int U_GREEK_DASIA_AND_PERISPOMENI = 0x1FDF;
  static const int U_GREEK_DIALYTIKA_AND_VARIA = 0x1FED;
  static const int U_GREEK_DIALYTIKA_AND_OXIA = 0x1FEE;
  static const int U_GREEK_VARIA = 0x1FEF;
  static const int U_GREEK_OXIA = 0x1FFD;
  static const int U_GREEK_DASIA = 0x1FFE;

  static const int U_IDEOGRAPHIC_FULL_STOP = 0x3002;
  static const int U_LEFT_CORNER_BRACKET = 0x300C;
  static const int U_RIGHT_CORNER_BRACKET = 0x300D;
  static const int U_LEFT_BLACK_LENTICULAR_BRACKET = 0x3010;
  static const int U_RIGHT_BLACK_LENTICULAR_BRACKET = 0x3011;

  static const int U_OVERLINE = 0x203E;

  /// UTF-8 BOM
  /// Unicode Character 'ZERO WIDTH NO-BREAK SPACE' (U+FEFF)
  /// http://www.fileformat.info/info/unicode/char/feff/index.htm
  static const int UTF8_BOM = 65279;

  static const int U_FULLWIDTH_SEMICOLON = 0xFF1B;
  static const int U_FULLWIDTH_COMMA = 0xFF0C;
}
