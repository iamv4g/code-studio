import 'dart:math' as math;
import 'dart:typed_data';

import '../../../base/common/assert.dart';
import '../../../base/common/char_code.dart';
import '../../../base/common/diff/diff.dart';
import '../../../base/common/diff/diff_change.dart';
import '../../../base/common/strings.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/ranges/line_range.dart';
import 'default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'lines_diff_computer.dart';
import 'range_mapping.dart';

/// Changes of characters with fewer equal ones between them become one.
const _kMinimumMatchingCharacterLength = 3;

/// A change with this many lines or more gets no changes of characters.
const _kTooManyLinesForCharacters = 20;

/// The longest time for the changes of characters.
const _kMaxCharacterTime = Duration(seconds: 5);

/// The diff that the setting calls `legacy`. It finds no moved lines.
///
/// [createTimeout] is for tests.
class const LegacyLinesDiffComputer({
  final ITimeout Function(Duration maxComputationTime) createTimeout =
      DateTimeout.new,
}) implements ILinesDiffComputer {
  @override
  LinesDiff computeDiff(
    List<String> originalLines,
    List<String> modifiedLines,
    LinesDiffComputerOptions options,
  ) {
    final (changes: lineChanges, :quitEarly) = computeLineChanges(
      originalLines,
      modifiedLines,
      ignoreTrimWhitespace: options.ignoreTrimWhitespace,
      maxComputationTime: options.maxComputationTime,
    );
    final changes = <DetailedLineRangeMapping>[];
    for (final change in lineChanges) {
      final last = changes.lastOrNull;
      if (last != null &&
          (last.modified.endLineNumberExclusive ==
                  change.modified.startLineNumber ||
              last.original.endLineNumberExclusive ==
                  change.original.startLineNumber)) {
        // Join touching diffs. Moving diffs up or down causes them.
        changes.last = DetailedLineRangeMapping(
          last.original.join(change.original),
          last.modified.join(change.modified),
          switch ((last.innerChanges, change.innerChanges)) {
            (final first?, final second?) => first..addAll(second),
            _ => null,
          },
        );
      } else {
        changes.add(change);
      }
    }

    assertFn(
      () => checkAdjacentItems(
        changes,
        (m1, m2) =>
            m2.original.startLineNumber - m1.original.endLineNumberExclusive ==
                m2.modified.startLineNumber -
                    m1.modified.endLineNumberExclusive &&
            // There has to be an unchanged line in between (otherwise both
            // diffs should have been joined)
            m1.original.endLineNumberExclusive < m2.original.startLineNumber &&
            m1.modified.endLineNumberExclusive < m2.modified.startLineNumber,
      ),
    );
    return LinesDiff(changes, const [], hitTimeout: quitEarly);
  }

  /// The changes before those that touch are joined. This is upstream's class
  /// `DiffComputer`.
  ///
  /// A change has inner changes when it replaces fewer than 20 lines by fewer
  /// than 20, unless [computeCharChanges] is false. With [postProcessCharChanges]
  /// those that are close to each other become one.
  ({List<DetailedLineRangeMapping> changes, bool quitEarly}) computeLineChanges(
    List<String> originalLines,
    List<String> modifiedLines, {
    required bool ignoreTrimWhitespace,
    Duration? maxComputationTime,
    bool computeCharChanges = true,
    bool postProcessCharChanges = true,
  }) {
    switch ((originalLines, modifiedLines)) {
      case ([''], ['']):
        return (changes: [], quitEarly: false);
      case ([''], _) || (_, ['']):
        final change = DetailedLineRangeMapping(
          LineRange(1, originalLines.length + 1),
          LineRange(1, modifiedLines.length + 1),
          null,
        );
        return (changes: [change], quitEarly: false);
    }

    final (lineTimeout, charTimeout) = switch (maxComputationTime) {
      null => const (InfiniteTimeout(), InfiniteTimeout()),
      final time => (
        createTimeout(time),
        createTimeout(time < _kMaxCharacterTime ? time : _kMaxCharacterTime),
      ),
    };
    final original = _Lines(originalLines);
    return _Computation(
      original,
      _Lines(modifiedLines, original),
      charTimeout,
      ignoreTrimWhitespace: ignoreTrimWhitespace,
      computeCharChanges: computeCharChanges,
      postProcessCharChanges: postProcessCharChanges,
    ).compute(lineTimeout);
  }
}

/// One call of [LegacyLinesDiffComputer.computeLineChanges].
class _Computation(
  final _Lines _original,
  final _Lines _modified,
  final ITimeout _charTimeout, {
  required final bool _ignoreTrimWhitespace,
  required final bool _computeCharChanges,
  required final bool _postProcessCharChanges,
}) {
  final List<DetailedLineRangeMapping> _changes = [];

  ({List<DetailedLineRangeMapping> changes, bool quitEarly}) compute(
    ITimeout timeout,
  ) {
    // The diff is always computed with ignoring trim whitespace
    // This ensures we get the prettiest diff
    final (:changes, :quitEarly) = LcsDiff(
      _original.sequence,
      _modified.sequence,
      continueProcessing: (_, _) => timeout.isValid,
    ).computeDiff(pretty: true);

    var (originalIndex, modifiedIndex) = (0, 0);
    void addEqualLinesUntil(int originalEnd) {
      if (!_ignoreTrimWhitespace) {
        for (; originalIndex < originalEnd; originalIndex++, modifiedIndex++) {
          _addTrimWhitespaceChanges(originalIndex, modifiedIndex);
        }
      }
    }

    for (final change in changes) {
      addEqualLinesUntil(change.originalStart);
      _changes.add(
        DetailedLineRangeMapping(
          LineRange(change.originalStart + 1, change.originalEnd + 1),
          LineRange(change.modifiedStart + 1, change.modifiedEnd + 1),
          _charChanges(change),
        ),
      );
      originalIndex = change.originalEnd;
      modifiedIndex = change.modifiedEnd;
    }
    addEqualLinesUntil(_original.lines.length);
    return (changes: _changes, quitEarly: quitEarly);
  }

  List<RangeMapping>? _charChanges(DiffChange change) {
    bool hasFewLines(int length) =>
        length > 0 && length < _kTooManyLinesForCharacters;
    if (!_computeCharChanges ||
        !hasFewLines(change.originalLength) ||
        !hasFewLines(change.modifiedLength) ||
        !_charTimeout.isValid) {
      return null;
    }

    _Characters characters(_Lines lines, int start, int end) => _Characters(
      lines,
      start,
      end,
      ignoreTrimWhitespace: _ignoreTrimWhitespace,
    );
    final original = characters(
      _original,
      change.originalStart,
      change.originalEnd,
    );
    final modified = characters(
      _modified,
      change.modifiedStart,
      change.modifiedEnd,
    );
    if (original.length == 0 || modified.length == 0) {
      return null;
    }

    final changes = LcsDiff(
      DiffSequence(original.codeUnits),
      DiffSequence(modified.codeUnits),
      continueProcessing: (_, _) => _charTimeout.isValid,
    ).computeDiff(pretty: true).changes;
    return [
      for (final change in _postProcessCharChanges ? _join(changes) : changes)
        RangeMapping(
          original.rangeOf(change.originalStart, change.originalEnd),
          modified.rangeOf(change.modifiedStart, change.modifiedEnd),
        ),
    ];
  }

  static List<DiffChange> _join(List<DiffChange> changes) {
    final result = <DiffChange>[];
    for (final change in changes) {
      final last = result.lastOrNull;
      if (last != null &&
          change.originalStart - last.originalEnd <
              _kMinimumMatchingCharacterLength) {
        result.last = last.join(change);
      } else {
        result.add(change);
      }
    }
    return result;
  }

  /// Adds the changes of two lines that can only differ in the whitespace at
  /// their ends.
  void _addTrimWhitespaceChanges(int originalIndex, int modifiedIndex) {
    final originalLine = _original.lines[originalIndex];
    final modifiedLine = _modified.lines[modifiedIndex];
    if (originalLine == modifiedLine) {
      return;
    }

    void add(int originalStart, int originalEnd, int start, int end) =>
        _addTrimWhitespaceChange(
          RangeMapping(
            Range(
              originalIndex + 1,
              originalStart + 1,
              originalIndex + 1,
              originalEnd + 1,
            ),
            Range(modifiedIndex + 1, start + 1, modifiedIndex + 1, end + 1),
          ),
        );

    // Check the leading whitespace
    var originalStart = _original.starts[originalIndex];
    var modifiedStart = _modified.starts[modifiedIndex];
    while (originalStart > 0 &&
        modifiedStart > 0 &&
        originalLine.codeUnitAt(originalStart - 1) ==
            modifiedLine.codeUnitAt(modifiedStart - 1)) {
      originalStart--;
      modifiedStart--;
    }
    if (originalStart > 0 || modifiedStart > 0) {
      add(0, originalStart, 0, modifiedStart);
    }

    // Check the trailing whitespace
    var originalEnd = _original.ends[originalIndex];
    var modifiedEnd = _modified.ends[modifiedIndex];
    // Upstream takes both characters from the original line, and so finds other
    // changes than there are. This is `legacy` as it is in VS Code, see
    // port/notes/diff.md.
    while (originalEnd < originalLine.length &&
        modifiedEnd < modifiedLine.length &&
        modifiedEnd < originalLine.length &&
        originalLine.codeUnitAt(originalEnd) ==
            originalLine.codeUnitAt(modifiedEnd)) {
      originalEnd++;
      modifiedEnd++;
    }
    if (originalEnd < originalLine.length ||
        modifiedEnd < modifiedLine.length) {
      add(originalEnd, originalLine.length, modifiedEnd, modifiedLine.length);
    }
  }

  /// Adds the change of whitespace in one line to the change before it when that
  /// ends in the same line or in the one before.
  void _addTrimWhitespaceChange(RangeMapping change) {
    final original = LineRange.fromRangeInclusive(change.originalRange);
    final modified = LineRange.fromRangeInclusive(change.modifiedRange);
    final last = _changes.lastOrNull;
    // Don't merge with inserts/deletes. The lines between two changes are
    // paired, so that both ranges touch or none.
    if (last == null ||
        last.original.isEmpty ||
        last.modified.isEmpty ||
        last.original.endLineNumberExclusive < original.startLineNumber) {
      _changes.add(
        DetailedLineRangeMapping(
          original,
          modified,
          _computeCharChanges ? [change] : null,
        ),
      );
      return;
    }
    _changes.last = DetailedLineRangeMapping(
      last.original.join(original),
      last.modified.join(modified),
      last.innerChanges?..add(change),
    );
  }
}

/// The lines of a text, and where each one begins and ends without the
/// whitespace. An empty one ends where it begins.
class _Lines(final List<String> lines, [_Lines? original]) {
  final Int32List starts = Int32List(lines.length);
  final Int32List ends = Int32List(lines.length);

  /// The lines without the whitespace. Equal ones have the same number, also in
  /// [original].
  late final DiffSequence sequence;

  /// The numbers of the texts, in both.
  final Map<String, int> _numbers = original?._numbers ?? {};

  /// The line that has a number, or -1 when there are several.
  final List<int> _lineOf = [];

  this {
    final elements = Int32List(lines.length);
    final texts = <String>[];
    // Most lines are in the original too, as far from the line before as here.
    // Then nothing has to be found out again.
    var distance = 0;
    for (final (i, line) in lines.indexed) {
      final same = i + distance;
      if (original != null &&
          same >= 0 &&
          same < original.lines.length &&
          original.lines[same] == line) {
        starts[i] = original.starts[same];
        ends[i] = original.ends[same];
        elements[i] = original.sequence.elements[same];
        texts.add(original.sequence.texts![same]);
        continue;
      }
      starts[i] = math.max(firstNonWhitespaceIndex(line), 0);
      ends[i] = lastNonWhitespaceIndex(line) + 1;
      final text = line.substring(starts[i], ends[i]);
      texts.add(text);
      final number = elements[i] = _numbers[text] ??= _numbers.length;
      if (original == null) {
        if (number == _lineOf.length) {
          _lineOf.add(i);
        } else {
          _lineOf[number] = -1;
        }
      } else if (number < original._lineOf.length &&
          original._lineOf[number] >= 0) {
        distance = original._lineOf[number] - i;
      }
    }
    sequence = DiffSequence(elements, texts, lines);
  }
}

/// The characters of the lines from [_startLine] to [_endLine] (exclusive).
/// There is a line break between two lines, unless the whitespace is ignored.
class _Characters(
  final _Lines _lines,
  final int _startLine,
  int endLine, {
  required bool ignoreTrimWhitespace,
}) {
  /// The offset of the first character of each line, and the one after the last.
  final List<int> _offsets = [0];

  /// The index in its line of the first character of each line.
  final List<int> _starts = [];
  late final Int32List codeUnits;

  this {
    final parts = <String>[];
    var length = 0;
    for (var i = _startLine; i < endLine; i++) {
      final line = _lines.lines[i];
      if (ignoreTrimWhitespace) {
        parts.add(line.substring(_lines.starts[i], _lines.ends[i]));
        _starts.add(_lines.starts[i]);
      } else {
        parts.add(i < endLine - 1 ? '$line\n' : line);
        _starts.add(0);
      }
      _offsets.add(length += parts.last.length);
    }
    codeUnits = Int32List.fromList(parts.join().codeUnits);
  }

  int get length => codeUnits.length;

  /// The end of an empty range is after the character before it, which can be in
  /// another line than its start. [Range] puts them in order.
  Range rangeOf(int start, int end) => .fromPositions(
    start == length ? _after(start - 1) : _before(start),
    end == 0 ? _before(0) : _after(end - 1),
  );

  Position _before(int offset) {
    var line = 0;
    while (_offsets[line + 1] <= offset) {
      line++;
    }
    return Position(
      _startLine + line + 1,
      _starts[line] + offset - _offsets[line] + 1,
    );
  }

  Position _after(int offset) {
    final Position(:lineNumber, :column) = _before(offset);
    return codeUnits[offset] == CharCode.lineFeed
        ? Position(lineNumber + 1, 1)
        : Position(lineNumber, column + 1);
  }
}
