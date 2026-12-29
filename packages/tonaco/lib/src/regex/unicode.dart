import 'char_set.dart';
import 'unicode_data.dart';

/// The general categories, in the order of the letters in [kCategoryRuns].
const _kCategories = [
  ...['lu', 'll', 'lt', 'lm', 'lo', 'mn', 'mc', 'me', 'nd', 'nl', 'no'],
  ...['pc', 'pd', 'ps', 'pe', 'pi', 'pf', 'po', 'sm', 'sc', 'sk', 'so'],
  ...['zs', 'zl', 'zp', 'cc', 'cf', 'cs', 'co', 'cn'],
];

const _kLongNames = {
  'uppercaseletter': 'lu',
  'lowercaseletter': 'll',
  'titlecaseletter': 'lt',
  'modifierletter': 'lm',
  'otherletter': 'lo',
  'nonspacingmark': 'mn',
  'spacingmark': 'mc',
  'enclosingmark': 'me',
  'decimalnumber': 'nd',
  'digit': 'nd',
  'letternumber': 'nl',
  'othernumber': 'no',
  'connectorpunctuation': 'pc',
  'dashpunctuation': 'pd',
  'openpunctuation': 'ps',
  'closepunctuation': 'pe',
  'initialpunctuation': 'pi',
  'finalpunctuation': 'pf',
  'otherpunctuation': 'po',
  'mathsymbol': 'sm',
  'currencysymbol': 'sc',
  'modifiersymbol': 'sk',
  'othersymbol': 'so',
  'spaceseparator': 'zs',
  'lineseparator': 'zl',
  'paragraphseparator': 'zp',
  'control': 'cc',
  'cntrl': 'cc',
  'format': 'cf',
  'surrogate': 'cs',
  'privateuse': 'co',
  'unassigned': 'cn',
  'letter': 'l',
  'casedletter': 'lc',
  'mark': 'm',
  'combiningmark': 'm',
  'number': 'n',
  'punctuation': 'p',
  'punct': 'p',
  'symbol': 's',
  'separator': 'z',
  'other': 'c',
  'alphabetic': 'alpha',
  'lowercase': 'lower',
  'uppercase': 'upper',
  'whitespace': 'space',
};

/// What Unicode says about code points, in the version that VS Code has.
///
/// Every set is made when it is first asked for: most grammars need few.
abstract final class Unicode {
  static final _sets = <String, CharSet?>{};

  static final CharSet word = property('word')!;
  static final CharSet digit = property('nd')!;
  static final CharSet space = property('space')!;
  static final CharSet hexDigit = property('xdigit')!;

  /// The code points with the property [name], in which case, spaces, `-` and
  /// `_` do not matter. Null if there is no such property.
  static CharSet? property(String name) {
    final key = keyOf(name);
    final shortName = _kLongNames[key] ?? key;
    return _sets[shortName] ??= _make(shortName);
  }

  /// [name] without what does not matter in it: the case of the letters of ASCII,
  /// spaces, `-` and `_`.
  static String keyOf(String name) => name
      .replaceAll(RegExp('[ _-]'), '')
      .replaceAllMapped(RegExp('[A-Z]'), (match) => match[0]!.toLowerCase());

  static CharSet? _make(String name) => switch (name) {
    'any' => CharSet.any,
    'assigned' => ~_category('cn'),
    'ascii' => CharSet.range(0, 0x7f),
    'alpha' => _categoriesOf('l') | _category('nl') | _others(kOtherAlphabetic),
    'lower' => _category('ll') | _others(kOtherLowercase),
    'upper' => _category('lu') | _others(kOtherUppercase),
    'alnum' => property('alpha')! | _category('nd'),
    'blank' => _category('zs') | CharSet.single(0x09),
    'space' => _categoriesOf('z') | CharSet([(0x09, 0x0d), (0x85, 0x85)]),
    'xdigit' => CharSet([(0x30, 0x39), (0x41, 0x46), (0x61, 0x66)]),
    'word' =>
      property('alpha')! |
          _categoriesOf('m') |
          _category('nd') |
          _category('pc'),
    'graph' =>
      ~(property('space')! |
          _category('cc') |
          _category('cs') |
          _category('cn')),
    'print' => property('graph')! | _category('zs'),
    'lc' => _category('lu') | _category('ll') | _category('lt'),
    'l' || 'm' || 'n' || 'p' || 's' || 'z' || 'c' => _categoriesOf(name),
    _ when _kCategories.contains(name) => _category(name),
    _ => _fromSdk(name),
  };

  static final List<List<(int, int)>> _byCategory = _readCategories();

  static CharSet _category(String name) =>
      CharSet(_byCategory[_kCategories.indexOf(name)]);

  /// All categories that begin with [letter].
  static CharSet _categoriesOf(String letter) => CharSet([
    for (final (index, name) in _kCategories.indexed)
      if (name.startsWith(letter)) ..._byCategory[index],
  ]);

  static List<List<(int, int)>> _readCategories() {
    final result = List.generate(_kCategories.length, (_) => <(int, int)>[]);
    var next = 0;
    for (var i = 0; i < kCategoryRuns.length;) {
      final letter = kCategoryRuns.codeUnitAt(i++);
      var count = 0;
      while (i < kCategoryRuns.length) {
        final digit = kCategoryRuns.codeUnitAt(i) - 0x30;
        if (digit < 0 || digit > 9) break;
        count = count * 10 + digit;
        i++;
      }
      if (count == 0) count = 1;
      final category = letter >= 0x61 ? letter - 0x61 : letter - 0x41 + 26;
      result[category].add((next, next + count - 1));
      next += count;
    }
    return result;
  }

  static CharSet _others(String gaps) {
    final numbers = gaps.split(' ');
    final ranges = <(int, int)>[];
    var next = 0;
    for (var i = 0; i < numbers.length; i += 2) {
      final first = next + int.parse(numbers[i]);
      next = first + int.parse(numbers[i + 1]);
      ranges.add((first, next - 1));
    }
    return CharSet(ranges);
  }

  /// A script such as `Greek` or one of the properties of emoji, from the SDK: no
  /// grammar of VS Code names one, so there is no table for them here.
  static CharSet? _fromSdk(String name) {
    final sdkName = switch (_emojiNames[name]) {
      final emoji? => emoji,
      null => switch (_scriptNames[name]) {
        final script? => 'Script=$script',
        null => null,
      },
    };
    if (sdkName == null) return null;
    final expression = RegExp('\\p{$sdkName}', unicode: true);
    return CharSet([
      for (final (first, last) in (~_category('cn')).ranges)
        for (var c = first; c <= last; c++)
          if (expression.hasMatch(String.fromCharCode(c))) (c, c),
    ]);
  }

  static const _emojiNames = {
    'emoji': 'Emoji',
    'emojicomponent': 'Emoji_Component',
    'emojimodifier': 'Emoji_Modifier',
    'emojimodifierbase': 'Emoji_Modifier_Base',
    'emojipresentation': 'Emoji_Presentation',
    'extendedpictographic': 'Extended_Pictographic',
  };

  static const _scriptNames = {
    'arabic': 'Arabic',
    'armenian': 'Armenian',
    'bengali': 'Bengali',
    'bopomofo': 'Bopomofo',
    'common': 'Common',
    'cyrillic': 'Cyrillic',
    'devanagari': 'Devanagari',
    'ethiopic': 'Ethiopic',
    'georgian': 'Georgian',
    'greek': 'Greek',
    'gujarati': 'Gujarati',
    'gurmukhi': 'Gurmukhi',
    'han': 'Han',
    'hangul': 'Hangul',
    'hebrew': 'Hebrew',
    'hiragana': 'Hiragana',
    'inherited': 'Inherited',
    'kannada': 'Kannada',
    'katakana': 'Katakana',
    'khmer': 'Khmer',
    'lao': 'Lao',
    'latin': 'Latin',
    'malayalam': 'Malayalam',
    'mongolian': 'Mongolian',
    'myanmar': 'Myanmar',
    'oriya': 'Oriya',
    'sinhala': 'Sinhala',
    'tamil': 'Tamil',
    'telugu': 'Telugu',
    'thaana': 'Thaana',
    'thai': 'Thai',
    'tibetan': 'Tibetan',
  };
}
