import 'package:code_studio_tools/reach.dart';
import 'package:code_studio_tools/stored_inputs.dart';
import 'package:test/test.dart';

void main() {
  const file = 'packages/donaco/lib/a.dart';
  const stored = StoredInputs(
    commit: 'abc',
    casesLength: 5,
    resultsLength: 7,
    time: Duration(seconds: 90),
    bodies: [
      (file: file, start: 10, end: 20),
      (file: file, start: 30, end: 40),
    ],
    called: 'range\t0 1\nposition\t1\n',
  );

  test('tells another machine all that it needs', () {
    final read = StoredInputs.parse('$stored');
    expect(read.time, const Duration(seconds: 90));
    expect(read.bodies, stored.bodies);
    final Reach reach = read.reach;
    expect(reach.scenariosFor(file, 12), {'range'});
    expect(reach.scenariosFor(file, 30), {'range', 'position'});
    expect(reach.scenariosFor(file, 25), isNull);
    expect('$read', '$stored');
  });

  test('is only for the same commit, inputs and results', () {
    bool isFor(String commit, int casesLength, int resultsLength) =>
        StoredInputs.parse('$stored').isFor(
          commit: commit,
          casesLength: casesLength,
          resultsLength: resultsLength,
        );
    expect(isFor('abc', 5, 7), isTrue);
    expect(isFor('abd', 5, 7), isFalse);
    expect(isFor('abc', 6, 7), isFalse);
    expect(isFor('abc', 5, 8), isFalse);
  });

  test('does not read a file with something else', () {
    for (final json in ['', '{}', '$stored'.replaceFirst('10', '"10"')]) {
      expect(() => StoredInputs.parse(json), throwsA(anything), reason: json);
    }
  });

  group('what all stored inputs noticed', () {
    const minute = Duration(minutes: 1);
    late List<String?> runs;
    late StoredInputsProof proof;

    /// Checks on a machine where the inputs take [time], or fail with [error].
    Future<bool> Function(Notice) machine({
      Duration time = const Duration(minutes: 8),
      Object? error,
    }) {
      runs = [];
      proof = StoredInputsProof(
        time: const Duration(minutes: 10),
        limitFor: (time) => time * 4,
      );
      return (notice) => proof.check(
        notice,
        runUnchanged: (scenario) async {
          runs.add(scenario);
          if (error != null) throw error;
          return time;
        },
      );
    }

    test('counts when the scenario passes without the fault', () async {
      final check = machine();
      expect(await check(const Differs('range')), isTrue);
      expect(await check(const Differs('range')), isTrue);
      expect(await check(const Differs('position')), isTrue);
      expect(runs, ['range', 'position']);
      expect(proof.limit, minute * 15);
    });

    test('is proven once for faults that are tried side by side', () async {
      final check = machine();
      await Future.wait([
        check(const Crashes()),
        check(const Crashes()),
        check(TooSlow(proof.limit)),
      ]);
      expect(runs, [null]);
    });

    test('never counts when the same fails without the fault', () async {
      final check = machine(error: StateError('fails'));
      for (final notice in [
        const Differs('range'),
        const Crashes(),
        const TooSlow(minute),
        // Nor the second time
        const Differs('range'),
      ]) {
        await expectLater(check(notice), throwsStateError);
      }
    });

    test('takes too long only by the limit for this machine', () async {
      for (final (minutes, limit) in [(8, 40), (30, 150)]) {
        final check = machine(time: minute * minutes);
        expect(proof.limit, minute * 15);
        expect(await check(TooSlow(proof.limit)), isFalse);
        // It stays so for the next fault.
        expect(proof.limit, minute * limit);
        expect(await check(TooSlow(proof.limit)), isTrue);
        expect(runs, [null]);
      }
    });
  });
}
