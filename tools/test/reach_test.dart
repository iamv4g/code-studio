import 'package:code_studio_tools/reach.dart';
import 'package:test/test.dart';

void main() {
  const source = '''
import 'dart:math';

const limit = 1 + 2;

int twice(int a) => a * 2;

void log(String text) => print(text);

Never fail() => throw StateError('no');

class Counter {
  Counter(int start, {this.step = 3}) : count = start + 4 {
    count += 5;
  }

  factory Counter.empty() => Counter(6);

  int count;
  final int step;

  set value(int it) => count = it + 7;

  int next() {
    int add(int it) => it + 8;
    return count = add(count);
  }

  int get peek;
}
''';

  test('each body sets its mark when it is called', () {
    final marker = FunctionMarker();
    final marked = marker.mark('a.dart', source);
    for (final (number, start) in [
      'int twice(int a) { MARK return ( a * 2); }',
      'void log(String text) { MARK ( print(text)); }',
      "Never fail() { MARK ( throw StateError('no')); }",
      ': count = start + 4 { MARK\n',
      'factory Counter.empty() { MARK return ( Counter(6)); }',
      'set value(int it) { MARK ( count = it + 7); }',
      'int next() { MARK\n    int add(int it) => it + 8;',
    ].indexed) {
      expect(
        marked,
        contains(start.replaceFirst('MARK', '\$marks.marks[$number] = 1;')),
      );
    }
    expect(marker.bodies, hasLength(7));
    expect(marked, contains('\nconst limit = 1 + 2;\n'));
  });

  test('the numbers go on in the next file', () {
    final marker = FunctionMarker()..mark('a.dart', 'int f() => 1;');
    expect(marker.mark('b.dart', 'int g() => 2;'), contains('marks[1] = 1;'));
    expect(marker.mark('c.dart', 'const a = 1;'), 'const a = 1;');
  });

  test('a fault is for the scenarios that call its function', () {
    final marker = FunctionMarker()
      ..mark('b.dart', 'int f() => 1;')
      ..mark('a.dart', source);
    // Number 1 is twice, number 7 is next.
    final reach = Reach(marker.bodies, 'one\t0 1\ntwo\t1 7\nthree\t\n');
    Set<String>? scenariosAt(String text) =>
        reach.scenariosFor('a.dart', source.indexOf(text));

    expect(scenariosAt('a * 2'), {'one', 'two'});
    expect(scenariosAt('it + 8'), {'two'});
    expect(scenariosAt("StateError('no')"), isEmpty);
    // Nobody marks when these are used, so that any scenario can notice them.
    expect(scenariosAt('1 + 2'), isNull);
    expect(scenariosAt('step = 3'), isNull);
    expect(scenariosAt('start + 4'), isNull);
    expect(reach.scenariosFor('c.dart', 0), isNull);
  });
}
