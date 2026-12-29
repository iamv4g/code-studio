import 'package:test/test.dart';
import 'package:tonaco/src/regex/char_set.dart';
import 'package:tonaco/src/regex/unicode.dart';
import 'package:tonaco/src/regex/unicode_data.dart';

/// How many code points and ranges a set has, and a sum of all of them.
(int, int, int) _digest(CharSet set) {
  var count = 0;
  var ranges = 0;
  var sum = 0;
  for (final (first, last) in set.ranges) {
    count += last - first + 1;
    ranges++;
    sum = (sum * 31 + first * 7 + last) % 1000000007;
  }
  return (count, ranges, sum);
}

void main() {
  test('the version is that of VS Code', () => expect(kUnicodeVersion, 14));

  // The numbers are those of the tables of Oniguruma, which
  // `tools/unicode_tables.dart` reads.
  const digests = {
    'alpha': (133396, 722, 544364524),
    'lower': (2471, 668, 864826140),
    'upper': (1951, 651, 23137250),
    'alnum': (134056, 760, 76105072),
    'blank': (18, 8, 328479063),
    'space': (25, 10, 591931227),
    'xdigit': (22, 3, 394729),
    'word': (135200, 758, 27692649),
    'graph': (282146, 703, 223607507),
    'print': (282163, 700, 76046956),
    'ascii': (128, 1, 127),
    'any': (1114112, 1, 1114111),
    'assigned': (284278, 698, 671684457),
    'l': (131756, 648, 412308989),
    'lc': (4089, 142, 121753110),
    'm': (2408, 299, 867128977),
    'n': (1791, 134, 38912323),
    's': (7741, 234, 723491104),
    'z': (19, 8, 25683514),
    'c': (969578, 701, 79972443),
    'lu': (1831, 646, 952685045),
    'll': (2227, 657, 656427968),
    'lt': (31, 10, 369878754),
    'lm': (334, 69, 215507539),
    'lo': (127333, 501, 648920235),
    'mn': (1950, 336, 817330699),
    'mc': (445, 177, 636086385),
    'me': (13, 5, 269902438),
    'nd': (660, 62, 560574314),
    'nl': (236, 12, 392961288),
    'no': (895, 71, 902731070),
    'pc': (10, 6, 237772469),
    'pd': (26, 19, 914715105),
    'ps': (79, 79, 993906772),
    'pe': (77, 76, 409181226),
    'pi': (12, 11, 369673792),
    'pf': (10, 10, 879706715),
    'po': (605, 185, 775416514),
    'sm': (948, 64, 745745873),
    'sc': (63, 21, 210909373),
    'sk': (125, 31, 512383416),
    'so': (6605, 186, 480983786),
    'zs': (17, 7, 420276938),
    'zl': (1, 1, 65856),
    'zp': (1, 1, 65864),
    'cc': (65, 2, 2009),
    'cf': (163, 21, 676237932),
    'cs': (2048, 1, 444415),
    'co': (137468, 3, 701289695),
    'cn': (829834, 698, 393397386),
  };

  test('all properties', () {
    expect({
      for (final name in digests.keys) name: _digest(Unicode.property(name)!),
    }, digests);
  });

  test('names do not depend on case, spaces and dashes', () {
    final set = Unicode.property('Lu')!;
    for (final name in ['lu', 'LU', 'Uppercase_Letter', 'uppercase letter']) {
      expect(Unicode.property(name), same(set), reason: name);
    }
    expect(Unicode.property('UPPER-CASE'), Unicode.property('Upper'));
    expect(Unicode.property('nothing'), isNull);
    expect(Unicode.property(''), isNull);
  });

  test('scripts and emoji', () {
    expect(Unicode.property('Greek')!.contains(0x3b1), isTrue);
    expect(Unicode.property('Greek')!.contains(0x61), isFalse);
    // The one behind it is none yet.
    expect(Unicode.property('Greek')!.contains(0x1ffe), isTrue);
    expect(Unicode.property('Han')!.contains(0x65e5), isTrue);
    expect(Unicode.property('Emoji_Presentation')!.contains(0x1f600), isTrue);
    expect(Unicode.property('Emoji_Presentation')!.contains(0x61), isFalse);
  });

  test('the sets that escapes stand for', () {
    expect(Unicode.word.contains(0x5f), isTrue);
    expect(Unicode.word.contains(0x2d), isFalse);
    expect(Unicode.digit.contains(0x0663), isTrue);
    expect(Unicode.space.contains(0x3000), isTrue);
    expect('${Unicode.hexDigit}', '30-39 41-46 61-66');
  });
}
