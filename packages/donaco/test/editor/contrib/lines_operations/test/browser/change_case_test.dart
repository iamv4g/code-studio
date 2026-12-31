import 'package:donaco/src/editor/contrib/lines_operations/browser/change_case.dart';
import 'package:test/test.dart';

/// The commands are tested in lines_operations_test.dart, and the scenario
/// `changeCase` compares each function with upstream.
void main() {
  test('a line can end with a carriage return alone', () {
    expect(toCamelCase('a\rB_c D'), 'a\rBC D');
    expect(toPascalCase('AB\rc'), 'Ab\rc');
  });

  test('letters of two units', () {
    // Pascal case looks at the first unit of a word, as upstream.
    expect(toPascalCase('\u{118a0}Σ'), '\u{118a0}σ');
    expect(toTitleCase('\u{10428}\u{10428} 𠀀a'), '\u{10400}\u{10428} 𠀀a');
    expect(toSnakeCase('\u{10428}\u{10400}'), '\u{10428}_\u{10428}');
    expect(toKebabCase('foo__bar 😀_😀'), 'foo--bar 😀-😀');
  });
}
