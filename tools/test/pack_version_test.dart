import 'package:code_studio_tools/pack_version.dart';
import 'package:test/test.dart';

void main() {
  test('each change makes another version', () {
    final versions = {
      for (final sources in const [
        {'a': 'x', 'b': 'y'},
        {'a': 'x', 'b': 'z'},
        {'a': 'y', 'b': 'x'},
        {'a': 'x', 'c': 'y'},
        {'a': 'xb', 'b': 'y'},
        {'a': 'x'},
      ])
        writePackVersion(sources),
    };
    expect(versions, hasLength(6));
  });

  test('neither the order nor the ends of lines count', () {
    expect(
      writePackVersion(const {'b': 'y', 'a': '1\r\n2'}),
      writePackVersion(const {'a': '1\n2', 'b': 'y'}),
    );
  });

  test('is a number of 32 bits', () {
    expect(
      writePackVersion(const {}),
      endsWith("const kPackVersion = '811c9dc5';\n"),
    );
  });
}
