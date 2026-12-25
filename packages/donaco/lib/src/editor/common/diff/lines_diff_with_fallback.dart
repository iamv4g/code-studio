import '../../../base/common/errors.dart';
import 'lines_diff_computer.dart';
import 'lines_diff_computers.dart';
import 'verify_lines_diff.dart';

/// Why the result of [DiffAlgorithmName.advanced] took the place of another.
enum DiffFallbackReason {
  /// The other one threw.
  compute,

  /// The changes of the other one do not lead to the modified text.
  invalid,
}

/// The [validity] is null when nobody asked for it.
typedef LinesDiffWithFallback = ({
  LinesDiff result,
  LinesDiffValidity? validity,
  DiffFallbackReason? fallback,
});

/// The diff of [algorithm]. When [DiffAlgorithmName.hasFallback], an error is
/// only reported, and the result of [DiffAlgorithmName.advanced] takes its place.
///
/// With [verify] it also checks the result, which takes about as long as a small
/// diff, and replaces an invalid one. [computer] is for tests.
LinesDiffWithFallback computeLinesDiffWithFallback(
  DiffAlgorithmName algorithm,
  List<String> originalLines,
  List<String> modifiedLines,
  LinesDiffComputerOptions options, {
  required bool verify,
  ILinesDiffComputer? computer,
}) {
  LinesDiffWithFallback compute(
    ILinesDiffComputer computer, [
    DiffFallbackReason? fallback,
  ]) {
    final result = computer.computeDiff(originalLines, modifiedLines, options);
    return (
      result: result,
      validity: verify
          ? verifyLinesDiff(
              result,
              originalLines,
              modifiedLines,
              ignoreTrimWhitespace: options.ignoreTrimWhitespace,
            )
          : null,
      fallback: fallback,
    );
  }

  computer ??= algorithm.computer;
  if (!algorithm.hasFallback) {
    return compute(computer);
  }
  final LinesDiffWithFallback result;
  try {
    result = compute(computer);
  } catch (error, stackTrace) {
    onUnexpectedError(error, stackTrace);
    return compute(DiffAlgorithmName.advanced.computer, .compute);
  }
  return result.validity == .invalid
      ? compute(DiffAlgorithmName.advanced.computer, .invalid)
      : result;
}
