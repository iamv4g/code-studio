// Upstream: src/vs/editor/test/node/diffing/fixtures.test.ts
import 'dart:convert';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/default_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/legacy_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/package_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/verify_lines_diff.dart';
import 'package:test/test.dart';

import 'fixture_folders.dart';
import 'read_fixtures.dart'
    if (dart.library.js_interop) 'read_fixtures_web.dart';

void main() {
  late Map<String, Map<String, String>> fixtures;
  setUpAll(() async => fixtures = await readFixtures());

  group('diffing fixtures', () {
    late ErrorListener previousHandler;
    setUp(() {
      previousHandler = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = Error.throwWithStackTrace;
    });
    tearDown(() => errorHandler.unexpectedErrorHandler = previousHandler);

    (String, List<String>) readText(String folder, String prefix) {
      final MapEntry(:key, :value) = fixtures[folder]!.entries.singleWhere(
        (file) => file.key.startsWith(prefix),
      );
      final content = value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
      return (key, content.split('\n'));
    }

    void runTest(
      String folder,
      String algorithmName,
      ILinesDiffComputer algorithm,
    ) {
      final (firstFileName, first) = readText(folder, '1.');
      final (secondFileName, second) = readText(folder, '2.');
      final ignoreTrimWhitespace = folder.contains('trimws');
      final diff = algorithm.computeDiff(
        first,
        second,
        LinesDiffComputerOptions(
          ignoreTrimWhitespace: ignoreTrimWhitespace,
          computeMoves: true,
        ),
      );
      if (algorithmName == 'advanced' && !ignoreTrimWhitespace) {
        final edit = DetailedLineRangeMapping.toTextEdit(
          diff.changes,
          ArrayText(second),
        );
        expect(edit.normalize().apply(ArrayText(first)), second.join('\n'));
      }

      String formatRange(Range range, List<String> lines) {
        final toLastChar =
            range.endColumn == lines[range.endLineNumber - 1].length + 1;
        return '[${range.startLineNumber},${range.startColumn} -> '
            '${range.endLineNumber},${range.endColumn}'
            '${toLastChar ? ' EOL' : ''}]';
      }

      List<Object> getDiffs(List<DetailedLineRangeMapping> changes) => [
        for (final change in changes)
          {
            'originalRange': '${change.original}',
            'modifiedRange': '${change.modified}',
            'innerChanges': change.innerChanges
                ?.map(
                  (change) => {
                    'originalRange': formatRange(change.originalRange, first),
                    'modifiedRange': formatRange(change.modifiedRange, second),
                  },
                )
                .toList(),
          },
      ];

      for (final change in diff.changes) {
        RangeMapping.assertSorted(change.innerChanges ?? const []);
      }
      expect({
        'original': {
          'content': first.join('\n'),
          'fileName': './$firstFileName',
        },
        'modified': {
          'content': second.join('\n'),
          'fileName': './$secondFileName',
        },
        'diffs': getDiffs(diff.changes),
        if (diff.moves.isNotEmpty)
          'moves': [
            for (final MovedText(:lineRangeMapping, :changes) in diff.moves)
              {
                'originalRange': '${lineRangeMapping.original}',
                'modifiedRange': '${lineRangeMapping.modified}',
                'changes': getDiffs(changes),
              },
          ],
      }, jsonDecode(fixtures[folder]!['$algorithmName.expected.diff.json']!));
    }

    test('test', () {
      runTest(
        'invalid-diff-trimws',
        'advanced',
        const DefaultLinesDiffComputer(),
      );
    });

    for (final folder in kFixtureFolders) {
      test('$folder-legacy', () {
        runTest(folder, 'legacy', const LegacyLinesDiffComputer());
      });
      test('$folder-advanced', () {
        runTest(folder, 'advanced', const DefaultLinesDiffComputer());
      });
    }

    test('all diff algorithms produce valid diffs on all fixtures', () {
      final invalid = <String>[];
      for (final folder in kFixtureFolders) {
        final first = readText(folder, '1.').$2;
        final second = readText(folder, '2.').$2;
        for (final (name, algorithm) in _kAlgorithms) {
          for (final ignoreTrimWhitespace in [false, true]) {
            final validity = verifyLinesDiff(
              _computeDiff(
                algorithm,
                first,
                second,
                ignoreTrimWhitespace: ignoreTrimWhitespace,
              ),
              first,
              second,
              ignoreTrimWhitespace: ignoreTrimWhitespace,
            );
            if (validity != .valid) {
              invalid.add(
                '$folder $name ignoreTrimWhitespace=$ignoreTrimWhitespace: '
                '${validity.name}',
              );
            }
          }
        }
      }
      // Known bug of the built-in algorithm: when ignoring trim whitespace, it
      // also hides whitespace changes inside lines that were joined.
      expect(invalid, [
        'invalid-diff-bug advanced ignoreTrimWhitespace=true: invalid',
        'invalid-diff-trimws advanced ignoreTrimWhitespace=true: invalid',
      ]);
    });

    test(
      '@vscode/diff (TS) agrees with the built-in algorithm on all fixtures',
      () {
        final differences = <String>[];
        for (final folder in kFixtureFolders) {
          final first = readText(folder, '1.').$2;
          final second = readText(folder, '2.').$2;
          for (final ignoreTrimWhitespace in [false, true]) {
            final [expected, actual] = [
              for (final (_, algorithm) in _kAlgorithms)
                _computeDiff(
                  algorithm,
                  first,
                  second,
                  ignoreTrimWhitespace: ignoreTrimWhitespace,
                  computeMoves: true,
                ),
            ];
            if (!ignoreTrimWhitespace) {
              if ('${_format(actual)}' != '${_format(expected)}') {
                differences.add('$folder: differs');
              }
            } else if ('${actual.changes}' != '${expected.changes}') {
              // With trim whitespace ignored, the built-in algorithm ignores it
              // while aligning lines; the package hides it afterwards.
              differences.add(
                '$folder ignoreTrimWhitespace: changed lines differ',
              );
            }
          }
        }
        expect(differences, [
          // The original is empty. The built-in algorithm replaces the empty
          // line, the package reports a pure insertion.
          'invalid-ranges: differs',
          'invalid-ranges ignoreTrimWhitespace: changed lines differ',
          'noisy-move1 ignoreTrimWhitespace: changed lines differ',
        ]);
      },
    );

    test('@vscode/diff: ignoreTrimWhitespace hides only leading/trailing whitespace changes', () {
      final diff = _computeDiff(
        const PackageLinesDiffComputer(),
        ['if (a) {', '\tfoo();  ', '}', 'bar(x, y);', '  ', 'let a = 1;'],
        ['if (a) {', '    foo();', '}', 'bar(x,  y);', '\t', 'let  a = 2;'],
        ignoreTrimWhitespace: true,
      );
      expect(_formatChanges(diff.changes), [
        '[4,5)->[4,5) {[4,7 -> 4,7]->[4,7 -> 4,8]}',
        '[6,7)->[6,7) {[6,4 -> 6,4]->[6,4 -> 6,5]} {[6,9 -> 6,10]->[6,10 -> 6,11]}',
      ]);
    });
  });
}

const List<(String, ILinesDiffComputer)> _kAlgorithms = [
  ('advanced', DefaultLinesDiffComputer()),
  ('advanced-wasm', PackageLinesDiffComputer()),
];

LinesDiff _computeDiff(
  ILinesDiffComputer computer,
  List<String> original,
  List<String> modified, {
  required bool ignoreTrimWhitespace,
  bool computeMoves = false,
}) => computer.computeDiff(
  original,
  modified,
  LinesDiffComputerOptions(
    ignoreTrimWhitespace: ignoreTrimWhitespace,
    computeMoves: computeMoves,
  ),
);

List<String> _formatChanges(List<DetailedLineRangeMapping> changes) => [
  for (final change in changes)
    '${change.original}->${change.modified} '
        '${change.innerChanges?.join(' ')}',
];

List<String> _format(LinesDiff diff) => [
  ..._formatChanges(diff.changes),
  for (final MovedText(:lineRangeMapping, :changes) in diff.moves)
    'move ${lineRangeMapping.original}->${lineRangeMapping.modified} '
        '${_formatChanges(changes)}',
];
