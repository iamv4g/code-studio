import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/lines_diff_computers.dart';
import 'package:donaco/src/editor/common/diff/lines_diff_with_fallback.dart';
import 'package:test/test.dart';

/// The cases of the group `diff fallback to the built-in algorithm` in
/// upstream's `editorWebWorker.test.ts` that are about the diff. The others are
/// about loading a module and about the worker.
void main() {
  const original = ['a', 'b', 'c'];
  const modified = ['a', 'B', 'c'];
  const options = LinesDiffComputerOptions(
    ignoreTrimWhitespace: false,
    computeMoves: false,
  );
  final invalid = _Fake(() => const LinesDiff([], [], hitTimeout: false));
  final failing = _Fake(() => throw StateError('failed'));

  (int changes, String? validity, String? fallback) run(
    DiffAlgorithmName algorithm, {
    ILinesDiffComputer? computer,
    required bool verify,
  }) {
    final (:result, :validity, :fallback) = computeLinesDiffWithFallback(
      algorithm,
      original,
      modified,
      options,
      verify: verify,
      computer: computer,
    );
    return (result.changes.length, validity?.name, fallback?.name);
  }

  test('falls back when the default diff throws', () {
    final errors = <Object>[];
    final previousHandler = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
    addTearDown(() => errorHandler.unexpectedErrorHandler = previousHandler);

    expect(run(.advancedWasm, computer: failing, verify: false), (
      1,
      null,
      'compute',
    ));
    expect(run(.advancedExternal, computer: failing, verify: true), (
      1,
      'valid',
      'compute',
    ));
    expect(errors, hasLength(2));
  });

  test('falls back when a verified diff is invalid, but only checks when '
      'verifying', () {
    expect(run(.advancedExternal, computer: invalid, verify: true), (
      1,
      'valid',
      'invalid',
    ));
    expect(run(.advancedExternal, computer: invalid, verify: false), (
      0,
      null,
      null,
    ));
  });

  test('never falls back for the other algorithms', () {
    for (final algorithm in const <DiffAlgorithmName>[.legacy, .advanced]) {
      expect(
        () => run(algorithm, computer: failing, verify: true),
        throwsStateError,
      );
      expect(run(algorithm, computer: invalid, verify: true), (
        0,
        'invalid',
        null,
      ));
    }
  });

  test('each algorithm gives its own diff', () {
    (String, String) diff(DiffAlgorithmName algorithm) {
      final (:result, :validity, fallback: _) = computeLinesDiffWithFallback(
        algorithm,
        [' a'],
        ['aa'],
        const LinesDiffComputerOptions(
          ignoreTrimWhitespace: true,
          computeMoves: false,
        ),
        verify: true,
      );
      final change = result.changes.single.innerChanges!.single;
      return ('$change', validity!.name);
    }

    expect(
      {for (final name in DiffAlgorithmName.values) name.name: diff(name)},
      {
        'legacy': ('{[1,2 -> 1,2]->[1,1 -> 1,2]}', 'valid'),
        // The known fault of `advanced`, see port/notes/diff.md.
        'advanced': ('{[1,1 -> 1,1]->[1,1 -> 1,2]}', 'invalid'),
        'advancedExternal': ('{[1,1 -> 1,2]->[1,1 -> 1,2]}', 'valid'),
        'advancedWasm': ('{[1,1 -> 1,2]->[1,1 -> 1,2]}', 'valid'),
      },
    );
  });
}

class _Fake(final LinesDiff Function() compute) implements ILinesDiffComputer {
  @override
  LinesDiff computeDiff(
    List<String> originalLines,
    List<String> modifiedLines,
    LinesDiffComputerOptions options,
  ) => compute();
}
