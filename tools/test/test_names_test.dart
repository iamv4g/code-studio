import 'package:code_studio_tools/test_names.dart';
import 'package:test/test.dart';

void main() {
  test('separates literal, skipped and computed names', () {
    final names = readTestNames(r'''
suite('ignored', () => {
	test('simple', () => {});
	test("double 'quoted'", () => {});
	test('it\'s escaped', () => {});
	test(`plain template`, () => {});
	test(
		'on its own line', () => {});
	test.skip('later', () => {});
	test(`computed ${name}`, () => {});
	test('joined ' + name, () => {});
	test(name, () => {});
	latest('not a test', () => {});
});
''');
    expect(names.active, [
      'simple',
      "double 'quoted'",
      "it's escaped",
      'plain template',
      'on its own line',
    ]);
    expect(names.skipped, ['later']);
    expect(names.dynamicCount, 3);
  });

  test('reads the tests of widgets', () {
    final names = readTestNames('''
  testWidgets('one', (tester) async {});
  testWidgets(
    'two',
    (tester) async {},
  );
  testWithEditor('three', () {});
''');
    expect(names.active, ['one', 'two']);
  });

  test('reads Dart raw strings', () {
    expect(readTestNames(r"  test(r'a\b $c', () {});").active, [r'a\b $c']);
  });
}
