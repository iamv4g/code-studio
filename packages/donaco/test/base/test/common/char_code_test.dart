// Upstream: src/vs/base/test/common/charCode.test.ts

import 'package:donaco/src/base/common/char_code.dart';
import 'package:test/test.dart';

void main() {
  group('CharCode', () {
    test('has good values', () {
      void assertValue(int actual, String expected) {
        expect(
          actual,
          expected.codeUnitAt(0),
          reason: 'char code ok for <<$expected>>',
        );
      }

      assertValue(CharCode.tab, '\t');
      assertValue(CharCode.lineFeed, '\n');
      assertValue(CharCode.carriageReturn, '\r');
      assertValue(CharCode.space, ' ');
      assertValue(CharCode.exclamationMark, '!');
      assertValue(CharCode.doubleQuote, '"');
      assertValue(CharCode.hash, '#');
      assertValue(CharCode.dollarSign, r'$');
      assertValue(CharCode.percentSign, '%');
      assertValue(CharCode.ampersand, '&');
      assertValue(CharCode.singleQuote, "'");
      assertValue(CharCode.openParen, '(');
      assertValue(CharCode.closeParen, ')');
      assertValue(CharCode.asterisk, '*');
      assertValue(CharCode.plus, '+');
      assertValue(CharCode.comma, ',');
      assertValue(CharCode.dash, '-');
      assertValue(CharCode.period, '.');
      assertValue(CharCode.slash, '/');

      assertValue(CharCode.digit0, '0');
      assertValue(CharCode.digit1, '1');
      assertValue(CharCode.digit2, '2');
      assertValue(CharCode.digit3, '3');
      assertValue(CharCode.digit4, '4');
      assertValue(CharCode.digit5, '5');
      assertValue(CharCode.digit6, '6');
      assertValue(CharCode.digit7, '7');
      assertValue(CharCode.digit8, '8');
      assertValue(CharCode.digit9, '9');

      assertValue(CharCode.colon, ':');
      assertValue(CharCode.semicolon, ';');
      assertValue(CharCode.lessThan, '<');
      assertValue(CharCode.equals, '=');
      assertValue(CharCode.greaterThan, '>');
      assertValue(CharCode.questionMark, '?');
      assertValue(CharCode.atSign, '@');

      assertValue(CharCode.upperA, 'A');
      assertValue(CharCode.upperB, 'B');
      assertValue(CharCode.upperC, 'C');
      assertValue(CharCode.upperD, 'D');
      assertValue(CharCode.upperE, 'E');
      assertValue(CharCode.upperF, 'F');
      assertValue(CharCode.upperG, 'G');
      assertValue(CharCode.upperH, 'H');
      assertValue(CharCode.upperI, 'I');
      assertValue(CharCode.upperJ, 'J');
      assertValue(CharCode.upperK, 'K');
      assertValue(CharCode.upperL, 'L');
      assertValue(CharCode.upperM, 'M');
      assertValue(CharCode.upperN, 'N');
      assertValue(CharCode.upperO, 'O');
      assertValue(CharCode.upperP, 'P');
      assertValue(CharCode.upperQ, 'Q');
      assertValue(CharCode.upperR, 'R');
      assertValue(CharCode.upperS, 'S');
      assertValue(CharCode.upperT, 'T');
      assertValue(CharCode.upperU, 'U');
      assertValue(CharCode.upperV, 'V');
      assertValue(CharCode.upperW, 'W');
      assertValue(CharCode.upperX, 'X');
      assertValue(CharCode.upperY, 'Y');
      assertValue(CharCode.upperZ, 'Z');

      assertValue(CharCode.openSquareBracket, '[');
      assertValue(CharCode.backslash, '\\');
      assertValue(CharCode.closeSquareBracket, ']');
      assertValue(CharCode.caret, '^');
      assertValue(CharCode.underline, '_');
      assertValue(CharCode.backTick, '`');

      assertValue(CharCode.lowerA, 'a');
      assertValue(CharCode.lowerB, 'b');
      assertValue(CharCode.lowerC, 'c');
      assertValue(CharCode.lowerD, 'd');
      assertValue(CharCode.lowerE, 'e');
      assertValue(CharCode.lowerF, 'f');
      assertValue(CharCode.lowerG, 'g');
      assertValue(CharCode.lowerH, 'h');
      assertValue(CharCode.lowerI, 'i');
      assertValue(CharCode.lowerJ, 'j');
      assertValue(CharCode.lowerK, 'k');
      assertValue(CharCode.lowerL, 'l');
      assertValue(CharCode.lowerM, 'm');
      assertValue(CharCode.lowerN, 'n');
      assertValue(CharCode.lowerO, 'o');
      assertValue(CharCode.lowerP, 'p');
      assertValue(CharCode.lowerQ, 'q');
      assertValue(CharCode.lowerR, 'r');
      assertValue(CharCode.lowerS, 's');
      assertValue(CharCode.lowerT, 't');
      assertValue(CharCode.lowerU, 'u');
      assertValue(CharCode.lowerV, 'v');
      assertValue(CharCode.lowerW, 'w');
      assertValue(CharCode.lowerX, 'x');
      assertValue(CharCode.lowerY, 'y');
      assertValue(CharCode.lowerZ, 'z');

      assertValue(CharCode.openCurlyBrace, '{');
      assertValue(CharCode.pipe, '|');
      assertValue(CharCode.closeCurlyBrace, '}');
      assertValue(CharCode.tilde, '~');
    });
  });
}
