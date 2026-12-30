import '../../../../base/common/char_code.dart';
import '../../../../base/common/code_point_map.dart';
import '../../../../base/common/letter_case.dart';
import '../../../../base/common/strings.dart';

/// What a character is for the functions below.
enum _Kind {
  /// `\p{Lu}`
  capital,

  /// `\p{Ll}`
  small,

  /// Any other letter.
  letter,

  /// `\p{N}`
  number,
  other;

  bool get isLetter => index <= letter.index;
}

final _expressions = {
  _Kind.capital: RegExp(r'\p{Lu}', unicode: true),
  _Kind.small: RegExp(r'\p{Ll}', unicode: true),
  _Kind.letter: RegExp(r'\p{L}', unicode: true),
  _Kind.number: RegExp(r'\p{N}', unicode: true),
};

/// What was asked for. The expressions of the VM are slow.
final _kinds = CodePointMap(
  (codePoint) => 1 + _askFor(String.fromCharCode(codePoint)).index,
);

_Kind _kindOf(int codePoint) => .values[_kinds[codePoint] - 1];

_Kind _askFor(String character) {
  for (final MapEntry(:key, :value) in _expressions.entries) {
    if (value.hasMatch(character)) return key;
  }
  return .other;
}

/// The offset behind the character at [offset].
int _next(int offset, int codePoint) => offset + (codePoint >= 0x10000 ? 2 : 1);

/// Whether a new line begins behind [unit], as `^` of an expression sees it.
bool _endsLine(int unit) =>
    unit == CharCode.lineFeed ||
    unit == CharCode.carriageReturn ||
    unit == 0x2028 ||
    unit == 0x2029;

/// Each word begins with a capital: `Hello World's End`.
String toTitleCase(String text) {
  final lower = toLowerCase(text);
  final result = StringBuffer();
  var done = 0;
  var before = _Kind.other;
  int? previous;
  // Where the character is that a word begins with: the one before its letter, and
  // before an apostrophe between both.
  var start = 0;
  // Null when no apostrophe is between.
  _Kind? beforeApostrophe;
  for (var i = 0; i < lower.length;) {
    if (before == .small && _kindOf(lower.codeUnitAt(i)) == .small) {
      // Within a word.
      start = previous = i++;
      continue;
    }
    final codePoint = getNextCodePoint(lower, lower.length, i);
    final kind = _kindOf(codePoint);
    final end = _next(i, codePoint);
    final beginsWord =
        kind.isLetter &&
        !(beforeApostrophe ?? before).isLetter &&
        (beforeApostrophe != null || before != .number);
    if (beginsWord) {
      // What is before the letter can have a capital too, such as `ⓐ`.
      result
        ..write(lower.substring(done, start))
        ..write(toUpperCase(lower.substring(start, end)));
      done = end;
    }
    if (codePoint == CharCode.singleQuote) {
      beforeApostrophe = before;
      start = previous ?? i;
    } else {
      beforeApostrophe = null;
      start = i;
    }
    before = kind;
    previous = i;
    i = end;
  }
  result.write(lower.substring(done));
  return result.toString();
}

/// `parse_html_string`
String toSnakeCase(String text) => _separateWords(text, '_');

/// `parse-html-string`
String toKebabCase(String text) => _separateWords(text, '-');

/// Puts [separator] between a small letter and a capital, and before the last of
/// several capitals or numbers if a small letter comes next. All of it is in lower
/// case then.
String _separateWords(String text, String separator) {
  final replacesUnderscores = separator != '_';
  final result = StringBuffer();
  var done = 0;
  var before = _Kind.other;
  for (var i = 0; i < text.length;) {
    if (_kindOf(text.codeUnitAt(i)) == .small) {
      before = .small;
      i++;
      continue;
    }
    final codePoint = getNextCodePoint(text, text.length, i);
    final kind = _kindOf(codePoint);
    final end = _next(i, codePoint);
    if (kind == .capital) {
      final isWord = switch (before) {
        .small => true,
        .capital || .number =>
          end < text.length &&
              _kindOf(getNextCodePoint(text, text.length, end)) == .small,
        _ => false,
      };
      if (isWord) {
        result
          ..write(text.substring(done, i))
          ..write(separator);
        done = i;
      }
    } else if (replacesUnderscores &&
        codePoint == CharCode.underline &&
        i > 0 &&
        end < text.length &&
        !isTrimmed(text.codeUnitAt(i - 1)) &&
        !isTrimmed(text.codeUnitAt(end))) {
      result
        ..write(text.substring(done, i))
        ..write(separator);
      done = end;
    }
    before = kind;
    i = end;
  }
  result.write(text.substring(done));
  return toLowerCase(result.toString());
}

/// `parseHtmlString`, from words with a space, `_` or `-` between them. In several
/// lines a space stays.
String toCamelCase(String text) {
  final hasLines = text.contains('\n') || text.contains('\r');
  bool isBetweenWords(int unit) =>
      unit == CharCode.underline ||
      unit == CharCode.dash ||
      !hasLines && isTrimmed(unit);

  final result = StringBuffer();
  var isFirst = true;
  var start = 0;
  for (var i = 0; i <= text.length; i++) {
    if (i < text.length && !isBetweenWords(text.codeUnitAt(i))) continue;
    final word = text.substring(start, i);
    if (isFirst) {
      result.write(_withSmallStarts(word));
      isFirst = false;
    } else if (word.isNotEmpty) {
      result.write(_withCapital(word));
    }
    start = i + 1;
  }
  return result.toString();
}

String _withCapital(String word) =>
    '${toUpperCase(word[0])}${word.substring(1)}';

/// [word] with a small letter at the start of each line, unless two capitals are
/// there.
String _withSmallStarts(String word) {
  final result = StringBuffer();
  var done = 0;
  for (var i = 0; ;) {
    final first = getNextCodePoint(word, word.length, i);
    var end = _next(i, first);
    if (end >= word.length) break;
    if ((i == 0 || _endsLine(word.codeUnitAt(i - 1))) &&
        _kindOf(first) == .capital) {
      final second = getNextCodePoint(word, word.length, end);
      if (_kindOf(second) != .capital) {
        end = _next(end, second);
        result
          ..write(word.substring(done, i))
          ..write(toLowerCase(word.substring(i, end)));
        done = end;
      }
    }
    i = end;
  }
  result.write(word.substring(done));
  return result.toString();
}

/// `ParseHtmlString`, from words with a space, a tab, `_` or `-` between them, or
/// with a dot, which stays.
String toPascalCase(String text) {
  final result = StringBuffer();
  var start = 0;
  void addWord(int end) {
    if (start == end) return;
    final word = _withCapital(text.substring(start, end));
    result.write(
      _hasLineOfCapitals(word)
          ? word[0] + toLowerCase(word.substring(1))
          : word,
    );
  }

  for (var i = 0; i < text.length; i++) {
    switch (text.codeUnitAt(i)) {
      case CharCode.underline ||
          CharCode.dash ||
          CharCode.space ||
          CharCode.tab:
        addWord(i);
        start = i + 1;
      case CharCode.period:
        addWord(i + 1);
        start = i + 1;
    }
  }
  addWord(text.length);
  return result.toString();
}

/// Whether [word] has a line with nothing but capitals.
bool _hasLineOfCapitals(String word) {
  var isEmpty = true;
  var hasOther = false;
  for (var i = 0; i < word.length;) {
    final codePoint = getNextCodePoint(word, word.length, i);
    if (_endsLine(codePoint)) {
      if (!isEmpty && !hasOther) return true;
      isEmpty = true;
      hasOther = false;
    } else {
      isEmpty = false;
      hasOther |= _kindOf(codePoint) != .capital;
    }
    i = _next(i, codePoint);
  }
  return !isEmpty && !hasOther;
}
