import 'dart:io';

import 'package:code_studio_tools/shared_overrides.dart';
import 'package:test/test.dart';

void main() {
  /// What is found in each of [sources], as `target -> override (parameter)`.
  /// All are read at once, as the start of the analyzer takes most of the time.
  Future<List<List<String>>> find(List<String> sources) async {
    final directory = Directory.systemTemp.createTempSync('overrides');
    addTearDown(() => directory.deleteSync(recursive: true));
    for (final (i, source) in sources.indexed) {
      File('${directory.path}/$i.dart').writeAsStringSync(source);
    }
    // The analyzer wants the path without links.
    final found = await findSharedOverrides([
      directory.resolveSymbolicLinksSync(),
    ]);
    String short(String name) => name.split('#').last;
    return [
      for (var i = 0; i < sources.length; i++)
        [
          for (final (:place, :target, :override, :parameter, :classes)
              in found)
            if (place.contains('/$i.dart:'))
              '${short(target)} -> ${short(override)} ($parameter) '
                  '${classes.map(short).join(' ')}',
        ],
    ];
  }

  /// [call] is in the base, [type] is that of its parameter.
  String classes({
    String call = 'execute(x)',
    String type = 'T',
    String narrow = 'int',
    String parameter = '',
    String more = 'class C extends Shared {}',
  }) =>
      '''
abstract class Base<T> {
  Base<T> get _self => this;
  void go($type x) => $call;
  void execute($parameter $type x) {}
}
abstract class Shared extends Base<int> {
  @override
  void execute($parameter $narrow x) {}
}
class A extends Shared {}
$more
''';

  test('finds an override that two classes share', () async {
    final found = await find([
      classes(),
      classes(call: 'this.execute(x)'),
      classes(call: 'this..execute(x)'),
      classes(call: '[1].forEach((_) => execute(x))'),
      classes(type: 'List<T>', narrow: 'List<int>'),
      classes(
        type: 'void Function(void Function(T))',
        narrow: 'void Function(void Function(int))',
      ),
    ]);
    expect(found, hasLength(6));
    expect(found, everyElement(['Base.execute -> Shared.execute (0) A C']));
  });

  test('takes for right what the VM does not mix up', () async {
    final found = await find([
      // Through a getter.
      classes(call: '_self.execute(x)'),
      // One class alone shares nothing.
      classes(more: ''),
      classes(more: 'abstract class C extends Shared {}'),
      classes(
        more: 'class C extends Shared { @override void execute(int x) {} }',
      ),
      // The type is checked for another reason, or not at all.
      classes(type: 'num', parameter: 'covariant'),
      classes(type: 'void Function(T)', narrow: 'void Function(int)'),
      // Neither of the two that share it can be `this` at the call.
      '''
abstract class Base<T> {
  void execute(T x) {}
}
class Other extends Base<int> {
  void go(int x) => execute(x);
}
abstract class Shared extends Base<int> {
  @override
  void execute(int x) {}
}
class A extends Shared {}
class C extends Shared {}
''',
    ]);
    expect(found, hasLength(7));
    expect(found, everyElement(isEmpty));
  });

  test('knows named parameters, operators, enums and mixins', () async {
    expect(
      await find([
        '''
abstract class Base<T> {
  void go(T x) => execute(x: x);
  void copy(T x) { this[0] = x; this + x; }
  void execute({T? x, int? y}) {}
  void operator []=(int i, T x) {}
  void operator +(T x) {}
}
mixin Shared on Base<int> {
  @override
  void execute({int? y, int? x}) {}
  @override
  void operator []=(int i, int x) {}
  @override
  void operator +(int x) {}
}
abstract class Both extends Base<int> with Shared {}
class A extends Both {}
class C extends Both {}
''',
        '''
mixin Base<T> {
  void go(T x) => execute(x);
  void execute(T x) {}
}
mixin Shared on Base<int> {
  @override
  void execute(int x) {}
}
enum A with Base<int>, Shared { a }
enum C with Base<int>, Shared { c }
''',
      ]),
      [
        [
          'Base.execute -> Shared.execute (x) A C',
          'Base.[]= -> Shared.[]= (1) A C',
          'Base.+ -> Shared.+ (0) A C',
        ],
        ['Base.execute -> Shared.execute (0) A C'],
      ],
    );
  });
}
