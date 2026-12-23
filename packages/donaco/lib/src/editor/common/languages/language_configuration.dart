import '../../../base/common/char_code.dart';
import '../encoded_token_attributes.dart';
import 'supports.dart';

/// Configuration for line comments.
class const LineCommentConfig({
  /// The line comment token, like `//`
  required final String comment,

  /// Whether the comment token should not be indented and placed at the first
  /// column.
  final bool noIndent = false,
});

/// Describes how comments for a language work.
class const CommentRule({
  /// The line comment token, like `// this is a comment`.
  final LineCommentConfig? lineComment,

  /// The block comment character pair, like `/* block comment */`
  final CharacterPair? blockComment,
});

/// The language configuration interface defines the contract between extensions
/// and various editor features, like automatic bracket insertion, automatic
/// indentation etc.
class const LanguageConfiguration({
  /// The language's comment settings.
  final CommentRule? comments,

  /// The language's brackets.
  /// This configuration implicitly affects pressing Enter around these brackets.
  final List<CharacterPair>? brackets,

  /// The language's word definition.
  /// If the language supports Unicode identifiers (e.g. JavaScript), it is
  /// preferable to provide a word definition that uses exclusion of known
  /// separators.
  /// e.g.: A regex that matches anything except known separators (and dot is
  /// allowed to occur in a floating point number):
  /// ```txt
  /// (-?\d*\.\d\w*)|([^\`\~\!\@\#\%\^\&\*\(\)\-\=\+\[\{\]\}\\\|\;\:\'\"\,\.\<\>\/\?\s]+)
  /// ```
  final RegExp? wordPattern,

  /// The language's indentation settings.
  final IndentationRule? indentationRules,

  /// The language's rules to be evaluated when pressing Enter.
  final List<OnEnterRule>? onEnterRules,

  /// The language's auto closing pairs. The 'close' character is automatically
  /// inserted with the 'open' character is typed. If not set, the configured
  /// brackets will be used.
  final List<AutoClosingPairConditional>? autoClosingPairs,

  /// The language's surrounding pairs. When the 'open' character is typed on a
  /// selection, the selected string is surrounded by the open and close
  /// characters. If not set, the autoclosing pairs settings will be used.
  final List<AutoClosingPair>? surroundingPairs,

  /// Defines a list of bracket pairs that are colorized depending on their
  /// nesting level.
  /// If not set, the configured brackets will be used.
  final List<CharacterPair>? colorizedBracketPairs,

  /// Defines what characters must be after the cursor for bracket or quote
  /// autoclosing to occur when using the 'languageDefined' autoclosing setting.
  ///
  /// This is typically the set of characters which can not start an expression,
  /// such as whitespace, closing brackets, non-unary operators, etc.
  final String? autoCloseBefore,

  /// The language's folding rules.
  final FoldingRules? folding,

  /// The language's documentation comments. Only [CharacterPairSupport] reads
  /// it, as one more auto closing pair.
  final DocComment? docComment,
});

/// Describes indentation rules for a language.
class const IndentationRule({
  /// If a line matches this pattern, then all the lines after it should be
  /// unindented once (until another rule matches).
  required final RegExp decreaseIndentPattern,

  /// If a line matches this pattern, then all the lines after it should be
  /// indented once (until another rule matches).
  required final RegExp increaseIndentPattern,

  /// If a line matches this pattern, then **only the next line** after it
  /// should be indented once.
  final RegExp? indentNextLinePattern,

  /// If a line matches this pattern, then its indentation should not be changed
  /// and it should not be evaluated against the other rules.
  final RegExp? unIndentedLinePattern,
});

/// Describes language specific folding markers such as '#region' and
/// '#endregion'.
/// The start and end regexes will be tested against the contents of all lines
/// and must be designed efficiently:
/// - the regex should start with '^'
class const FoldingMarkers({
  required final RegExp start,
  required final RegExp end,
});

/// Describes folding rules for a language.
class const FoldingRules({
  /// Used by the indentation based strategy to decide whether empty lines belong
  /// to the previous or the next block.
  /// A language adheres to the off-side rule if blocks in that language are
  /// expressed by their indentation.
  /// See [wikipedia](https://en.wikipedia.org/wiki/Off-side_rule) for more
  /// information.
  /// If not set, `false` is used and empty lines belong to the previous block.
  final bool offSide = false,

  /// Region markers used by the language.
  final FoldingMarkers? markers,
});

/// Describes a rule to be evaluated when pressing Enter.
class const OnEnterRule({
  /// This rule will only execute if the text before the cursor matches this
  /// regular expression.
  required final RegExp beforeText,

  /// This rule will only execute if the text after the cursor matches this
  /// regular expression.
  final RegExp? afterText,

  /// This rule will only execute if the text above the this line matches this
  /// regular expression.
  final RegExp? previousLineText,

  /// The action to execute.
  required final EnterAction action,
});

/// Definition of documentation comments (e.g. Javadoc/JSdoc)
class const DocComment({
  /// The string that starts a doc comment (e.g. '/**')
  required final String open,

  /// The string that appears on the last line and closes the doc comment (e.g.
  /// ' * /').
  final String close = '',
});

/// Two characters, like a pair of opening and closing brackets.
typedef CharacterPair = ({String open, String close});

class const AutoClosingPair({
  required final String open,
  required final String close,
});

class const AutoClosingPairConditional({
  required super.open,
  required super.close,

  /// The tokens in which the pair is not closed: `string`, `comment` and
  /// `regex`. Others are ignored.
  final List<String> notIn = const [],

  /// The pair is only closed if the text before the cursor matches this regular
  /// expression.
  final RegExp? beforeText,
}) extends AutoClosingPair;

/// Describes what to do with the indentation when pressing Enter.
enum IndentAction {
  /// Insert new line and copy the previous line's indentation.
  none,

  /// Insert new line and indent once (relative to the previous line's
  /// indentation).
  indent,

  /// Insert two new lines:
  ///  - the first one indented which will hold the cursor
  ///  - the second one at the same indentation level
  indentOutdent,

  /// Insert new line and outdent once (relative to the previous line's
  /// indentation).
  outdent,
}

/// Describes what to do when pressing Enter.
class const EnterAction({
  /// Describe what to do with the indentation.
  required final IndentAction indentAction,

  /// Describes text to be appended after the new line and after the indentation.
  final String appendText = '',

  /// Describes the number of characters to remove from the new line's
  /// indentation.
  final int removeText = 0,
});

/// An [EnterAction] for a line whose indentation is known.
class const CompleteEnterAction({
  /// Describe what to do with the indentation.
  required final IndentAction indentAction,

  /// Describes text to be appended after the new line and after the indentation.
  required final String appendText,

  /// Describes the number of characters to remove from the new line's
  /// indentation.
  required final int removeText,

  /// The line's indentation minus removeText
  required final String indentation,
});

/// An auto closing pair that can answer whether to close.
class StandardAutoClosingPairConditional(AutoClosingPairConditional source)
    extends AutoClosingPair {
  this : super(open: source.open, close: source.close);

  final RegExp? beforeText = source.beforeText;
  final bool _inString = !source.notIn.contains('string');
  final bool _inComment = !source.notIn.contains('comment');
  final bool _inRegEx = !source.notIn.contains('regex');

  bool shouldAutoCloseBefore(String text) => beforeText?.hasMatch(text) ?? true;

  bool isOK(StandardTokenType standardToken) => switch (standardToken) {
    .other => true,
    .comment => _inComment,
    .string => _inString,
    .regEx => _inRegEx,
  };

  bool shouldAutoClose(ScopedLineTokens context, int column) {
    // Always complete on empty line
    if (context.tokenCount == 0) {
      return true;
    }

    final tokenIndex = context.findTokenIndexAtOffset(column - 2);
    return isOK(context.getStandardTokenType(tokenIndex));
  }

  /// A character in the range [0-9a-zA-Z] that does not appear in the open or
  /// close, or null if there is none.
  late final String? neutralCharacter =
      _findNeutralCharacterInRange(CharCode.digit0, CharCode.digit9) ??
      _findNeutralCharacterInRange(CharCode.lowerA, CharCode.lowerZ) ??
      _findNeutralCharacterInRange(CharCode.upperA, CharCode.upperZ);

  String? _findNeutralCharacterInRange(int fromCharCode, int toCharCode) {
    for (var charCode = fromCharCode; charCode <= toCharCode; charCode++) {
      final character = String.fromCharCode(charCode);
      if (!open.contains(character) && !close.contains(character)) {
        return character;
      }
    }
    return null;
  }
}

/// It is useful to be able to get pairs using either end of open and close.
class AutoClosingPairs(List<StandardAutoClosingPairConditional> pairs) {
  this {
    for (final pair in pairs) {
      final StandardAutoClosingPairConditional(:open, :close) = pair;
      _append(autoClosingPairsOpenByStart, _firstCharacter(open), pair);
      _append(autoClosingPairsOpenByEnd, _lastCharacter(open), pair);
      _append(autoClosingPairsCloseByStart, _firstCharacter(close), pair);
      _append(autoClosingPairsCloseByEnd, _lastCharacter(close), pair);
      if (close.length == 1 && open.length == 1) {
        _append(autoClosingPairsCloseSingleChar, close, pair);
      }
    }
  }

  /// Key is first character of open
  final Map<String, List<StandardAutoClosingPairConditional>>
  autoClosingPairsOpenByStart = {};

  /// Key is last character of open
  final Map<String, List<StandardAutoClosingPairConditional>>
  autoClosingPairsOpenByEnd = {};

  /// Key is first character of close
  final Map<String, List<StandardAutoClosingPairConditional>>
  autoClosingPairsCloseByStart = {};

  /// Key is last character of close
  final Map<String, List<StandardAutoClosingPairConditional>>
  autoClosingPairsCloseByEnd = {};

  /// Key is close. Only has pairs that are a single character
  final Map<String, List<StandardAutoClosingPairConditional>>
  autoClosingPairsCloseSingleChar = {};

  static void _append(
    Map<String, List<StandardAutoClosingPairConditional>> target,
    String key,
    StandardAutoClosingPairConditional pair,
  ) => (target[key] ??= []).add(pair);

  static String _firstCharacter(String text) => text.isEmpty ? '' : text[0];

  static String _lastCharacter(String text) =>
      text.isEmpty ? '' : text[text.length - 1];
}
