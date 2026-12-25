import 'default_lines_diff_computer/default_lines_diff_computer.dart';
import 'legacy_lines_diff_computer.dart';
import 'lines_diff_computer.dart';
import 'package_lines_diff_computer.dart';

/// The values of the setting `diffEditor.diffAlgorithm`.
enum DiffAlgorithmName(final ILinesDiffComputer computer) {
  legacy(LegacyLinesDiffComputer()),
  advanced(DefaultLinesDiffComputer()),

  /// The TypeScript of the package `@vscode/diff` upstream. Here it is the same
  /// as [advancedWasm].
  advancedExternal(PackageLinesDiffComputer()),

  /// The default.
  advancedWasm(PackageLinesDiffComputer());

  /// Whether [advanced] takes its place when it fails.
  bool get hasFallback => this == advancedExternal || this == advancedWasm;
}
