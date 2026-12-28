import 'dart:math' as math;

import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart' as strings;
import '../encoded_token_attributes.dart';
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

/// Writes lines to [_out] as HTML, with their tokens in the colors of
/// [_colorMap].
///
/// Tabs become spaces, as many as the whole line has there. With [_useNbsp]
/// every other one of several spaces does not break, for programs that would
/// show them as one.
class ColoredLineWriter(
  final StringSink _out, {
  required final List<String> _colorMap,
  required final int _tabSize,
  required final bool _useNbsp,
}) {
  /// The tag before a token, which costs more to make than the rest of it.
  final Map<TokenMetadata, String> _openingTags = {};

  /// Writes the part of [text] from [startOffset] to [endOffset].
  void write(
    String text,
    IViewLineTokens tokens, {
    required int startOffset,
    required int endOffset,
  }) {
    _out.write('<div>');
    var offset = 0;
    var width = 0;
    var isAfterSpace = true;
    for (var i = 0; i < tokens.count; i++) {
      final tokenEnd = tokens.getEndOffset(i);
      final isShown = tokenEnd > startOffset;
      if (isShown) {
        _out.write(
          _openingTags[tokens.getMetadata(i)] ??=
              '<span style="${tokens.getInlineStyle(i, _colorMap)}">',
        );
      }
      final end = math.min(math.min(tokenEnd, endOffset), text.length);
      // What is not written yet and needs no change
      var plainStart = math.max(offset, startOffset);
      for (; offset < end; offset++) {
        final char = text.codeUnitAt(offset);
        final columns = char == CharCode.tab
            ? _tabSize - width % _tabSize
            : strings.isFullWidthCharacter(char)
            ? 2
            : 1;
        width += columns;
        if (offset < startOffset) {
          continue;
        }
        String? replacement;
        if (char == CharCode.tab || char == CharCode.space) {
          final isChanged = char == CharCode.tab || _useNbsp && isAfterSpace;
          for (var i = 0; i < columns; i++) {
            isAfterSpace = !(_useNbsp && isAfterSpace);
            if (isChanged) {
              replacement =
                  '${replacement ?? ''}${isAfterSpace ? ' ' : '&#160;'}';
            }
          }
        } else {
          isAfterSpace = false;
          replacement = _replacementOf(char);
        }
        if (replacement != null) {
          if (plainStart < offset) {
            _out.write(text.substring(plainStart, offset));
          }
          _out.write(replacement);
          plainStart = offset + 1;
        }
      }
      if (plainStart < offset) {
        _out.write(text.substring(plainStart, offset));
      }
      if (isShown) {
        _out.write('</span>');
        if (offset >= endOffset) {
          break;
        }
      }
    }
    _out.write('</div>');
  }

  static String? _replacementOf(int char) => switch (char) {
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
}
