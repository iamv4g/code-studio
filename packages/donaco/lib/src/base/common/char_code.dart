// Names from https://blog.codinghorror.com/ascii-pronunciation-rules-for-programmers/

/// Useful character codes (to be used with [String.codeUnitAt]).
abstract final class CharCode {
  static const int nul = 0;

  /// The `\b` character.
  static const int backspace = 8;

  /// The `\t` character.
  static const int tab = 9;

  /// The `\n` character.
  static const int lineFeed = 10;

  /// The `\r` character.
  static const int carriageReturn = 13;
  static const int space = 32;

  /// The `!` character.
  static const int exclamationMark = 33;

  /// The `"` character.
  static const int doubleQuote = 34;

  /// The `#` character.
  static const int hash = 35;

  /// The `$` character.
  static const int dollarSign = 36;

  /// The `%` character.
  static const int percentSign = 37;

  /// The `&` character.
  static const int ampersand = 38;

  /// The `'` character.
  static const int singleQuote = 39;

  /// The `(` character.
  static const int openParen = 40;

  /// The `)` character.
  static const int closeParen = 41;

  /// The `*` character.
  static const int asterisk = 42;

  /// The `+` character.
  static const int plus = 43;

  /// The `,` character.
  static const int comma = 44;

  /// The `-` character.
  static const int dash = 45;

  /// The `.` character.
  static const int period = 46;

  /// The `/` character.
  static const int slash = 47;

  static const int digit0 = 48;
  static const int digit1 = 49;
  static const int digit2 = 50;
  static const int digit3 = 51;
  static const int digit4 = 52;
  static const int digit5 = 53;
  static const int digit6 = 54;
  static const int digit7 = 55;
  static const int digit8 = 56;
  static const int digit9 = 57;

  /// The `:` character.
  static const int colon = 58;

  /// The `;` character.
  static const int semicolon = 59;

  /// The `<` character.
  static const int lessThan = 60;

  /// The `=` character.
  static const int equals = 61;

  /// The `>` character.
  static const int greaterThan = 62;

  /// The `?` character.
  static const int questionMark = 63;

  /// The `@` character.
  static const int atSign = 64;

  static const int upperA = 65;
  static const int upperB = 66;
  static const int upperC = 67;
  static const int upperD = 68;
  static const int upperE = 69;
  static const int upperF = 70;
  static const int upperG = 71;
  static const int upperH = 72;
  static const int upperI = 73;
  static const int upperJ = 74;
  static const int upperK = 75;
  static const int upperL = 76;
  static const int upperM = 77;
  static const int upperN = 78;
  static const int upperO = 79;
  static const int upperP = 80;
  static const int upperQ = 81;
  static const int upperR = 82;
  static const int upperS = 83;
  static const int upperT = 84;
  static const int upperU = 85;
  static const int upperV = 86;
  static const int upperW = 87;
  static const int upperX = 88;
  static const int upperY = 89;
  static const int upperZ = 90;

  /// The `[` character.
  static const int openSquareBracket = 91;

  /// The `\` character.
  static const int backslash = 92;

  /// The `]` character.
  static const int closeSquareBracket = 93;

  /// The `^` character.
  static const int caret = 94;

  /// The `_` character.
  static const int underline = 95;

  /// The ``(`)`` character.
  static const int backTick = 96;

  static const int lowerA = 97;
  static const int lowerB = 98;
  static const int lowerC = 99;
  static const int lowerD = 100;
  static const int lowerE = 101;
  static const int lowerF = 102;
  static const int lowerG = 103;
  static const int lowerH = 104;
  static const int lowerI = 105;
  static const int lowerJ = 106;
  static const int lowerK = 107;
  static const int lowerL = 108;
  static const int lowerM = 109;
  static const int lowerN = 110;
  static const int lowerO = 111;
  static const int lowerP = 112;
  static const int lowerQ = 113;
  static const int lowerR = 114;
  static const int lowerS = 115;
  static const int lowerT = 116;
  static const int lowerU = 117;
  static const int lowerV = 118;
  static const int lowerW = 119;
  static const int lowerX = 120;
  static const int lowerY = 121;
  static const int lowerZ = 122;

  /// The `{` character.
  static const int openCurlyBrace = 123;

  /// The `|` character.
  static const int pipe = 124;

  /// The `}` character.
  static const int closeCurlyBrace = 125;

  /// The `~` character.
  static const int tilde = 126;

  /// The &nbsp; (no-break space) character.
  /// Unicode Character 'NO-BREAK SPACE' (U+00A0)
  static const int noBreakSpace = 160;

  static const int uCombiningGraveAccent = 0x0300;
  static const int uCombiningAcuteAccent = 0x0301;
  static const int uCombiningCircumflexAccent = 0x0302;
  static const int uCombiningTilde = 0x0303;
  static const int uCombiningMacron = 0x0304;
  static const int uCombiningOverline = 0x0305;
  static const int uCombiningBreve = 0x0306;
  static const int uCombiningDotAbove = 0x0307;
  static const int uCombiningDiaeresis = 0x0308;
  static const int uCombiningHookAbove = 0x0309;
  static const int uCombiningRingAbove = 0x030A;
  static const int uCombiningDoubleAcuteAccent = 0x030B;
  static const int uCombiningCaron = 0x030C;
  static const int uCombiningVerticalLineAbove = 0x030D;
  static const int uCombiningDoubleVerticalLineAbove = 0x030E;
  static const int uCombiningDoubleGraveAccent = 0x030F;
  static const int uCombiningCandrabindu = 0x0310;
  static const int uCombiningInvertedBreve = 0x0311;
  static const int uCombiningTurnedCommaAbove = 0x0312;
  static const int uCombiningCommaAbove = 0x0313;
  static const int uCombiningReversedCommaAbove = 0x0314;
  static const int uCombiningCommaAboveRight = 0x0315;
  static const int uCombiningGraveAccentBelow = 0x0316;
  static const int uCombiningAcuteAccentBelow = 0x0317;
  static const int uCombiningLeftTackBelow = 0x0318;
  static const int uCombiningRightTackBelow = 0x0319;
  static const int uCombiningLeftAngleAbove = 0x031A;
  static const int uCombiningHorn = 0x031B;
  static const int uCombiningLeftHalfRingBelow = 0x031C;
  static const int uCombiningUpTackBelow = 0x031D;
  static const int uCombiningDownTackBelow = 0x031E;
  static const int uCombiningPlusSignBelow = 0x031F;
  static const int uCombiningMinusSignBelow = 0x0320;
  static const int uCombiningPalatalizedHookBelow = 0x0321;
  static const int uCombiningRetroflexHookBelow = 0x0322;
  static const int uCombiningDotBelow = 0x0323;
  static const int uCombiningDiaeresisBelow = 0x0324;
  static const int uCombiningRingBelow = 0x0325;
  static const int uCombiningCommaBelow = 0x0326;
  static const int uCombiningCedilla = 0x0327;
  static const int uCombiningOgonek = 0x0328;
  static const int uCombiningVerticalLineBelow = 0x0329;
  static const int uCombiningBridgeBelow = 0x032A;
  static const int uCombiningInvertedDoubleArchBelow = 0x032B;
  static const int uCombiningCaronBelow = 0x032C;
  static const int uCombiningCircumflexAccentBelow = 0x032D;
  static const int uCombiningBreveBelow = 0x032E;
  static const int uCombiningInvertedBreveBelow = 0x032F;
  static const int uCombiningTildeBelow = 0x0330;
  static const int uCombiningMacronBelow = 0x0331;
  static const int uCombiningLowLine = 0x0332;
  static const int uCombiningDoubleLowLine = 0x0333;
  static const int uCombiningTildeOverlay = 0x0334;
  static const int uCombiningShortStrokeOverlay = 0x0335;
  static const int uCombiningLongStrokeOverlay = 0x0336;
  static const int uCombiningShortSolidusOverlay = 0x0337;
  static const int uCombiningLongSolidusOverlay = 0x0338;
  static const int uCombiningRightHalfRingBelow = 0x0339;
  static const int uCombiningInvertedBridgeBelow = 0x033A;
  static const int uCombiningSquareBelow = 0x033B;
  static const int uCombiningSeagullBelow = 0x033C;
  static const int uCombiningXAbove = 0x033D;
  static const int uCombiningVerticalTilde = 0x033E;
  static const int uCombiningDoubleOverline = 0x033F;
  static const int uCombiningGraveToneMark = 0x0340;
  static const int uCombiningAcuteToneMark = 0x0341;
  static const int uCombiningGreekPerispomeni = 0x0342;
  static const int uCombiningGreekKoronis = 0x0343;
  static const int uCombiningGreekDialytikaTonos = 0x0344;
  static const int uCombiningGreekYpogegrammeni = 0x0345;
  static const int uCombiningBridgeAbove = 0x0346;
  static const int uCombiningEqualsSignBelow = 0x0347;
  static const int uCombiningDoubleVerticalLineBelow = 0x0348;
  static const int uCombiningLeftAngleBelow = 0x0349;
  static const int uCombiningNotTildeAbove = 0x034A;
  static const int uCombiningHomotheticAbove = 0x034B;
  static const int uCombiningAlmostEqualToAbove = 0x034C;
  static const int uCombiningLeftRightArrowBelow = 0x034D;
  static const int uCombiningUpwardsArrowBelow = 0x034E;
  static const int uCombiningGraphemeJoiner = 0x034F;
  static const int uCombiningRightArrowheadAbove = 0x0350;
  static const int uCombiningLeftHalfRingAbove = 0x0351;
  static const int uCombiningFermata = 0x0352;
  static const int uCombiningXBelow = 0x0353;
  static const int uCombiningLeftArrowheadBelow = 0x0354;
  static const int uCombiningRightArrowheadBelow = 0x0355;
  static const int uCombiningRightArrowheadAndUpArrowheadBelow = 0x0356;
  static const int uCombiningRightHalfRingAbove = 0x0357;
  static const int uCombiningDotAboveRight = 0x0358;
  static const int uCombiningAsteriskBelow = 0x0359;
  static const int uCombiningDoubleRingBelow = 0x035A;
  static const int uCombiningZigzagAbove = 0x035B;
  static const int uCombiningDoubleBreveBelow = 0x035C;
  static const int uCombiningDoubleBreve = 0x035D;
  static const int uCombiningDoubleMacron = 0x035E;
  static const int uCombiningDoubleMacronBelow = 0x035F;
  static const int uCombiningDoubleTilde = 0x0360;
  static const int uCombiningDoubleInvertedBreve = 0x0361;
  static const int uCombiningDoubleRightwardsArrowBelow = 0x0362;
  static const int uCombiningLatinSmallLetterA = 0x0363;
  static const int uCombiningLatinSmallLetterE = 0x0364;
  static const int uCombiningLatinSmallLetterI = 0x0365;
  static const int uCombiningLatinSmallLetterO = 0x0366;
  static const int uCombiningLatinSmallLetterU = 0x0367;
  static const int uCombiningLatinSmallLetterC = 0x0368;
  static const int uCombiningLatinSmallLetterD = 0x0369;
  static const int uCombiningLatinSmallLetterH = 0x036A;
  static const int uCombiningLatinSmallLetterM = 0x036B;
  static const int uCombiningLatinSmallLetterR = 0x036C;
  static const int uCombiningLatinSmallLetterT = 0x036D;
  static const int uCombiningLatinSmallLetterV = 0x036E;
  static const int uCombiningLatinSmallLetterX = 0x036F;

  /// Unicode Character 'LINE SEPARATOR' (U+2028)
  /// http://www.fileformat.info/info/unicode/char/2028/index.htm
  static const int lineSeparator = 0x2028;

  /// Unicode Character 'PARAGRAPH SEPARATOR' (U+2029)
  /// http://www.fileformat.info/info/unicode/char/2029/index.htm
  static const int paragraphSeparator = 0x2029;

  /// Unicode Character 'NEXT LINE' (U+0085)
  /// http://www.fileformat.info/info/unicode/char/0085/index.htm
  static const int nextLine = 0x0085;

  // http://www.fileformat.info/info/unicode/category/Sk/list.htm
  static const int uCircumflex = 0x005E;
  static const int uGraveAccent = 0x0060;
  static const int uDiaeresis = 0x00A8;
  static const int uMacron = 0x00AF;
  static const int uAcuteAccent = 0x00B4;
  static const int uCedilla = 0x00B8;
  static const int uModifierLetterLeftArrowhead = 0x02C2;
  static const int uModifierLetterRightArrowhead = 0x02C3;
  static const int uModifierLetterUpArrowhead = 0x02C4;
  static const int uModifierLetterDownArrowhead = 0x02C5;
  static const int uModifierLetterCentredRightHalfRing = 0x02D2;
  static const int uModifierLetterCentredLeftHalfRing = 0x02D3;
  static const int uModifierLetterUpTack = 0x02D4;
  static const int uModifierLetterDownTack = 0x02D5;
  static const int uModifierLetterPlusSign = 0x02D6;
  static const int uModifierLetterMinusSign = 0x02D7;
  static const int uBreve = 0x02D8;
  static const int uDotAbove = 0x02D9;
  static const int uRingAbove = 0x02DA;
  static const int uOgonek = 0x02DB;
  static const int uSmallTilde = 0x02DC;
  static const int uDoubleAcuteAccent = 0x02DD;
  static const int uModifierLetterRhoticHook = 0x02DE;
  static const int uModifierLetterCrossAccent = 0x02DF;
  static const int uModifierLetterExtraHighToneBar = 0x02E5;
  static const int uModifierLetterHighToneBar = 0x02E6;
  static const int uModifierLetterMidToneBar = 0x02E7;
  static const int uModifierLetterLowToneBar = 0x02E8;
  static const int uModifierLetterExtraLowToneBar = 0x02E9;
  static const int uModifierLetterYinDepartingToneMark = 0x02EA;
  static const int uModifierLetterYangDepartingToneMark = 0x02EB;
  static const int uModifierLetterUnaspirated = 0x02ED;
  static const int uModifierLetterLowDownArrowhead = 0x02EF;
  static const int uModifierLetterLowUpArrowhead = 0x02F0;
  static const int uModifierLetterLowLeftArrowhead = 0x02F1;
  static const int uModifierLetterLowRightArrowhead = 0x02F2;
  static const int uModifierLetterLowRing = 0x02F3;
  static const int uModifierLetterMiddleGraveAccent = 0x02F4;
  static const int uModifierLetterMiddleDoubleGraveAccent = 0x02F5;
  static const int uModifierLetterMiddleDoubleAcuteAccent = 0x02F6;
  static const int uModifierLetterLowTilde = 0x02F7;
  static const int uModifierLetterRaisedColon = 0x02F8;
  static const int uModifierLetterBeginHighTone = 0x02F9;
  static const int uModifierLetterEndHighTone = 0x02FA;
  static const int uModifierLetterBeginLowTone = 0x02FB;
  static const int uModifierLetterEndLowTone = 0x02FC;
  static const int uModifierLetterShelf = 0x02FD;
  static const int uModifierLetterOpenShelf = 0x02FE;
  static const int uModifierLetterLowLeftArrow = 0x02FF;
  static const int uGreekLowerNumeralSign = 0x0375;
  static const int uGreekTonos = 0x0384;
  static const int uGreekDialytikaTonos = 0x0385;
  static const int uGreekKoronis = 0x1FBD;
  static const int uGreekPsili = 0x1FBF;
  static const int uGreekPerispomeni = 0x1FC0;
  static const int uGreekDialytikaAndPerispomeni = 0x1FC1;
  static const int uGreekPsiliAndVaria = 0x1FCD;
  static const int uGreekPsiliAndOxia = 0x1FCE;
  static const int uGreekPsiliAndPerispomeni = 0x1FCF;
  static const int uGreekDasiaAndVaria = 0x1FDD;
  static const int uGreekDasiaAndOxia = 0x1FDE;
  static const int uGreekDasiaAndPerispomeni = 0x1FDF;
  static const int uGreekDialytikaAndVaria = 0x1FED;
  static const int uGreekDialytikaAndOxia = 0x1FEE;
  static const int uGreekVaria = 0x1FEF;
  static const int uGreekOxia = 0x1FFD;
  static const int uGreekDasia = 0x1FFE;

  static const int uIdeographicFullStop = 0x3002;
  static const int uLeftCornerBracket = 0x300C;
  static const int uRightCornerBracket = 0x300D;
  static const int uLeftBlackLenticularBracket = 0x3010;
  static const int uRightBlackLenticularBracket = 0x3011;

  static const int uOverline = 0x203E;

  /// UTF-8 BOM
  /// Unicode Character 'ZERO WIDTH NO-BREAK SPACE' (U+FEFF)
  /// http://www.fileformat.info/info/unicode/char/feff/index.htm
  static const int utf8Bom = 65279;

  static const int uFullwidthSemicolon = 0xFF1B;
  static const int uFullwidthComma = 0xFF0C;
}
