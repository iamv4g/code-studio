import 'dart:math' as math;

import '../../../../../base/common/char_code.dart';
import '../../../core/clamped_substring.dart';
import '../../../encoded_token_attributes.dart';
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

  /// Most texts between brackets are short, so that they share their tokens.
  ///
  /// They are in one list, those without a line ending first.
  static final List<TextToken> _short = [
    for (var lineCount = 0; lineCount < 2; lineCount++)
      for (var columnCount = 0; columnCount < _shortLength; columnCount++)
        TextToken(Length(lineCount, columnCount)),
  ];
  static const _shortLength = 60;

  /// The token of a text of this length, which can be one that others have too.
  factory shared(int lineCount, int columnCount) =>
      lineCount < 2 && columnCount < _shortLength
      ? _short[lineCount * _shortLength + columnCount]
      : TextToken(Length(lineCount, columnCount));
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

  /// The place of the reader, unless it is behind the token that was peeked.
  ///
  /// Only a parser with an old tree asks for it, so that it is not added up
  /// token by token.
  @override
  Length get offset => _hasPeeked
      ? Length(_peekedLineIdx, _peekedColumn)
      : Length(_reader._lineIdx, _reader._lineCharOffset);

  /// The next token, or null if there is none or if it was not read yet.
  Token? _peeked;
  bool _hasPeeked = false;

  /// Where [_peeked] starts.
  int _peekedLineIdx = 0;
  int _peekedColumn = 0;

  @override
  void skip(Length length) {
    final end = offset.add(length);
    _hasPeeked = false;
    _reader.setPosition(end.lineCount, end.columnCount);
  }

  @override
  Token? read() {
    final token = peek();
    _hasPeeked = false;
    return token;
  }

  @override
  Token? peek() {
    if (!_hasPeeked) {
      _peekedLineIdx = _reader._lineIdx;
      _peekedColumn = _reader._lineCharOffset;
      _peeked = _reader.read();
      _hasPeeked = true;
    }
    return _peeked;
  }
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

  /// The brackets of the last language that was asked for, and its number.
  ///
  /// They cannot be out of date: a tokenizer reads the text once, and the
  /// configuration of a language does not change meanwhile.
  BracketTokens? _brackets;
  LanguageId _bracketsLanguageId = .nullLanguage;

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
          bracketToken = _findBracket(
            _getBrackets(lineTokens, metadata.languageId),
            endOffset,
          );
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
    return startLineIdx == _lineIdx
        ? TextToken.shared(0, _lineCharOffset - startLineCharOffset)
        : TextToken.shared(_lineIdx - startLineIdx, _lineCharOffset);
  }

  /// The brackets of the language of the current token, which has the number
  /// [languageId].
  BracketTokens _getBrackets(
    IViewLineTokens lineTokens,
    LanguageId languageId,
  ) {
    if (_brackets case final brackets? when languageId == _bracketsLanguageId) {
      return brackets;
    }
    _bracketsLanguageId = languageId;
    return _brackets = _bracketTokens.getSingleLanguageBracketTokens(
      lineTokens.getLanguageId(_lineTokenOffset),
    );
  }

  /// Finds the first of [brackets] up to [endOffset], and moves to it.
  BracketToken? _findBracket(BracketTokens brackets, int endOffset) {
    if (brackets.isEmpty) {
      return null;
    }
    if (!brackets.hasOnlySigns) {
      return _findBracketWithRegExp(brackets, endOffset);
    }
    final end = math.min(endOffset, _line.length);
    for (
      var i = brackets.findStop(_line, _lineCharOffset, end);
      i < end;
      i = brackets.findStop(_line, i + 1, end)
    ) {
      if (brackets.getTokenAt(_line, i, end) case final token?) {
        // Consume leading text of the token
        _lineCharOffset = i;
        return token;
      }
    }
    return null;
  }

  /// A function of its own, because its closure costs time also where it is not
  /// reached.
  BracketToken? _findBracketWithRegExp(BracketTokens brackets, int endOffset) {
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
    var lineCount = 0;
    var lineStart = 0;
    var lastTokenEnd = 0;
    var lastTokenEndLine = 0;

    void addText(int end) {
      if (lastTokenEnd == end) {
        return;
      }
      tokens.add(
        lastTokenEndLine == lineCount
            ? TextToken.shared(0, end - lastTokenEnd)
            : TextToken.shared(lineCount - lastTokenEndLine, end - lineStart),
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
        final end = text.length;
        for (
          var i = brackets.findStop(text, 0, end);
          i < end;
          i = brackets.findStop(text, i + 1, end)
        ) {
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
    } else {
      // Upstream counts no lines here, so that its tree is one line long. No later
      // place fits to it, and an edit there reads one long text again.
      for (var i = text.indexOf('\n'); i != -1; i = text.indexOf('\n', i + 1)) {
        addLine(i + 1);
      }
    }
    addText(text.length);
    return tokens;
  }
}
