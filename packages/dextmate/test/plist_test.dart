import 'package:dextmate/src/plist.dart';
import 'package:test/test.dart';

void main() {
  test('reads all kinds of values', () {
    expect(
      readPropertyList('''
\ufeff<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "x.dtd">
<!-- <dict> > -->
<plist version="1.0">
<dict>
  <key>text</key><string> a
b </string>
  <key>list</key><array><integer>-12</integer><!----><real>1.5</real><array/></array>
  <key>yes</key><true/>
  <key>no</key><false></false>
  <key>data</key><data>AAEC</data>
  <key>date</key><date>2020-01-02T03:04:05Z</date>
  <key/><string/>
  <key>empty</key><dict />
</dict>
</plist>
'''),
      {
        'text': ' a\nb ',
        'list': [-12, 1.5, <Object?>[]],
        'yes': true,
        'no': false,
        'data': 'AAEC',
        'date': '2020-01-02T03:04:05Z',
        '': '',
        'empty': <String, Object?>{},
      },
    );
    expect(readPropertyList('<string>a</string>'), 'a');
  });

  test('reads escapes', () {
    String read(String text) =>
        readPropertyList('<string>$text</string>')! as String;

    expect(read('&lt;&gt;&amp;&quot;&apos;'), '<>&"\'');
    expect(
      read('&#65;&#x3c;&#x3C;&#128512;&#x1f600;'),
      'A<<\u{1f600}\u{1f600}',
    );
    expect(read('&#x10ffff;'), '\u{10ffff}');
    // What came out of one is not read again.
    expect(read('&amp;lt; &#38;lt;'), '&lt; &lt;');
    expect(read('& &nbsp; &#; &;'), '& &nbsp; &#; &;');
  });

  test('says where one is wrong', () {
    for (final (text, offset, message) in [
      ('', 0, 'no value'),
      ('<plist></plist>', 15, 'no value'),
      ('a', 0, 'Expected <'),
      (' <dict>a</dict>', 7, 'Expected <'),
      ('<dict>', 6, 'not closed'),
      ('<dict', 1, 'no >'),
      ('<!-- a', 4, 'no -->'),
      ('<?xml', 1, 'no ?>'),
      ('<string>a', 8, 'no </'),
      ('<string>a</string', 11, 'no >'),
      ('</dict>', 0, '</dict> stands'),
      ('<array></dict>', 7, '</dict> stands'),
      ('<dict></array>', 6, '</array> stands'),
      ('<dict></string>', 6, '</string> stands'),
      ('<dict><key>a</key></dict>', 18, '</dict> stands'),
      ('<dict><string>a</string></dict>', 24, 'no <key>'),
      ('<dict><key>a</key><key>b</key></dict>', 30, '<key> stands'),
      ('<array><key>a</key></array>', 19, '<key> stands'),
      ('<key>a</key>', 12, '<key> stands'),
      ('<integer>a</integer>', 20, 'no number'),
      ('<real/>', 7, 'no number'),
      ('<real>NaN</real>', 16, 'no number'),
      ('<array><set/></array>', 7, 'no <set>'),
      ('<string>&#x110000;</string>', 27, '&#x110000; is no'),
      ('<string>&#99999999999999999999;</string>', 40, 'is no character'),
    ]) {
      expect(
        () => readPropertyList(text),
        throwsA(
          isFormatException
              .having((error) => error.message, 'message', contains(message))
              .having((error) => error.offset, 'offset', offset),
        ),
        reason: text,
      );
    }
  });

  test('takes a value that another tag closes', () {
    expect(readPropertyList('<string>a</key>'), 'a');
    expect(readPropertyList('<plist><array><dict></dict2></arrays></plists>'), [
      <String, Object?>{},
    ]);
  });

  test('reads a number up to what does not belong to it', () {
    final values = {
      '1.9': 1,
      ' +12a': 12,
      '0x10': 0,
      '007': 7,
      '100000000000000000000': 1e20,
    };
    for (final MapEntry(key: text, :value) in values.entries) {
      expect(readPropertyList('<integer>$text</integer>'), value);
    }
    final reals = {'1.5f': 1.5, '\n.5': .5, '2.': 2, '-1e2e': -100, '1e': 1};
    for (final MapEntry(key: text, :value) in reals.entries) {
      expect(readPropertyList('<real>$text</real>'), value);
    }
  });

  test('does not overflow the stack', () {
    var value = readPropertyList('${'<array>' * 100000}${'</array>' * 100000}');
    var depth = 0;
    while (value is List<Object?> && value.isNotEmpty) {
      value = value.single;
      depth++;
    }
    expect(depth, 99999);
  });
}
