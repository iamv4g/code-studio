import 'dart:math' as math;

import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart' as strings;
import '../languages.dart';
import '../tokens/line_tokens.dart';
import 'language.dart';
import 'null_tokenize.dart';

/// Returns [text] as HTML, with the CSS classes of its tokens, as far as the
/// tokenizer of [languageId] is there already.
String tokenizeToStringSync(
  ILanguageService languageService,
  String text,
  String languageId,
) => tokenizeWith(
  tokenizationRegistry.get(languageId),
  text,
  languageService.languageIdCodec,
);

/// Returns [text] as HTML, with the CSS classes of its tokens. Waits for the
/// tokenizer of [languageId]; without one the text has a single token in each
/// line.
Future<String> tokenizeToString(
  ILanguageService languageService,
  String text,
  String? languageId,
) async => tokenizeWith(
  languageId == null
      ? null
      : await tokenizationRegistry.getOrCreate(languageId),
  text,
  languageService.languageIdCodec,
);

/// Returns [text] as HTML, with the CSS classes of the tokens that [support]
/// finds.
String tokenizeWith(
  ITokenizationSupport? support,
  String text,
  ILanguageIdCodec languageIdCodec,
) {
  final result = StringBuffer('<div class="monaco-tokenized-source">');
  var state = support?.getInitialState() ?? kNullState;
  var isFirst = true;
  for (final line in strings.splitLines(text)) {
    if (!isFirst) {
      result.write('<br/>');
    }
    isFirst = false;
    final EncodedTokenizationResult(:tokens, :endState) =
        support?.tokenizeEncoded(line, state, hasEol: true) ??
        nullTokenizeEncoded(.nullLanguage, state);
    LineTokens.convertToEndOffset(tokens, line.length);
    final lineTokens = LineTokens(tokens, line, languageIdCodec);
    lineTokens.forEach((i) {
      result
        ..write('<span class="')
        ..write(lineTokens.getClassName(i))
        ..write('">')
        ..write(strings.escape(lineTokens.getTokenText(i)))
        ..write('</span>');
    });
    state = endState;
  }
  result.write('</div>');
  return result.toString();
}

/// Writes the part of [text] from [startOffset] to [endOffset] to [out] as HTML,
/// in the [colorMap] of its [tokens].
///
/// Tabs become spaces, as many as the whole line has there. With [useNbsp] every
/// other one of several spaces does not break, for programs that would show them
/// as one.
void writeLineAsHtml(
  StringSink out,
  String text,
  IViewLineTokens tokens, {
  required List<String> colorMap,
  required int startOffset,
  required int endOffset,
  required int tabSize,
  required bool useNbsp,
}) {
  out.write('<div>');
  var offset = 0;
  var width = 0;
  var isAfterSpace = true;

  for (var i = 0; i < tokens.count; i++) {
    final tokenEnd = tokens.getEndOffset(i);
    final isShown = tokenEnd > startOffset;
    if (isShown) {
      out
        ..write('<span style="')
        ..write(tokens.getInlineStyle(i, colorMap))
        ..write('">');
    }
    final end = math.min(math.min(tokenEnd, endOffset), text.length);
    // What is not written yet and needs no change
    var plainStart = math.max(offset, startOffset);
    void writePlain() {
      if (plainStart < offset) {
        out.write(text.substring(plainStart, offset));
      }
      plainStart = offset + 1;
    }

    for (; offset < end; offset++) {
      final char = text.codeUnitAt(offset);
      if (char == CharCode.tab) {
        final spaces = tabSize - width % tabSize;
        width += spaces;
        if (offset >= startOffset) {
          writePlain();
          for (var i = 0; i < spaces; i++) {
            isAfterSpace = !(useNbsp && isAfterSpace);
            out.write(isAfterSpace ? ' ' : '&#160;');
          }
        }
        continue;
      }
      width += strings.isFullWidthCharacter(char) ? 2 : 1;
      if (offset < startOffset) {
        continue;
      }
      if (char == CharCode.space) {
        isAfterSpace = !(useNbsp && isAfterSpace);
        if (!isAfterSpace) {
          writePlain();
          out.write('&#160;');
        }
        continue;
      }
      isAfterSpace = false;
      if (char > CharCode.greaterThan && char < CharCode.nextLine) {
        continue;
      }
      final replacement = switch (char) {
        CharCode.lessThan => '&lt;',
        CharCode.greaterThan => '&gt;',
        CharCode.ampersand => '&amp;',
        0 => '&#00;',
        CharCode.utf8Bom ||
        CharCode.lineSeparator ||
        CharCode.paragraphSeparator ||
        CharCode.nextLine => '\ufffd',
        // A space without a width, as it would break the line
        CharCode.carriageReturn => '&#8203;',
        _ => null,
      };
      if (replacement != null) {
        writePlain();
        out.write(replacement);
      }
    }
    writePlain();
    if (isShown) {
      out.write('</span>');
      if (offset >= endOffset) {
        break;
      }
    }
  }
  out.write('</div>');
}
