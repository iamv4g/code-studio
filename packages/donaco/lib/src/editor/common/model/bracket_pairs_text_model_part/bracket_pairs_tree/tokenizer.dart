import 'dart:math' as math;

import '../../../../../base/common/char_code.dart';
import '../../../core/clamped_substring.dart';
import '../../../languages/supports/rich_edit_brackets.dart';
import '../../../tokens/line_tokens.dart';
import 'ast.dart';
import 'brackets.dart';
import 'length.dart';
import 'small_immutable_set.dart';

/// Splits a text into brackets and the texts between them.
abstract interface class ITokenizer {
  /// The end of the last token that was read.
  Length get offset;

  /// Returns null at the end of the text.
  Token? read();

  /// Returns what [read] returns next.
  Token? peek();

  void skip(Length length);
}

sealed class const Token() {
  AstNode get astNode;

  Length get length => astNode.length;
}

/// A text without brackets.
class const TextToken._(@override final TextAstNode astNode) extends Token {
  new(Length length) : this._(TextAstNode(length));
}

sealed class const BracketToken(
  @override final BracketAstNode astNode, {

  /// The id of an opening bracket, or for a closing bracket that of the first
  /// opening bracket that it closes.
  required final int bracketId,
}) extends Token {
  /// For an opening bracket only its id, for a closing bracket the ids of all
  /// opening brackets that it closes.
  SmallImmutableSet get bracketIds => astNode.bracketIds;
}

class const OpeningBracketToken(super.astNode, {required super.bracketId})
    extends BracketToken;

class const ClosingBracketToken(super.astNode, {required super.bracketId})
    extends BracketToken;

/// What a [TextBufferTokenizer] reads, such as a text model.
abstract interface class ITokenizerSource {
  int get lineCount;

  int getLineLength(int lineNumber);

  ILineTokensSource get tokenization;
}

abstract interface class ILineTokensSource {
  IViewLineTokens getLineTokens(int lineNumber);
}

/// Reads the tokens of a text model, and looks for brackets only outside of
/// comments, strings and regular expressions.
class TextBufferTokenizer(
  ITokenizerSource textModel,
  LanguageAgnosticBracketTokens bracketTokens,
) implements ITokenizer {
  final _reader = _NonPeekableTextBufferTokenizer(textModel, bracketTokens);

  @override
  Length get offset => _offset;
  Length _offset = .zero;

  /// The next token with whether there is one, or null if it was not read yet.
  ({Token? token})? _peeked;

  @override
  void skip(Length length) {
    _peeked = null;
    _offset = _offset.add(length);
    _reader.setPosition(_offset.lineCount, _offset.columnCount);
  }

  @override
  Token? read() {
    final token = peek();
    _peeked = null;
    if (token != null) {
      _offset = _offset.add(token.length);
    }
    return token;
  }

  @override
  Token? peek() => (_peeked ??= (token: _reader.read())).token;
}

/// Does not support peek.
class _NonPeekableTextBufferTokenizer(
  final ITokenizerSource _textModel,
  final LanguageAgnosticBracketTokens _bracketTokens,
) {
  final int _lineCount = _textModel.lineCount;
  final int _lastLineLength = _textModel.getLineLength(_textModel.lineCount);

  int _lineIdx = 0;
  int _lineCharOffset = 0;

  /// The tokens of the current line, or null if they were not read yet.
  IViewLineTokens? _lineTokens;

  /// The text of [_lineTokens], which a part of a line makes with each call.
  String _line = '';
  int _lineTokenOffset = 0;

  /// The bracket at the current place, if a text before it ended there.
  BracketToken? _peekedToken;

  void setPosition(int lineIdx, int column) {
    // We must not jump into a token!
    if (lineIdx != _lineIdx) {
      _lineIdx = lineIdx;
      _lineTokens = null;
    }
    _lineCharOffset = column;
    if (_lineTokens case final lineTokens?) {
      _lineTokenOffset = lineTokens.findTokenIndexAtOffset(column);
    }
    _peekedToken = null;
  }

  IViewLineTokens _readLine() {
    final lineTokens = _textModel.tokenization.getLineTokens(_lineIdx + 1);
    _lineTokens = lineTokens;
    _line = lineTokens.lineContent;
    return lineTokens;
  }

  Token? read() {
    if (_peekedToken case final token?) {
      _peekedToken = null;
      _lineCharOffset += token.length.columnCount;
      return token;
    }

    if (_lineIdx > _lineCount - 1 ||
        (_lineIdx == _lineCount - 1 && _lineCharOffset >= _lastLineLength)) {
      // We are after the end
      return null;
    }

    var lineTokens = _lineTokens;
    if (lineTokens == null) {
      lineTokens = _readLine();
      _lineTokenOffset = lineTokens.findTokenIndexAtOffset(_lineCharOffset);
    }

    final startLineIdx = _lineIdx;
    final startLineCharOffset = _lineCharOffset;

    // limits the length of text tokens.
    // If text tokens get too long, incremental updates will be slow
    var lengthHeuristic = 0;
    // Eventually break regardless of the line length so that very long lines
    // do not cause bad performance.
    // This effective limits max indentation to 500, as indentation is not
    // computed across multiple text nodes.
    while (lengthHeuristic <= 1500) {
      final tokenCount = lineTokens!.count;
      if (_lineTokenOffset < tokenCount) {
        final metadata = lineTokens.getMetadata(_lineTokenOffset);
        while (_lineTokenOffset + 1 < tokenCount &&
            metadata == lineTokens.getMetadata(_lineTokenOffset + 1)) {
          // Skip tokens that are identical.
          // Sometimes, (bracket) identifiers are split up into multiple tokens.
          _lineTokenOffset++;
        }

        final endOffset = lineTokens.getEndOffset(_lineTokenOffset);
        BracketToken? bracketToken;
        // Is there a bracket token next? Only consume text.
        if (metadata.containsBalancedBrackets &&
            metadata.tokenType == .other &&
            _lineCharOffset < endOffset) {
          bracketToken = _findBracket(lineTokens, endOffset);
        }

        lengthHeuristic += endOffset - _lineCharOffset;

        if (bracketToken != null) {
          // Don't skip the entire token, as a single token could contain
          // multiple brackets.
          if (startLineIdx != _lineIdx ||
              startLineCharOffset != _lineCharOffset) {
            // There is text before the bracket
            _peekedToken = bracketToken;
            break;
          }
          // Consume the peeked token
          _lineCharOffset += bracketToken.length.columnCount;
          return bracketToken;
        }

        // Skip the entire token, as the token contains no brackets at all.
        _lineTokenOffset++;
        _lineCharOffset = endOffset;
      } else {
        if (_lineIdx == _lineCount - 1) {
          // The tokens may end before the text. Without a step forward this
          // would return an empty text for ever, as upstream does.
          _lineCharOffset = math.max(_lineCharOffset, _lastLineLength);
          break;
        }
        _lineIdx++;
        lineTokens = _readLine();
        _lineTokenOffset = 0;
        _lineCharOffset = 0;

        lengthHeuristic += 33; // max 1000/33 = 30 lines
        // This limits the amount of work to recompute min-indentation

        if (lengthHeuristic > 1000) {
          // only break (automatically) at the end of line.
          break;
        }
      }
    }

    // If a token contains some proper indentation, it also contains
    // \n{INDENTATION+}(?!{INDENTATION}), unless the line is too long.
    // Thus, the min indentation of the document is the minimum min indentation
    // of every text node.
    return TextToken(
      .between(
        startLineCount: startLineIdx,
        startColumnCount: startLineCharOffset,
        endLineCount: _lineIdx,
        endColumnCount: _lineCharOffset,
      ),
    );
  }

  /// Finds the first bracket up to [endOffset], and moves to it.
  BracketToken? _findBracket(IViewLineTokens lineTokens, int endOffset) {
    final brackets = _bracketTokens.getSingleLanguageBracketTokens(
      lineTokens.getLanguageId(_lineTokenOffset),
    );
    if (brackets.isEmpty) {
      return null;
    }
    if (brackets.hasOnlySigns) {
      final end = math.min(endOffset, _line.length);
      for (var i = _lineCharOffset; i < end; i++) {
        if (brackets.getTokenAt(_line, i, end) case final token?) {
          // Consume leading text of the token
          _lineCharOffset = i;
          return token;
        }
      }
      return null;
    }
    final start = _lineCharOffset;
    final match = findFirstBracket(
      brackets.regExp!,
      endOffset - start,
      (length) => _line.clampedSubstring(start, start + length),
    );
    if (match == null) {
      return null;
    }
    final token = brackets.getToken(match[0]!);
    if (token != null) {
      // Consume leading text of the token
      _lineCharOffset += match.start;
    }
    return token;
  }
}

/// Looks for brackets everywhere in a text, also in comments and strings.
class FastTokenizer(String text, BracketTokens brackets) implements ITokenizer {
  final List<Token> _tokens = _tokenize(text, brackets);
  int _idx = 0;

  /// As upstream, it does not follow what was read.
  @override
  Length get offset => .zero;

  @override
  Token? read() {
    final token = peek();
    _idx++;
    return token;
  }

  @override
  Token? peek() => _tokens.elementAtOrNull(_idx);

  @override
  void skip(Length length) => throw UnsupportedError('skip');

  static List<Token> _tokenize(String text, BracketTokens brackets) {
    final tokens = <Token>[];
    // Most texts between brackets are short, so that they share their tokens.
    final smallTextTokens = [
      for (var lineCount = 0; lineCount < 2; lineCount++)
        [
          for (var columnCount = 0; columnCount < 60; columnCount++)
            TextToken(Length(lineCount, columnCount)),
        ],
    ];

    var lineCount = 0;
    var lineStart = 0;
    var lastTokenEnd = 0;
    var lastTokenEndLine = 0;

    void addText(int end) {
      if (lastTokenEnd == end) {
        return;
      }
      final length = Length.between(
        startLineCount: lastTokenEndLine,
        startColumnCount: lastTokenEnd - lineStart,
        endLineCount: lineCount,
        endColumnCount: end - lineStart,
      );
      tokens.add(
        smallTextTokens
                .elementAtOrNull(length.lineCount)
                ?.elementAtOrNull(length.columnCount) ??
            TextToken(length),
      );
    }

    void addLine(int start) {
      lineCount++;
      lineStart = start;
    }

    void addBracket(int start, BracketToken token) {
      addText(start);
      tokens.add(token);
      lastTokenEnd = start + token.length.columnCount;
      lastTokenEndLine = lineCount;
    }

    // If a token contains indentation, it also contains
    // \n{INDENTATION+}(?!{INDENTATION})
    if (brackets.regExpPattern case final pattern?) {
      if (brackets.hasOnlySigns) {
        for (var i = 0; i < text.length; i++) {
          if (text.codeUnitAt(i) == CharCode.lineFeed) {
            addLine(i + 1);
          } else if (brackets.getTokenAt(text, i, text.length)
              case final token?) {
            addBracket(i, token);
            i = lastTokenEnd - 1;
          }
        }
      } else {
        final regExp = RegExp('$pattern|\n', caseSensitive: false);
        for (final match in regExp.allMatches(text)) {
          final value = match[0]!;
          if (value == '\n') {
            addLine(match.end);
          } else if (brackets.getToken(value) case final token?) {
            addBracket(match.start, token);
          }
        }
      }
    }
    addText(text.length);
    return tokens;
  }
}
