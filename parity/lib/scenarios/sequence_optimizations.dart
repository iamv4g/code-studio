import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/myers_diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/heuristic_sequence_optimizations.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/line_sequence.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/lines_slice_char_sequence.dart';

import '../scenario.dart';

/// Covers `heuristicSequenceOptimizations.ts`: each function alone, and all of
/// them one after the other as `defaultLinesDiffComputer.ts` calls them.
class SequenceOptimizationsScenario extends Scenario {
  const SequenceOptimizationsScenario();

  @override
  String get name => 'sequenceOptimizations';

  @override
  Object? generate(Rng rng) {
    const words = [
      ...['foo', 'fooBar', 'BarBaz', 'x', 'aa', 'abab', '0', '12', 'đồng'],
      ...[', ', ', ', ' ', ' ', '; ', '(', ')', '.', '\t', '\r', '\u0085'],
      ...['\n', '\n', '\n  ', '\n\n'],
    ];
    // Few of the words, so that there are many places for a diff.
    final some = [for (var i = 0; i < 6; i++) words[rng.below(words.length)]];
    String word() => some[rng.below(some.length)];
    // Long diffs are joined over short texts, which short ones never are.
    final length = const [4, 12, 40, 90][rng.below(4)];
    final first = [for (var i = rng.below(length); i > 0; i--) word()];
    final changes = 2 + rng.below(12);
    final second = [
      for (final other in first)
        ...switch (rng.below(changes)) {
          0 => [
            for (var i = rng.below(rng.below(3) == 0 ? 30 : 3); i > 0; i--)
              word(),
          ],
          1 => [other, word()],
          _ => [other],
        },
    ];
    return {'first': first.join(), 'second': second.join()};
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final first = input['first']! as String;
    final second = input['second']! as String;
    final lines1 = first.split('\n');
    final lines2 = second.split('\n');

    final hashes = <String, int>{};
    LineSequence lineSequence(List<String> lines) => LineSequence(
      Int32List.fromList([
        for (final line in lines)
          hashes.putIfAbsent(line.replaceAll(' ', ''), () => hashes.length),
      ]),
      lines,
    );
    LinesSliceCharSequence characters(List<String> lines) =>
        LinesSliceCharSequence(
          lines,
          Range(1, 1, lines.length, lines.last.length + 1),
          considerWhitespaceChanges: true,
        );

    // So far inside that places between two lines have scores around zero.
    final indentation = ' ' * (499 + lines1.length % 3);
    LineSequence farInside(List<String> lines) =>
        lineSequence([for (final line in lines) indentation + line]);

    final sequence1 = lineSequence(lines1);
    final sequence2 = lineSequence(lines2);
    final slice1 = characters(lines1);
    final slice2 = characters(lines2);
    final ofLines = computeMyersDiff(sequence1, sequence2).diffs;
    final diffs = computeMyersDiff(slice1, slice2).diffs;

    final optimizedLines = optimizeSequenceDiffs(sequence1, sequence2, ofLines);
    final optimized = optimizeSequenceDiffs(slice1, slice2, diffs);
    List<SequenceDiff> toWords(List<SequenceDiff> diffs) =>
        extendDiffsToEntireWordIfAppropriate(
          slice1,
          slice2,
          diffs,
          (sequence, offset) => sequence.findWordContaining(offset),
        );
    List<SequenceDiff> toSubWords(List<SequenceDiff> diffs) =>
        extendDiffsToEntireWordIfAppropriate(
          slice1,
          slice2,
          diffs,
          (sequence, offset) => sequence.findSubWordContaining(offset),
          force: true,
        );
    final words = toWords(optimized);
    final subWords = toSubWords(words);
    List<SequenceDiff> removeShortText(List<SequenceDiff> diffs) =>
        removeVeryShortMatchingTextBetweenLongDiffs(slice1, slice2, diffs);
    return [
      for (final result in [
        ofLines,
        optimizedLines,
        optimizeSequenceDiffs(farInside(lines1), farInside(lines2), ofLines),
        removeVeryShortMatchingLinesBetweenDiffs(sequence1, ofLines),
        removeVeryShortMatchingLinesBetweenDiffs(sequence1, optimizedLines),
        diffs,
        optimized,
        words,
        subWords,
        removeShortMatches(diffs),
        removeShortText(diffs),
        removeShortText(removeShortMatches(words)),
        removeShortText(removeShortMatches(subWords)),
      ])
        result.join(' '),
    ];
  }
}
