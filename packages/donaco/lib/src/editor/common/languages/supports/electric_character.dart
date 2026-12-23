import '../../core/clamped_substring.dart';
import '../supports.dart';
import 'rich_edit_brackets.dart';

/// What typing an electric character does.
typedef ElectricAction = ({
  /// The line will be indented at the same level of the line which contains the
  /// matching given bracket type.
  String matchOpenBracket,
});

/// Finds closing brackets that change the indentation of their line.
class const BracketElectricCharacterSupport(
  final RichEditBrackets? _richEditBrackets,
) {
  List<String> get electricCharacters => {
    for (final bracket in _richEditBrackets?.brackets ?? <RichEditBracket>[])
      for (final close in bracket.close)
        close.isEmpty ? '' : close[close.length - 1],
  }.toList();

  ElectricAction? onElectricCharacter(
    String character,
    ScopedLineTokens context,
    int column,
  ) {
    final richEditBrackets = _richEditBrackets;
    if (richEditBrackets == null || richEditBrackets.brackets.isEmpty) {
      return null;
    }

    final tokenIndex = context.findTokenIndexAtOffset(column - 1);
    if (ignoreBracketsInToken(context.getStandardTokenType(tokenIndex))) {
      return null;
    }

    final text =
        context.lineContent.clampedSubstring(0, column - 1) + character;

    final range = findPrevBracketInRange(
      richEditBrackets.reversedRegex,
      1,
      text,
      0,
      text.length,
    );
    if (range == null) {
      return null;
    }

    final bracketText = text
        .substring(range.startColumn - 1, range.endColumn - 1)
        .toLowerCase();

    if (richEditBrackets.textIsOpenBracket[bracketText] ?? false) {
      return null;
    }

    final textBeforeBracket = context.getActualLineContentBefore(
      range.startColumn - 1,
    );
    if (!RegExp(r'^\s*$').hasMatch(textBeforeBracket)) {
      // There is other text on the line before the bracket
      return null;
    }

    return (matchOpenBracket: bracketText);
  }
}
