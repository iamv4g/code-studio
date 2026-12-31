import 'package:code_studio_parity/assigned_characters.dart';
import 'package:code_studio_parity/batches.dart';
import 'package:code_studio_parity/scenario.dart';
import 'package:code_studio_parity/scenarios/change_case.dart';
import 'package:code_studio_parity/scenarios/collation.dart';
import 'package:code_studio_parity/unicode_versions.dart';
import 'package:test/test.dart';

void main() {
  final assigned = readAssignedCharacters(kAssignedCharacters);
  Set<int> others(List<int> ofNode, [Map<int, String> cases = const {}]) =>
      otherCharacters(assigned, ofNode, caseOfNode: (x) => cases[x] ?? '');

  /// The characters of the port and those from [first] up to, but not including,
  /// [end], which it does not have.
  List<int> withMore(int first, int end) => [...assigned, first, end]..sort();

  test('reads which characters there are', () {
    // From U+0000 to U+0377, and the last private one.
    expect(assigned.take(2), [0, 0x378]);
    expect(assigned.last, 0x10fffe);
    expect(assigned.length.isEven, isTrue);
  });

  test('leaves out nothing with the same version', () {
    expect(others(assigned), isEmpty);
  });

  test('leaves out what only one has', () {
    expect(others(withMore(0x378, 0x37a)), {0x378, 0x379});
    expect(others(assigned.sublist(2)), containsAll([0, 0x61, 0x377]));
    expect(others(assigned.sublist(2)), isNot(contains(0x37a)));
  });

  test('leaves out an old letter whose other case is new', () {
    final node = withMore(0x378, 0x379);
    expect(others(node, {0x277: '\u0378\u0277'}), {0x378, 0x277});
    // The capital has one of the port, which Node does not know.
    final [first, end] = [0xa7dc, 0xa7dd];
    final old = [
      for (var i = 0; i < assigned.length; i += 2)
        if (assigned[i] < first && assigned[i + 1] >= end) ...[
          assigned[i],
          first,
          if (assigned[i + 1] > end) ...[end, assigned[i + 1]],
        ] else ...[
          assigned[i],
          assigned[i + 1],
        ],
    ];
    expect(others(old), {0xa7dc, 0x19b});
  });

  test('another case that both versions have stays in the comparison', () {
    expect(others(withMore(0x378, 0x379), {0x61: 'Bb'}), {0x378});
  });

  group('the inputs', () {
    List<Object?> inputs(Scenario scenario, Set<int> leftOut) => [
      for (final batch in generateBatches(
        [(scenario, Rng.forScenario(1, scenario.name))],
        2000,
        leftOut: leftOut,
      ))
        ...batch.values.single! as List<Object?>,
    ];

    test('of the order have others for these characters', () {
      const scenario = CollationScenario();
      final all = inputs(scenario, const {}).cast<List<Object?>>();
      final other = inputs(scenario, const {
        0x61,
        0x1f600,
      }).cast<List<Object?>>();
      expect(other, hasLength(all.length));
      for (final (i, texts) in all.indexed) {
        expect(other[i], [
          for (final text in texts.cast<String>())
            text.replaceAll('a', '`').replaceAll('😀', '\u{1f5ff}'),
        ]);
      }
    });

    test('of the letters have others for these characters', () {
      const scenario = ChangeCaseScenario();
      final all = inputs(scenario, const {});
      final block = all.whereType<int>().first;
      final first = block * 0x80;
      final other = inputs(scenario, {first + 5, first + 8, first + 9});
      for (final (i, input) in all.indexed) {
        expect(
          other[i],
          input == block
              ? [
                  ...[for (var x = 0; x < 5; x++) first + x],
                  ...[first + 4, first + 6, first + 7, first + 7, first + 7],
                  ...[for (var x = 10; x < 0x80; x++) first + x],
                ]
              : input,
        );
      }
    });
  });

  test('a list of letters gives the same as the block with them', () {
    const scenario = ChangeCaseScenario();
    expect(
      scenario.run([for (var x = 0x200; x < 0x280; x++) x]),
      scenario.run(4),
    );
  });
}
