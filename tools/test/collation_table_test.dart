import 'package:code_studio_tools/collation_table.dart';
import 'package:test/test.dart';

const _characters = '''
0061;LATIN SMALL LETTER A;Ll;0;L;;;;;N;;;;;
0062;LATIN SMALL LETTER B;Ll;0;L;;;;;N;;;;;
0063;LATIN SMALL LETTER C;Ll;0;L;;;;;N;;;;;
''';

const _single = '''
@version 16.0.0
0061 ; [.2000.0020.0002]
0062 ; [.2001.0020.0002]
0063 ; [.2002.0020.0002]
''';

String _write(String together) =>
    writeCollationTable(keys: '$_single$together', characters: _characters);

void main() {
  const three = '0061 0062 0063 ; [.2003.0020.0002]\n';

  test('what counts together is there with each of its beginnings', () {
    expect(
      _write('0061 0062 ; [.2004.0020.0002]\n$three'),
      contains('kContractions'),
    );
    expect(() => _write(three), throwsStateError);
  });

  test('a pair that only changes places is no beginning', () {
    // It goes to the vowels before their consonants, not to what counts together.
    const swapped = '0061 0062 ; [.2001.0020.0002][.2000.0020.0002]\n';
    expect(_write(swapped), contains('kContractions'));
    expect(() => _write('$swapped$three'), throwsStateError);
  });

  test('writes where the characters of Unicode begin and end', () {
    final written = writeAssignedCharacters(
      keys: _single,
      characters:
          '$_characters'
          '0065;LATIN SMALL LETTER E;Ll;0;L;;;;;N;;;;;\n'
          '0070;<Large Block, First>;Lo;0;L;;;;;N;;;;;\n'
          '00B0;<Large Block, Last>;Lo;0;L;;;;;N;;;;;\n',
    );
    expect(written, contains('Unicode 16.0.0.'));
    // The steps from one end to the next: 97, 3, 1, 1, 10 and 65. From 60 on a
    // number takes two characters.
    expect(written, contains(r"r'n)+))2i('"));
  });
}
