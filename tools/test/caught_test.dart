import 'dart:io';

import 'package:code_studio_tools/caught.dart';
import 'package:code_studio_tools/mutants.dart';
import 'package:test/test.dart';

void main() {
  group('codeOf', () {
    const source = '''
class A {
  int first(int a) {
    return a + 1;
  }

  int second(int a) => a - 1;
}

enum E {
  one(1);

  const E(int value);
}
''';
    Map<String, String> codes(String source) => {
      for (final mutant in createMutants(source))
        mutant.id: codeOf(mutant, source),
    };
    final before = codes(source);

    /// The members of the faults whose code is another one in [changed].
    Set<String> again(String changed) => {
      for (final MapEntry(key: id, value: code) in codes(changed).entries)
        if (before[id] != code) id.split(':').first,
    };

    test('tells the faults of a file apart', () {
      expect(before, hasLength(greaterThan(4)));
      expect(before.values.toSet(), hasLength(before.length));
    });

    test('changes with the member, or with the file for one in no member', () {
      expect(again(source), isEmpty);
      final first = source.replaceFirst('return a', '/* */ return a');
      expect(again(first), {'first', '?'});
      expect(again(source.replaceFirst('- 1;', '- 1; //')), {'second', '?'});
      expect(again(source.replaceFirst('A {', 'A { //')), {'?'});
    });

    test('stays when the member only moves', () {
      expect(again('\n\n$source'), {'?'});
    });
  });

  group('Catchers', () {
    final a = Catchers.scenario('a');
    final b = Catchers.scenario('b');
    const test1 = 'test/a_test.dart';
    final earlier = Catchers({
      Catchers.environment: '1',
      a: '2',
      b: '3',
      test1: '4',
    });
    bool same(Map<String, String> now, String name) =>
        Catchers(now).hasSame(name, earlier: earlier);

    test('are the same only with the same state in the same environment', () {
      final now = {Catchers.environment: '1', a: '2', b: 'x', test1: '4'};
      expect(same(now, a), isTrue);
      expect(same(now, test1), isTrue);
      expect(same(now, b), isFalse);
      expect(same({...now, Catchers.environment: 'x'}, a), isFalse);
      expect(same({a: '2'}, a), isFalse);
    });

    test('are not the same when they are missing on one side or both', () {
      final now = {Catchers.environment: '1', Catchers.scenario('c'): '5'};
      expect(same(now, a), isFalse);
      expect(same(now, Catchers.scenario('c')), isFalse);
      expect(same(now, Catchers.scenario('d')), isFalse);
    });

    test('"any scenario" needs all scenarios of the earlier round', () {
      final now = {Catchers.environment: '1', a: '2', b: '3'};
      expect(same(now, Catchers.anyScenario), isTrue);
      expect(
        same({...now, Catchers.scenario('new'): '9'}, Catchers.anyScenario),
        isTrue,
      );
      expect(same({...now, b: 'x'}, Catchers.anyScenario), isFalse);
      expect(same({...now}..remove(b), Catchers.anyScenario), isFalse);
      expect(
        Catchers(now).hasSame(
          Catchers.anyScenario,
          earlier: Catchers({Catchers.environment: '1'}),
        ),
        isFalse,
      );
    });

    test('the compiler needs only the same environment', () {
      const name = Catchers.compiler;
      expect(same({Catchers.environment: '1'}, name), isTrue);
      expect(same({Catchers.environment: 'x', a: '2'}, name), isFalse);
      // As without a record of an earlier round.
      final now = Catchers({Catchers.environment: '1'});
      expect(now.hasSame(name, earlier: Catchers(const {})), isFalse);
    });

    test('tells a test from the others', () {
      expect(Catchers.isTest(Catchers.test(test1)), isTrue);
      expect(Catchers.isTest(a), isFalse);
      expect(Catchers.isTest(Catchers.anyScenario), isFalse);
      expect(Catchers.isTest(Catchers.compiler), isFalse);
    });

    test('are read as they were written', () {
      final read = Catchers.parse('$earlier');
      for (final name in [a, b, test1, Catchers.anyScenario]) {
        expect(read.hasSame(name, earlier: earlier), isTrue, reason: name);
      }
      expect('$read', '$earlier');
      expect(Catchers.parse('').hasSame(a, earlier: earlier), isFalse);
    });
  });

  test('CaughtFault is read as it was written, without a line cut short', () {
    const fault = CaughtFault(
      file: 'a.dart',
      id: 'f: 1 => 2 #1',
      code: 'c',
      by: 'b',
      round: '7',
    );
    expect('${CaughtFault.parse('$fault\na.dart\tf: 1').single}', '$fault');
  });

  group('readCaughtBefore', () {
    late Directory directory;
    setUp(() => directory = Directory.systemTemp.createTempSync('record'));
    tearDown(() => directory.deleteSync(recursive: true));
    File file(String name) => File('${directory.path}/$name');

    test('has the faults of all files and the state of the catchers', () {
      file(statesFile).writeAsStringSync('environment\t1\nscenario a\t2\n');
      file('caught-1.tsv')
          .writeAsStringSync('a.dart\tf #1\tc\tscenario a\t7\n');
      file('caught-2.tsv')
          .writeAsStringSync('b.dart\tf #1\tc\tscenario a\t8\n');
      final (:faults, :catchers) = readCaughtBefore(directory);
      expect(faults.keys, {('a.dart', 'f #1'), ('b.dart', 'f #1')});
      expect(faults[('b.dart', 'f #1')]!.round, '8');
      expect(catchers.hasSame('scenario a', earlier: catchers), isTrue);
    });

    test('is empty without a directory, without states or if unreadable', () {
      expect(readCaughtBefore(Directory('')).faults, isEmpty);
      expect(readCaughtBefore(Directory('no/such')).faults, isEmpty);
      file('caught-1.tsv').writeAsStringSync('a.dart\tf #1\tc\tb\t7\n');
      expect(readCaughtBefore(directory).faults, isEmpty);
      file(statesFile).writeAsStringSync('environment\t1\n');
      expect(readCaughtBefore(directory).faults, hasLength(1));
      // No UTF-8.
      file('caught-2.tsv').writeAsBytesSync([0xc3, 0x28]);
      expect(readCaughtBefore(directory).faults, isEmpty);
    });
  });

  group('readCatchers', () {
    late Directory root;
    late Map<String, String> files;
    setUp(() {
      root = Directory.systemTemp.createTempSync('caught');
      files = {
        'pubspec.lock': 'packages',
        'parity/lib/scenario.dart': '// scenario',
        'parity/lib/helper.dart': "import 'scenario.dart';",
        'parity/lib/scenarios/one.dart':
            "import '../helper.dart';\nString get name => 'one';",
        'parity/lib/scenarios/two.dart':
            "import 'package:donaco/donaco.dart';\nString get name =>\n 'two';",
        'packages/donaco/lib/donaco.dart': '// port',
        'packages/donaco/test/a_test.dart': "import 'utils/a.dart';",
        'packages/donaco/test/utils/a.dart': "export '../b.dart';",
        'packages/donaco/test/b.dart': '// helper',
        'packages/donaco/test/b_test.dart': '// test',
        'cases': '{"one":[1]}\n{"one":[2]}\n{"two":[1]}\n',
        'results': '{"one":[3]}\n{"one":[4]}\n{"two":[5]}\n',
      };
    });
    tearDown(() => root.deleteSync(recursive: true));

    Future<Catchers> read() {
      for (final MapEntry(key: path, value: text) in files.entries) {
        File('${root.path}/$path')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(text);
      }
      return readCatchers(
        tests: [
          'packages/donaco/test/a_test.dart',
          'packages/donaco/test/b_test.dart',
        ],
        cases: '${root.path}/cases',
        results: '${root.path}/results',
        root: root.path,
      );
    }

    const names = {
      'scenario one',
      'scenario two',
      'packages/donaco/test/a_test.dart',
      'packages/donaco/test/b_test.dart',
    };

    /// What still counts as the same after each file of [changes] changed.
    Future<Set<String>> sameAfter(Map<String, String> changes) async {
      final earlier = await read();
      files.addAll(changes);
      final now = await read();
      return {
        for (final name in names)
          if (now.hasSame(name, earlier: earlier)) name,
      };
    }

    test('finds nothing changed in the same files', () async {
      expect(await sameAfter({}), names);
    });

    test('sees a change of a scenario and of what it imports', () async {
      expect(
        await sameAfter({'parity/lib/helper.dart': '// other'}),
        names.difference({'scenario one'}),
      );
    });

    for (final file in ['cases', 'results']) {
      test('sees a change in the last line of the $file', () async {
        expect(
          await sameAfter({file: '{"one":[1]}\n{"one":[2]}\n{"two":[6]}\n'}),
          file == 'cases'
              ? names.difference({'scenario two'})
              : names.difference({'scenario one', 'scenario two'}),
        );
      });
    }

    test('sees a change of a test and of what it imports', () async {
      expect(
        await sameAfter({'packages/donaco/test/b.dart': '// other'}),
        names.difference({'packages/donaco/test/a_test.dart'}),
      );
    });

    test('does not see the port, which the nightly run is for', () async {
      expect(
        await sameAfter({'packages/donaco/lib/donaco.dart': '// other'}),
        names,
      );
    });

    test('takes nothing as the same with other packages or tools', () async {
      expect(await sameAfter({'pubspec.lock': 'other'}), isEmpty);
    });

    test('reads lines that are cut anywhere between two chunks', () async {
      // Files are read in chunks of 64 KB.
      final one = await read();
      final long = List.filled(65530, '1').join();
      for (final length in [for (var i = 0; i < 14; i++) 65530 - i]) {
        final first = '{"one":[${long.substring(0, length)}]}\n';
        files['cases'] = '$first{"two":[1]}\n';
        expect(
          (await read()).hasSame('scenario two', earlier: one),
          isTrue,
          reason: '$length',
        );
      }
    });
  });
}
