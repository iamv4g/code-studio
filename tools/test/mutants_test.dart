import 'dart:io';
import 'dart:math';

import 'package:code_studio_tools/mutants.dart';
import 'package:test/test.dart';

void main() {
  test('creates one fault per place', () {
    const source = '''
// a < b in a comment
List<int> f(int a, int b) {
  if (a < b && true) return [a + 1];
  return ['a < b'.length];
}
''';
    final mutants = createMutants(source);
    expect(mutants.map((mutant) => mutant.id), [
      'f: a < b && true => !(a < b && true) #1',
      'f: a < b => a <= b #1',
      'f: a < b && true => a < b || true #1',
      'f: true => false #1',
      'f: a + 1 => a - 1 #1',
      'f: 1 => 2 #1',
    ]);
    expect(mutants[1].apply(source), contains('if (a <= b && true)'));
    expect(mutants[1].line, 3);
  });

  test('drops the wrap to 32 bits', () {
    const source = 'int f(int a) => a.toSigned(32);';
    expect(createMutants(source).first.apply(source), 'int f(int a) => a;');
  });

  test('numbers equal faults of a member', () {
    final ids = createMutants('bool f(int a) => a > 0 || a > 0;')
        .map((mutant) => mutant.id);
    expect(
      ids,
      containsAll(['f: a > 0 => a >= 0 #1', 'f: a > 0 => a >= 0 #2']),
    );
  });

  group('explained faults', () {
    const header = 'file\tfault\treason\n';

    test('are read with their file', () {
      expect(parseExplainedMutants('${header}a.dart\tf: 1 => 2 #1\tWhy.\n'), [
        ('a.dart', 'f: 1 => 2 #1'),
      ]);
      for (final row in ['a.dart\tf: 1 => 2 #1', 'a.dart\tf: 1 => 2 #1\t ']) {
        expect(
          () => parseExplainedMutants('$header$row\n'),
          throwsFormatException,
        );
      }
    });

    test('can be left out', () {
      final mutants = createMutants('int f() => 1 + 1;');
      const id = 'f: 1 => 2 #1';
      List<String> open(Set<(String, String)> explained) => [
        for (final mutant in withoutExplained('a.dart', mutants, explained))
          mutant.id,
      ];
      final all = [for (final mutant in mutants) mutant.id];
      expect(all, contains(id));
      // A row counts for its own file and its own fault only.
      expect(open({}), all);
      expect(open({('b.dart', id), ('a.dart', 'f: 1 => 2 #3')}), all);
      expect(open({('a.dart', id)}), [...all]..remove(id));
    });

    test('must be faults of their file', () {
      const sources = {'a.dart': 'int f() => 1 + 1;'};
      List<String> check(String file, String id) =>
          checkExplainedMutants([(file, id)], (file) => sources[file]);
      expect(check('a.dart', 'f: 1 => 2 #1'), isEmpty);
      expect(check('a.dart', 'f: 1 => 2 #2'), isEmpty);
      for (final id in ['f: 1 => 2 #3', 'g: 1 => 2 #1']) {
        expect(check('a.dart', id), [
          allOf(startsWith('a.dart: '), contains('"$id"')),
        ]);
      }
      expect(check('b.dart', 'f: 1 => 2 #1'), [
        allOf(startsWith('b.dart: '), contains('no such file')),
      ]);
    });
  });

  group('a change', () {
    const source = '''
const limit = 1;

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
    Set<String> members(Set<int> changed) => {
      for (final mutant in inChangedMembers(createMutants(source), changed))
        mutant.id.split(':').first,
    };

    test('concerns the faults of the members with a changed line', () {
      expect(members({1}), {'limit', '?'});
      // The first and the last line of a member count too.
      for (final line in [4, 5, 6]) {
        expect(members({line}), {'first', '?'}, reason: '$line');
      }
      expect(members({8}), {'second', '?'});
      expect(members({5, 8}), {'first', 'second', '?'});
    });

    test('concerns a fault in no member wherever the file changes', () {
      expect(members({7}), {'?'});
      expect(members({}), isEmpty);
    });

    test('has the lines of the new version', () {
      const diff = '''
diff --git a/a.dart b/a.dart
--- a/a.dart
+++ b/a.dart
@@ -1 +1 @@ class A {
-old
+@@ -9 +9 @@
@@ -5,0 +6,3 @@
+a
+b
+c
@@ -20,2 +23,0 @@
-d
-e
''';
      expect(parseChangedLines(diff), {1, 6, 7, 8, 23, 24});
      expect(parseChangedLines(''), isEmpty);
    });

    test('removes something from tests, or only adds to them', () {
      bool removes(String lines) =>
          removesFromTests('--- a/a_test.dart\n+++ b/a_test.dart\n$lines');
      expect(removes('@@ -1,0 +2 @@\n+  expect(1, 1);'), isFalse);
      expect(
        removes("@@ -1,3 +1 @@\n-import 'a.dart';\n-\n-  // Text\n+x"),
        isFalse,
      );
      expect(removes('@@ -1 +1 @@\n-  expect(1, 1);\n+  f();'), isTrue);
      expect(removes('@@ -3 +2,0 @@\n-  });'), isTrue);
    });
  });

  group('Part', () {
    test('has each fault in one part', () {
      final all = [for (var i = 0; i < 10; i++) i];
      final parts = [for (var i = 1; i <= 4; i++) Part.parse('$i/4').of(all)];
      expect(parts, [
        [0, 1],
        [2, 3, 4],
        [5, 6],
        [7, 8, 9],
      ]);
      expect(Part.parse('1/1').of(all), all);
    });

    test('loses no fault when there are more parts than faults', () {
      for (var length = 0; length < 20; length++) {
        final all = [for (var i = 0; i < length; i++) i];
        expect([
          for (var i = 1; i <= 8; i++) ...Part.parse('$i/8').of(all),
        ], all);
      }
    });

    test('has about the same cost as the others', () {
      final ones = List.filled(30, 1);
      expect(
        [
          for (var i = 1; i <= 4; i++)
            Part.parse('$i/4').of([30, ...ones, ...ones, 30], cost: (c) => c),
        ],
        [
          [30],
          ones,
          ones,
          [30],
        ],
      );
      expect(
        () => Part.parse('1/2').of([1, 0], cost: (cost) => cost),
        throwsArgumentError,
      );
    });

    test('has each fault in one part, whatever the costs are', () {
      final random = Random(1);
      for (var round = 0; round < 500; round++) {
        final length = random.nextInt(400);
        final all = [for (var i = 0; i < length; i++) i];
        final costs = [for (final _ in all) random.nextInt(8) == 0 ? 30 : 1];
        final count = 1 + random.nextInt(30);
        expect([
          for (var i = 1; i <= count; i++)
            ...Part.parse('$i/$count').of(all, cost: (item) => costs[item]),
        ], all);
      }
    });

    test('is in the nightly run with all others', () {
      final workflow = File('../.github/workflows/nightly.yml');
      final parts = [
        for (final match in RegExp(r'\b\d+/\d+\b').allMatches(
          // The job before it has parts of another kind.
          workflow
              .readAsStringSync()
              .split('\n  faults:\n')[1]
              .split('part: [')[1]
              .split(']')[0],
        ))
          match[0],
      ];
      expect(parts, isNotEmpty);
      expect(parts, [
        for (var i = 1; i <= parts.length; i++) '$i/${parts.length}',
      ]);
    });

    test('is planned by the number of faults', () {
      List<String> plan(int faults) => [
        for (final part in Part.forFaults(faults)) '$part',
      ];
      expect(plan(0), isEmpty);
      expect(plan(1), ['1/1']);
      expect(plan(20), ['1/1']);
      expect(plan(21), ['1/2', '2/2']);
      expect(plan(400), hasLength(20));
      expect(plan(100000), hasLength(20));
    });

    test('is planned so that each fault is in one part', () {
      for (final length in [0, 1, 19, 20, 21, 59, 399, 400, 401, 1055]) {
        final all = [for (var i = 0; i < length; i++) i];
        expect([
          for (final part in Part.forFaults(length))
            ...Part.parse('$part').of(all),
        ], all);
      }
    });

    test('takes no part that does not exist', () {
      expect(() => Part.parse('0/4'), throwsArgumentError);
      expect(() => Part.parse('5/4'), throwsArgumentError);
      expect(() => Part.parse('x/4'), throwsFormatException);
    });
  });
}
