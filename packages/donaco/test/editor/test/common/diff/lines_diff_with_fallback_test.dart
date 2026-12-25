import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/lines_diff_computers.dart';
import 'package:donaco/src/editor/common/diff/lines_diff_with_fallback.dart';
import 'package:donaco/src/editor/common/diff/verify_lines_diff.dart';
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
  final previousHandler = errorHandler.unexpectedErrorHandler;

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
    expect(errors, everyElement(isA<StateError>()));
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

  test('falls back to the diff `advanced`, and keeps the options', () {
    LinesDiffWithFallback compute(
      List<String> original,
      List<String> modified,
      ILinesDiffComputer computer, {
      required bool ignoreTrimWhitespace,
    }) => computeLinesDiffWithFallback(
      .advancedWasm,
      original,
      modified,
      LinesDiffComputerOptions(
        ignoreTrimWhitespace: ignoreTrimWhitespace,
        computeMoves: false,
      ),
      verify: true,
      computer: computer,
    );

    // Each algorithm has another diff for these, see the last test.
    errorHandler.unexpectedErrorHandler = (_, _) {};
    addTearDown(() => errorHandler.unexpectedErrorHandler = previousHandler);
    for (final (computer, reason) in [
      (failing, DiffFallbackReason.compute),
      (invalid, DiffFallbackReason.invalid),
    ]) {
      final (:result, :validity, :fallback) = compute(
        [' a'],
        ['aa'],
        computer,
        ignoreTrimWhitespace: true,
      );
      expect(fallback, reason);
      expect(validity, LinesDiffValidity.invalid);
      expect(
        '${result.changes.single.innerChanges}',
        '[{[1,1 -> 1,1]->[1,1 -> 1,2]}]',
      );
    }

    // Without a change only the whitespace differs.
    for (final (ignoreTrimWhitespace, reason) in [
      (true, null),
      (false, DiffFallbackReason.invalid),
    ]) {
      expect(
        compute(
          [' a'],
          ['a'],
          invalid,
          ignoreTrimWhitespace: ignoreTrimWhitespace,
        ).fallback,
        reason,
      );
    }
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
