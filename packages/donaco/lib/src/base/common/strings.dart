import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'char_code.dart';
import 'platform.dart';
import 'strings_data.dart';
import 'uint.dart';

/// Whether [str] is null, empty or has only whitespace.
///
/// `String.trim` also removes U+0085, which JavaScript does not.
bool isFalsyOrWhitespace(String? str) =>
    str == null || !_nonWhitespaceRegExp.hasMatch(str);

final RegExp _nonWhitespaceRegExp = RegExp(r'\S');

final RegExp _formatRegExp = RegExp(r'{(\d+)}');

/// Helper to produce a string with a variable number of arguments. Insert
/// variable segments into the string using the {n} notation where N is the
/// index of the argument following the string.
String format(String value, [List<Object?> args = const []]) {
  if (args.isEmpty) {
    return value;
  }
  return value.replaceAllMapped(_formatRegExp, (match) {
    final idx = int.tryParse(match[1]!);
    return idx == null || idx >= args.length ? match[0]! : '${args[idx]}';
  });
}

/// Encodes the given value so that it can be used as literal value in html
/// attributes.
///
/// In other words, computes `$val`, such that `attr` in `<div attr="$val" />`
/// has the runtime value `value`.
/// This prevents XSS injection.
String htmlAttributeEncodeValue(String value) => value.replaceAllMapped(
  RegExp('[<>"\'&]'),
  (match) => switch (match[0]) {
    '<' => '&lt;',
    '>' => '&gt;',
    '"' => '&quot;',
    "'" => '&apos;',
    _ => '&amp;',
  },
);

/// Converts HTML characters inside the string to use entities instead. Makes
/// the string safe from being used e.g. in HTMLElement.innerHTML.
String escape(String html) =>
    const HtmlEscape(HtmlEscapeMode.element).convert(html);

/// Removes all occurrences of [needle] (default is a blank) from the beginning
/// and end of [haystack].
String trim(String haystack, [String needle = ' ']) =>
    rtrim(ltrim(haystack, needle), needle);

/// Removes all occurrences of [needle] from the beginning of [haystack].
String ltrim(String haystack, String needle) {
  if (haystack.isEmpty || needle.isEmpty) {
    return haystack;
  }

  var offset = 0;
  while (haystack.startsWith(needle, offset)) {
    offset += needle.length;
  }
  return haystack.substring(offset);
}

/// Removes all occurrences of [needle] from the end of [haystack].
String rtrim(String haystack, String needle) {
  if (haystack.isEmpty || needle.isEmpty) {
    return haystack;
  }

  var offset = haystack.length;
  while (offset >= needle.length &&
      haystack.startsWith(needle, offset - needle.length)) {
    offset -= needle.length;
  }
  return haystack.substring(0, offset);
}

/// Creates a regular expression that finds [searchString], which is one itself
/// if [isRegex] is set.
///
/// Upstream's option `global` has no meaning in Dart: `firstMatch` and
/// `allMatches` say how far to search.
RegExp createRegExp(
  String searchString, {
  required bool isRegex,
  bool matchCase = false,
  bool wholeWord = false,
  bool multiline = false,
  bool unicode = false,
}) {
  if (searchString.isEmpty) {
    throw ArgumentError('Cannot create regex from empty string');
  }
  if (!isRegex) {
    searchString = RegExp.escape(searchString);
  }
  if (wholeWord) {
    final notAtBoundary = RegExp(r'\B');
    if (!notAtBoundary.hasMatch(searchString[0])) {
      searchString = '\\b$searchString';
    }
    if (!notAtBoundary.hasMatch(searchString[searchString.length - 1])) {
      searchString = '$searchString\\b';
    }
  }
  return RegExp(
    searchString,
    caseSensitive: matchCase,
    multiLine: multiline,
    unicode: unicode,
  );
}

/// Whether [regexp] matches an empty string, so that a loop over its matches
/// may not advance.
bool regExpLeadsToEndlessLoop(RegExp regexp) {
  // Exit early if it's one of these special cases which are meant to match
  // against an empty string
  if (const {'^', r'^$', r'$', r'^\s*$'}.contains(regexp.pattern)) {
    return false;
  }

  // We check against an empty string. If the regular expression doesn't advance
  // (e.g. ends in an endless loop) it will match an empty string.
  return regexp.hasMatch('');
}

List<String> splitLines(String str) => str.split(_lineEndingRegExp);

final RegExp _lineEndingRegExp = RegExp(r'\r\n|\r|\n');

/// Returns first index of the string that is not whitespace.
/// If string is empty or contains only whitespaces, returns -1
int firstNonWhitespaceIndex(String str) {
  for (var i = 0, len = str.length; i < len; i++) {
    final chCode = str.codeUnitAt(i);
    if (chCode != CharCode.space && chCode != CharCode.tab) {
      return i;
    }
  }
  return -1;
}

/// Returns the leading whitespace of the string.
/// If the string contains only whitespaces, returns entire string
String getLeadingWhitespace(String str, [int start = 0, int? end]) {
  end ??= str.length;
  for (var i = start; i < end; i++) {
    final chCode = _charCodeAt(str, i);
    if (chCode != CharCode.space && chCode != CharCode.tab) {
      return _substring(str, start, i);
    }
  }
  return _substring(str, start, end);
}

/// Whether `trim` of JavaScript removes [charCode]. `trim` of Dart also removes
/// U+0085.
bool isTrimmed(int charCode) => switch (charCode) {
  < 0x80 => charCode == 0x20 || charCode >= 0x09 && charCode <= 0x0D,
  0xA0 || 0x1680 || 0x2028 || 0x2029 || 0x202F || 0x205F || 0x3000 => true,
  0xFEFF => true,
  _ => charCode >= 0x2000 && charCode <= 0x200A,
};

/// Returns last index of the string that is not whitespace.
/// If string is empty or contains only whitespaces, returns -1
int lastNonWhitespaceIndex(String str, [int? startIndex]) {
  for (var i = startIndex ?? str.length - 1; i >= 0; i--) {
    final chCode = _charCodeAt(str, i);
    if (chCode != CharCode.space && chCode != CharCode.tab) {
      return i;
    }
  }
  return -1;
}

int compareIgnoreCase(String a, String b) => compareSubstringIgnoreCase(a, b);

/// Compares two parts, which must be inside of [a] and [b].
int compareSubstringIgnoreCase(
  String a,
  String b, {
  int aStart = 0,
  int? aEnd,
  int bStart = 0,
  int? bEnd,
}) {
  aEnd ??= a.length;
  bEnd ??= b.length;
  for (; aStart < aEnd && bStart < bEnd; aStart++, bStart++) {
    var codeA = a.codeUnitAt(aStart);
    var codeB = b.codeUnitAt(bStart);

    if (codeA == codeB) {
      // equal
      continue;
    }

    if (codeA >= 128 || codeB >= 128) {
      // not ASCII letters -> fallback to lower-casing strings
      return a
          .substring(aStart, aEnd)
          .toLowerCase()
          .compareTo(b.substring(bStart, bEnd).toLowerCase());
    }

    // mapper lower-case ascii letter onto upper-case varinats
    // [97-122] (lower ascii) --> [65-90] (upper ascii)
    if (isLowerAsciiLetter(codeA)) {
      codeA -= 32;
    }
    if (isLowerAsciiLetter(codeB)) {
      codeB -= 32;
    }

    // compare both code points
    final diff = codeA - codeB;
    if (diff == 0) {
      continue;
    }

    return diff;
  }

  return (aEnd - aStart).compareTo(bEnd - bStart);
}

bool isAsciiDigit(int code) =>
    code >= CharCode.digit0 && code <= CharCode.digit9;

bool isLowerAsciiLetter(int code) =>
    code >= CharCode.lowerA && code <= CharCode.lowerZ;

bool isUpperAsciiLetter(int code) =>
    code >= CharCode.upperA && code <= CharCode.upperZ;

bool equalsIgnoreCase(String a, String b) =>
    a.length == b.length && compareSubstringIgnoreCase(a, b) == 0;

bool equals(String? a, String? b, {bool ignoreCase = false}) =>
    a == b || (ignoreCase && a != null && b != null && equalsIgnoreCase(a, b));

bool startsWithIgnoreCase(String str, String candidate) {
  final len = candidate.length;
  return len <= str.length &&
      compareSubstringIgnoreCase(str, candidate, aEnd: len) == 0;
}

bool endsWithIgnoreCase(String str, String candidate) {
  final start = str.length - candidate.length;
  return start >= 0 &&
      compareSubstringIgnoreCase(str, candidate, aStart: start) == 0;
}

/// Returns the length of the common prefix of the two strings.
int commonPrefixLength(String a, String b) {
  final len = math.min(a.length, b.length);

  for (var i = 0; i < len; i++) {
    if (a.codeUnitAt(i) != b.codeUnitAt(i)) {
      return i;
    }
  }

  return len;
}

/// Returns the length of the common suffix of the two strings.
int commonSuffixLength(String a, String b) {
  final len = math.min(a.length, b.length);

  final aLastIndex = a.length - 1;
  final bLastIndex = b.length - 1;

  for (var i = 0; i < len; i++) {
    if (a.codeUnitAt(aLastIndex - i) != b.codeUnitAt(bLastIndex - i)) {
      return i;
    }
  }

  return len;
}

/// See http://en.wikipedia.org/wiki/Surrogate_pair
bool isHighSurrogate(int charCode) => 0xD800 <= charCode && charCode <= 0xDBFF;

/// See http://en.wikipedia.org/wiki/Surrogate_pair
bool isLowSurrogate(int charCode) => 0xDC00 <= charCode && charCode <= 0xDFFF;

/// See http://en.wikipedia.org/wiki/Surrogate_pair
int computeCodePoint(int highSurrogate, int lowSurrogate) =>
    ((highSurrogate - 0xD800) << 10) + (lowSurrogate - 0xDC00) + 0x10000;

/// get the code point that begins at offset [offset]
///
/// Returns [kNoCodePoint] where [str] has no character.
int getNextCodePoint(String str, int len, int offset) {
  final charCode = _charCodeAt(str, offset);
  if (isHighSurrogate(charCode) && offset + 1 < len) {
    final nextCharCode = str.codeUnitAt(offset + 1);
    if (isLowSurrogate(nextCharCode)) {
      return computeCodePoint(charCode, nextCharCode);
    }
  }
  return charCode;
}

/// Stands for the `NaN` that JavaScript's `charCodeAt` returns outside of a
/// string.
const int kNoCodePoint = -1;

int _charCodeAt(String str, int index) =>
    index >= 0 && index < str.length ? str.codeUnitAt(index) : kNoCodePoint;

/// As in JavaScript, cuts offsets outside of [str] and swaps reversed ones.
String _substring(String str, int start, int end) {
  final from = start.clamp(0, str.length);
  final to = end.clamp(0, str.length);
  return str.substring(math.min(from, to), math.max(from, to));
}

/// get the code point that ends right before offset [offset]
int _getPrevCodePoint(String str, int offset) {
  final charCode = _charCodeAt(str, offset - 1);
  if (isLowSurrogate(charCode) && offset > 1) {
    final prevCharCode = str.codeUnitAt(offset - 2);
    if (isHighSurrogate(prevCharCode)) {
      return computeCodePoint(prevCharCode, charCode);
    }
  }
  return charCode;
}

/// Walks over the code points of a string in both directions.
class CodePointIterator(final String _str, [var int offset = 0]) {
  int prevCodePoint() {
    final codePoint = _getPrevCodePoint(_str, offset);
    offset -= codePoint >= kUnicodeSupplementaryPlaneBegin ? 2 : 1;
    return codePoint;
  }

  int nextCodePoint() {
    final codePoint = getNextCodePoint(_str, _str.length, offset);
    offset += codePoint >= kUnicodeSupplementaryPlaneBegin ? 2 : 1;
    return codePoint;
  }

  bool get eol => offset >= _str.length;
}

/// Walks over what a reader sees as one character.
class GraphemeIterator(String str, [int offset = 0]) {
  final CodePointIterator _iterator = CodePointIterator(str, offset);

  int get offset => _iterator.offset;

  /// Moves behind the next grapheme and returns its length.
  int nextGraphemeLength() {
    final iterator = _iterator;
    final initialOffset = iterator.offset;

    var graphemeBreakType = getGraphemeBreakType(iterator.nextCodePoint());
    while (!iterator.eol) {
      final offset = iterator.offset;
      final nextGraphemeBreakType = getGraphemeBreakType(
        iterator.nextCodePoint(),
      );
      if (_breakBetweenGraphemeBreakType(
        graphemeBreakType,
        nextGraphemeBreakType,
      )) {
        // move iterator back
        iterator.offset = offset;
        break;
      }
      graphemeBreakType = nextGraphemeBreakType;
    }
    return iterator.offset - initialOffset;
  }

  /// Moves before the previous grapheme and returns its length.
  int prevGraphemeLength() {
    final iterator = _iterator;
    final initialOffset = iterator.offset;

    var graphemeBreakType = getGraphemeBreakType(iterator.prevCodePoint());
    while (iterator.offset > 0) {
      final offset = iterator.offset;
      final prevGraphemeBreakType = getGraphemeBreakType(
        iterator.prevCodePoint(),
      );
      if (_breakBetweenGraphemeBreakType(
        prevGraphemeBreakType,
        graphemeBreakType,
      )) {
        // move iterator back
        iterator.offset = offset;
        break;
      }
      graphemeBreakType = prevGraphemeBreakType;
    }
    return initialOffset - iterator.offset;
  }

  bool get eol => _iterator.eol;
}

int nextCharLength(String str, int initialOffset) =>
    GraphemeIterator(str, initialOffset).nextGraphemeLength();

int prevCharLength(String str, int initialOffset) =>
    GraphemeIterator(str, initialOffset).prevGraphemeLength();

/// The start and the end of the grapheme at [offset].
///
/// As upstream, the end of [str] counts as a character of length 1, which joins
/// a leading consonant of Hangul or a prepended character before it.
({int startOffset, int endOffset}) getCharContainingOffset(
  String str,
  int offset,
) {
  if (offset > 0 && isLowSurrogate(_charCodeAt(str, offset))) {
    offset--;
  }
  final endOffset = offset + nextCharLength(str, offset);
  final startOffset = endOffset - prevCharLength(str, endOffset);
  return (startOffset: startOffset, endOffset: endOffset);
}

// Generated using https://github.com/alexdima/unicode-utils/blob/main/rtl-test.js
final RegExp _containsRtl = RegExp(
  r'(?:[\u05BE\u05C0\u05C3\u05C6\u05D0-\u05F4\u0608\u060B\u060D\u061B-'
  r'\u064A\u066D-\u066F\u0671-\u06D5\u06E5\u06E6\u06EE\u06EF\u06FA-'
  r'\u0710\u0712-\u072F\u074D-\u07A5\u07B1-\u07EA\u07F4\u07F5\u07FA'
  r'\u07FE-\u0815\u081A\u0824\u0828\u0830-\u0858\u085E-\u088E\u08A0-'
  r'\u08C9\u200F\uFB1D\uFB1F-\uFB28\uFB2A-\uFD3D\uFD50-\uFDC7\uFDF0-'
  r'\uFDFC\uFE70-\uFEFC]|\uD802[\uDC00-\uDD1B\uDD20-\uDE00\uDE10-'
  r'\uDE35\uDE40-\uDEE4\uDEEB-\uDF35\uDF40-\uDFFF]|\uD803[\uDC00-'
  r'\uDD23\uDE80-\uDEA9\uDEAD-\uDF45\uDF51-\uDF81\uDF86-\uDFF6]|'
  r'\uD83A[\uDC00-\uDCCF\uDD00-\uDD43\uDD4B-\uDFFF]|\uD83B[\uDC00-'
  r'\uDEBB])',
);

/// Returns true if [str] contains any Unicode character that is classified as
/// "R" or "AL".
bool containsRtl(String str) {
  // V8 finds where a match can begin faster than a loop. The VM does not, and other
  // browsers were not measured.
  if (kIsDart2js) return _containsRtl.hasMatch(str);
  for (var i = 0; i < str.length; i++) {
    // Most texts have none of the code units with which a match can begin, and
    // need no expression.
    final unit = str.codeUnitAt(i);
    if (unit >= 0x5be &&
        (unit <= 0x8c9 ||
            unit == 0x200f ||
            unit >= 0xfb1d ||
            unit == 0xd802 ||
            unit == 0xd803 ||
            unit == 0xd83a ||
            unit == 0xd83b)) {
      return _containsRtl.hasMatch(str);
    }
  }
  return false;
}

/// Returns true if [str] contains only basic ASCII characters in the range
/// 32 - 126 (including 32 and 126) or \n, \r, \t
bool isBasicAscii(String str) {
  for (var i = 0; i < str.length; i++) {
    final unit = str.codeUnitAt(i);
    if (unit < 0x20 && unit != 0x0a && unit != 0x09 && unit != 0x0d ||
        unit > 0x7e) {
      return false;
    }
  }
  return true;
}

/// LINE SEPARATOR (LS) or PARAGRAPH SEPARATOR (PS)
final RegExp unusualLineTerminators = RegExp(r'[\u2028\u2029]');

/// Returns true if [str] contains unusual line terminators, like LS or PS
bool containsUnusualLineTerminators(String str) =>
    str.contains('\u2028') || str.contains('\u2029');

bool isFullWidthCharacter(int charCode) =>
    // Do a cheap trick to better support wrapping of wide characters, treat them as 2 columns
    // http://jrgraphix.net/research/unicode_blocks.php
    //          2E80 - 2EFF   CJK Radicals Supplement
    //          2F00 - 2FDF   Kangxi Radicals
    //          2FF0 - 2FFF   Ideographic Description Characters
    //          3000 - 303F   CJK Symbols and Punctuation
    //          3040 - 309F   Hiragana
    //          30A0 - 30FF   Katakana
    //          3100 - 312F   Bopomofo
    //          3130 - 318F   Hangul Compatibility Jamo
    //          3190 - 319F   Kanbun
    //          31A0 - 31BF   Bopomofo Extended
    //          31F0 - 31FF   Katakana Phonetic Extensions
    //          3200 - 32FF   Enclosed CJK Letters and Months
    //          3300 - 33FF   CJK Compatibility
    //          3400 - 4DBF   CJK Unified Ideographs Extension A
    //          4DC0 - 4DFF   Yijing Hexagram Symbols
    //          4E00 - 9FFF   CJK Unified Ideographs
    //          A000 - A48F   Yi Syllables
    //          A490 - A4CF   Yi Radicals
    //          AC00 - D7AF   Hangul Syllables
    // [IGNORE] D800 - DB7F   High Surrogates
    // [IGNORE] DB80 - DBFF   High Private Use Surrogates
    // [IGNORE] DC00 - DFFF   Low Surrogates
    // [IGNORE] E000 - F8FF   Private Use Area
    //          F900 - FAFF   CJK Compatibility Ideographs
    // [IGNORE] FB00 - FB4F   Alphabetic Presentation Forms
    // [IGNORE] FB50 - FDFF   Arabic Presentation Forms-A
    // [IGNORE] FE00 - FE0F   Variation Selectors
    // [IGNORE] FE20 - FE2F   Combining Half Marks
    // [IGNORE] FE30 - FE4F   CJK Compatibility Forms
    // [IGNORE] FE50 - FE6F   Small Form Variants
    // [IGNORE] FE70 - FEFF   Arabic Presentation Forms-B
    //          FF00 - FFEF   Halfwidth and Fullwidth Forms
    //               [https://en.wikipedia.org/wiki/Halfwidth_and_fullwidth_forms]
    //               of which FF01 - FF5E fullwidth ASCII of 21 to 7E
    //               and FFE0 - FFE6 fullwidth symbol variants
    // [IGNORE]    and FF65 - FFDC halfwidth of Katakana and Hangul
    // [IGNORE] FFF0 - FFFF   Specials
    (charCode >= 0x2E80 && charCode <= 0xD7AF) ||
    (charCode >= 0xF900 && charCode <= 0xFAFF) ||
    (charCode >= 0xFF01 && charCode <= 0xFF5E) ||
    (charCode >= 0xFFE0 && charCode <= 0xFFE6);

/// A fast function (therefore imprecise) to check if code points are emojis.
/// Generated using https://github.com/alexdima/unicode-utils/blob/main/emoji-test.js
bool isEmojiImprecise(int x) =>
    (x >= 0x1F1E6 && x <= 0x1F1FF) ||
    (x == 8986) ||
    (x == 8987) ||
    (x == 9200) ||
    (x == 9203) ||
    (x >= 9728 && x <= 10175) ||
    (x == 11088) ||
    (x == 11093) ||
    (x >= 127744 && x <= 128591) ||
    (x >= 128640 && x <= 128764) ||
    (x >= 128992 && x <= 129008) ||
    (x >= 129280 && x <= 129535) ||
    (x >= 129648 && x <= 129782);

// -- UTF-8 BOM

final String utf8BomCharacter = String.fromCharCode(CharCode.utf8Bom);

bool startsWithUtf8Bom(String str) =>
    str.isNotEmpty && str.codeUnitAt(0) == CharCode.utf8Bom;

bool containsUppercaseCharacter(
  String target, {
  bool ignoreEscapedChars = false,
}) {
  if (ignoreEscapedChars) {
    target = target.replaceAll(RegExp(r'\\.'), '');
  }

  return target.toLowerCase() != target;
}

/// Produces 'a'-'z', followed by 'A'-'Z'... followed by 'a'-'z', etc.
String singleLetterHash(int n) {
  const lettersCnt = CharCode.upperZ - CharCode.upperA + 1;

  // Keeps the sign, as in JavaScript.
  n = n.remainder(2 * lettersCnt);

  if (n < lettersCnt) {
    return String.fromCharCode(CharCode.lowerA + n);
  }

  return String.fromCharCode(CharCode.upperA + n - lettersCnt);
}

//#region Unicode Grapheme Break

bool _breakBetweenGraphemeBreakType(
  GraphemeBreakType breakTypeA,
  GraphemeBreakType breakTypeB,
) =>
    // http://www.unicode.org/reports/tr29/#Grapheme_Cluster_Boundary_Rules
    switch ((breakTypeA, breakTypeB)) {
      // !!! Let's make the common case a bit faster
      // see https://www.unicode.org/Public/13.0.0/ucd/auxiliary/GraphemeBreakTest-13.0.0d10.html#table
      (.other, _) => breakTypeB != .extend && breakTypeB != .spacingMark,

      // Do not break between a CR and LF. Otherwise, break before and after controls.
      // GB3                                        CR × LF
      // GB4                       (Control | CR | LF) ÷
      // GB5                                           ÷ (Control | CR | LF)
      (.cr, .lf) => false, // GB3
      (.control || .cr || .lf, _) => true, // GB4
      (_, .control || .cr || .lf) => true, // GB5
      // Do not break Hangul syllable sequences.
      // GB6                                         L × (L | V | LV | LVT)
      // GB7                                  (LV | V) × (V | T)
      // GB8                                 (LVT | T) × T
      (.l, .l || .v || .lv || .lvt) => false, // GB6
      (.lv || .v, .v || .t) => false, // GB7
      (.lvt || .t, .t) => false, // GB8
      // Do not break before extending characters or ZWJ.
      // GB9                                           × (Extend | ZWJ)
      (_, .extend || .zwj) => false, // GB9
      // The GB9a and GB9b rules only apply to extended grapheme clusters:
      // Do not break before SpacingMarks, or after Prepend characters.
      // GB9a                                          × SpacingMark
      // GB9b                                  Prepend ×
      (_, .spacingMark) => false, // GB9a
      (.prepend, _) => false, // GB9b
      // Do not break within emoji modifier sequences or emoji zwj sequences.
      // GB11    \p{Extended_Pictographic} Extend* ZWJ × \p{Extended_Pictographic}
      // Note: we are not implementing the rule entirely here to avoid introducing states
      (.zwj, .extendedPictographic) => false, // GB11
      // GB12                          sot (RI RI)* RI × RI
      // GB13                        [^RI] (RI RI)* RI × RI
      // Note: we are not implementing the rule entirely here to avoid introducing states
      (.regionalIndicator, .regionalIndicator) => false, // GB12 & GB13
      // GB999                                     Any ÷ Any
      _ => true,
    };

/// The order is that of the numbers in the data.
enum GraphemeBreakType {
  other,
  prepend,
  cr,
  lf,
  control,
  extend,
  regionalIndicator,
  spacingMark,
  l,
  v,
  t,
  lv,
  lvt,
  zwj,
  extendedPictographic,
}

final Uint32List _graphemeBreakData = Uint32List.fromList(
  (jsonDecode(kGraphemeBreakRawData) as List<Object?>).cast(),
);

GraphemeBreakType getGraphemeBreakType(int codePoint) {
  // !!! Let's make 7bit ASCII a bit faster: 0..31
  if (codePoint < 32) {
    return switch (codePoint) {
      CharCode.lineFeed => .lf,
      CharCode.carriageReturn => .cr,
      // Upstream's search stops at once at the root of the tree, because
      // every comparison with NaN is false. The cursor at the end of a line
      // depends on it: a Hangul L before it joins it.
      kNoCodePoint => GraphemeBreakType.values[_graphemeBreakData[5]],
      _ => .control,
    };
  }
  // !!! Let's make 7bit ASCII a bit faster: 32..126
  if (codePoint < 127) {
    return .other;
  }

  final data = _graphemeBreakData;
  final nodeCount = data.length ~/ 3;
  var nodeIndex = 1;
  while (nodeIndex <= nodeCount) {
    if (codePoint < data[3 * nodeIndex]) {
      // go left
      nodeIndex = 2 * nodeIndex;
    } else if (codePoint > data[3 * nodeIndex + 1]) {
      // go right
      nodeIndex = 2 * nodeIndex + 1;
    } else {
      // hit
      return GraphemeBreakType.values[data[3 * nodeIndex + 2]];
    }
  }

  return .other;
}

//#endregion

/// Computes the offset after performing a left delete on the given string,
/// while considering unicode grapheme/emoji rules.
int getLeftDeleteOffset(int offset, String str) {
  if (offset == 0) {
    return 0;
  }

  // Try to delete emoji part.
  if (_getOffsetBeforeLastEmojiComponent(offset, str) case final emojiOffset?) {
    return emojiOffset;
  }

  // Otherwise, just skip a single code point.
  final iterator = CodePointIterator(str, offset);
  iterator.prevCodePoint();
  return iterator.offset;
}

int? _getOffsetBeforeLastEmojiComponent(int initialOffset, String str) {
  // See https://www.unicode.org/reports/tr51/tr51-14.html#EBNF_and_Regex for the
  // structure of emojis.
  final iterator = CodePointIterator(str, initialOffset);
  var codePoint = iterator.prevCodePoint();

  // Skip modifiers
  while (_isEmojiModifier(codePoint) ||
      codePoint == _CodePoint.emojiVariantSelector ||
      codePoint == _CodePoint.enclosingKeyCap) {
    if (iterator.offset == 0) {
      // Cannot skip modifier, no preceding emoji base.
      return null;
    }
    codePoint = iterator.prevCodePoint();
  }

  // Expect base emoji
  if (!isEmojiImprecise(codePoint)) {
    // Unexpected code point, not a valid emoji.
    return null;
  }

  var resultOffset = iterator.offset;

  if (resultOffset > 0) {
    // Skip optional ZWJ code points that combine multiple emojis.
    // In theory, we should check if that ZWJ actually combines multiple emojis
    // to prevent deleting ZWJs in situations we didn't account for.
    final optionalZwjCodePoint = iterator.prevCodePoint();
    if (optionalZwjCodePoint == _CodePoint.zwj) {
      resultOffset = iterator.offset;
    }
  }

  return resultOffset;
}

bool _isEmojiModifier(int codePoint) =>
    0x1F3FB <= codePoint && codePoint <= 0x1F3FF;

abstract final class _CodePoint {
  static const int zwj = 0x200D;

  /// Variation Selector-16 (VS16)
  static const int emojiVariantSelector = 0xFE0F;

  /// Combining Enclosing Keycap
  static const int enclosingKeyCap = 0x20E3;

  static const int space = 0x0020;
}

const String kNoBreakWhitespace = '\xa0';

/// The characters that look like an ASCII character.
class AmbiguousCharacters._(final Map<int, int> _confusableDictionary) {
  static final Map<String, List<int>> _ambiguousCharacterData = {
    for (final MapEntry(:key, :value) in (jsonDecode(
      kAmbiguousCharacterRawData,
    ) as Map<String, Object?>).entries)
      key: (value! as List<Object?>).cast(),
  };

  // Upstream caches the last instance too.
  static (String, AmbiguousCharacters)? _last;

  /// Those that are unusual in every one of [locales]. Unknown locales are
  /// left out.
  factory forLocales(Iterable<String> locales) {
    final localesStr = locales.join(',');
    if (_last case (final key, final instance) when key == localesStr) {
      return instance;
    }
    final instance = AmbiguousCharacters._create(localesStr.split(','));
    _last = (localesStr, instance);
    return instance;
  }

  factory _create(List<String> locales) {
    Map<int, int> arrayToMap(List<int> arr) => {
      for (var i = 0; i < arr.length; i += 2) arr[i]: arr[i + 1],
    };

    final data = _ambiguousCharacterData;

    var filteredLocales = [
      for (final l in locales)
        if (!l.startsWith('_') && data.containsKey(l)) l,
    ];
    if (filteredLocales.isEmpty) {
      filteredLocales = ['_default'];
    }

    final languageSpecificMap = filteredLocales
        .map((locale) => arrayToMap(data[locale]!))
        .reduce(
          (map1, map2) => {
            for (final MapEntry(:key, :value) in map1.entries)
              if (map2.containsKey(key)) key: value,
          },
        );

    return AmbiguousCharacters._({
      ...arrayToMap(data['_common']!),
      ...languageSpecificMap,
    });
  }

  static final List<String> locales = [
    for (final k in _ambiguousCharacterData.keys)
      if (!k.startsWith('_')) k,
  ];

  bool isAmbiguous(int codePoint) =>
      _confusableDictionary.containsKey(codePoint);

  bool containsAmbiguousCharacter(String str) {
    for (var i = 0; i < str.length; i++) {
      if (isAmbiguous(getNextCodePoint(str, str.length, i))) {
        return true;
      }
    }
    return false;
  }

  /// Returns the non basic ASCII code point that the given code point can be
  /// confused, or null if such code point does note exist.
  int? getPrimaryConfusable(int codePoint) => _confusableDictionary[codePoint];

  Set<int> get confusableCodePoints => {..._confusableDictionary.keys};
}

/// The code points that are not visible, although they take part in a text.
final Set<int> invisibleCodePoints = UnmodifiableSetView(_invisibleCodePoints);

final Set<int> _invisibleCodePoints = {
  for (final codePoints in (jsonDecode(
    kInvisibleCharacterRawData,
  ) as Map<String, Object?>).values)
    ...(codePoints! as List<Object?>).cast<int>(),
};

bool isInvisibleCharacter(int codePoint) =>
    _invisibleCodePoints.contains(codePoint);

/// As upstream, a space counts here, but not in [isInvisibleCharacter].
bool containsInvisibleCharacter(String str) {
  for (var i = 0; i < str.length; i++) {
    final codePoint = getNextCodePoint(str, str.length, i);
    if (isInvisibleCharacter(codePoint) || codePoint == _CodePoint.space) {
      return true;
    }
  }
  return false;
}
