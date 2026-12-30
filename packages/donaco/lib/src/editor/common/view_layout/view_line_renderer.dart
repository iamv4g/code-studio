import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart';
import '../../../nls.dart';
import '../config/editor_options.dart';
import '../core/clamped_substring.dart';
import '../core/ranges/offset_range.dart';
import '../model.dart';
import '../tokens/line_tokens.dart';
import 'line_decorations.dart';
import 'line_part.dart';

/// All that decides how a line of the view is drawn. Two equal inputs give the
/// same line.
@immutable
class RenderLineInput({
  /// Whether all characters of the font are of the same width, so that white
  /// space that is shown by signs needs no width of its own.
  required final bool useMonospaceOptimizations,
  required final bool canUseHalfwidthRightwardsArrow,
  required final String lineContent,
  required final bool continuesWithWrappedLine,
  required final bool isBasicAscii,
  required final bool containsRtl,

  /// The length of the indentation that a wrapped line has in front of its text.
  required final int fauxIndentLength,
  required final IViewLineTokens lineTokens,
  required List<LineDecoration> lineDecorations,
  required final int tabSize,

  /// The visible column at the start of the text, behind [fauxIndentLength].
  required final double startVisibleColumn,
  required final double spaceWidth,
  required double middotWidth,
  required double wsmiddotWidth,

  /// How many characters are drawn at most. -1 for all.
  required final int stopRenderingLineAfter,
  required final RenderWhitespace renderWhitespace,
  required final bool renderControlCharacters,
  required final bool fontLigatures,

  /// Only given when [renderWhitespace] is [RenderWhitespace.selection].
  /// They come in any order and can overlap.
  required List<OffsetRange>? selectionsOnLine,
  required final EditorTextDirection? textDirection,
  required final double verticalScrollbarSize,

  /// Whether an empty line has a line break as its text.
  final bool renderNewLineWhenEmpty = false,

  /// Whether a full-width character is drawn in the middle of exactly two
  /// cells.
  final bool useTwoCellFullwidthCharacters = false,
}) {
  /// In their order, see [LineDecoration.compareTo].
  final List<LineDecoration> lineDecorations = lineDecorations.length < 2
      ? lineDecorations
      : (lineDecorations.toList()..sort());

  /// Ordered by their position within the line.
  final List<OffsetRange>? selectionsOnLine =
      selectionsOnLine == null || selectionsOnLine.length < 2
      ? selectionsOnLine
      : (selectionsOnLine.toList()..sort((a, b) => a.start - b.start));

  /// The sign for a space, the one whose width is nearer to that of a space:
  /// U+2E31 - WORD SEPARATOR MIDDLE DOT or U+00B7 - MIDDLE DOT.
  final int renderSpaceCharCode =
      (wsmiddotWidth - spaceWidth).abs() < (middotWidth - spaceWidth).abs()
      ? 0x2E31
      : 0xB7;
  final double renderSpaceWidth =
      (wsmiddotWidth - spaceWidth).abs() < (middotWidth - spaceWidth).abs()
      ? wsmiddotWidth
      : middotWidth;

  bool get isLtr => !containsRtl && textDirection != .rtl;

  /// Finds the parts of the line, each with its text as it is shown.
  RenderedLine render() => lineContent.isEmpty
      ? _renderEmptyLine(this)
      : _LineRenderer(this).render();

  @override
  bool operator ==(Object other) =>
      other is RenderLineInput &&
      useMonospaceOptimizations == other.useMonospaceOptimizations &&
      canUseHalfwidthRightwardsArrow == other.canUseHalfwidthRightwardsArrow &&
      lineContent == other.lineContent &&
      continuesWithWrappedLine == other.continuesWithWrappedLine &&
      isBasicAscii == other.isBasicAscii &&
      containsRtl == other.containsRtl &&
      fauxIndentLength == other.fauxIndentLength &&
      tabSize == other.tabSize &&
      startVisibleColumn == other.startVisibleColumn &&
      spaceWidth == other.spaceWidth &&
      renderSpaceWidth == other.renderSpaceWidth &&
      renderSpaceCharCode == other.renderSpaceCharCode &&
      stopRenderingLineAfter == other.stopRenderingLineAfter &&
      renderWhitespace == other.renderWhitespace &&
      renderControlCharacters == other.renderControlCharacters &&
      fontLigatures == other.fontLigatures &&
      const ListEquality<LineDecoration>().equals(
        lineDecorations,
        other.lineDecorations,
      ) &&
      lineTokens.equals(other.lineTokens) &&
      const ListEquality<OffsetRange>().equals(
        selectionsOnLine,
        other.selectionsOnLine,
      ) &&
      textDirection == other.textDirection &&
      verticalScrollbarSize == other.verticalScrollbarSize &&
      renderNewLineWhenEmpty == other.renderNewLineWhenEmpty &&
      useTwoCellFullwidthCharacters == other.useTwoCellFullwidthCharacters;

  @override
  int get hashCode =>
      Object.hash(lineContent, lineDecorations.length, startVisibleColumn);
}

/// A place in a drawn line: an offset in the text of one of its parts.
@immutable
class const PartPosition(final int partIndex, final int charIndex) {
  @override
  bool operator ==(Object other) =>
      other is PartPosition &&
      partIndex == other.partIndex &&
      charIndex == other.charIndex;

  @override
  int get hashCode => Object.hash(partIndex, charIndex);

  @override
  String toString() => '$partIndex:$charIndex';
}

/// Provides a both direction mapping between a line's character and its rendered
/// position.
class CharacterMapping(final int length) {
  /// The part, the offset in it and the horizontal offset of each character, in
  /// turn.
  final Uint32List _data = Uint32List(3 * length);

  void setColumnInfo(
    int column, {
    required int partIndex,
    required int charIndex,
    required int horizontalOffset,
  }) {
    final i = 3 * (column - 1);
    _data[i] = partIndex;
    _data[i + 1] = charIndex;
    _data[i + 2] = horizontalOffset;
  }

  /// The number of cells before a character.
  int getHorizontalOffset(int column) =>
      // An empty line has not even a place for its end.
      length == 0 ? 0 : _data[3 * (column - 1) + 2];

  PartPosition getPartPosition(int column) => length == 0
      ? const PartPosition(0, 0)
      : _getPosition((column - 1).clamp(0, length - 1));

  PartPosition _getPosition(int index) =>
      PartPosition(_data[3 * index], _data[3 * index + 1]);

  /// The column nearest to [position], in a part whose text has the length
  /// [partLength].
  int getColumn(PartPosition position, int partLength) =>
      _getIndex(position, partLength) + 1;

  int _getIndex(PartPosition position, int partLength) {
    if (length == 0) {
      return 0;
    }
    final PartPosition(:partIndex, :charIndex) = position;
    var min = 0;
    var max = length - 1;
    while (min + 1 < max) {
      final mid = (min + max) >> 1;
      final difference = _data[3 * mid] == partIndex
          ? _data[3 * mid + 1] - charIndex
          : _data[3 * mid] - partIndex;
      if (difference == 0) {
        return mid;
      } else if (difference > 0) {
        max = mid;
      } else {
        min = mid;
      }
    }
    final minPosition = _getPosition(min);
    final maxPosition = _getPosition(max);
    if (minPosition == position) {
      return min;
    }
    if (maxPosition == position) {
      return max;
    }
    // Between two parts the end of the first one counts.
    final maxCharIndex = minPosition.partIndex == maxPosition.partIndex
        ? maxPosition.charIndex
        : partLength;
    return charIndex - minPosition.charIndex <= maxCharIndex - charIndex
        ? min
        : max;
  }

  /// The part, the offset in it and the horizontal offset of each character.
  List<(int, int, int)> inflate() => [
    for (var i = 0; i < _data.length; i += 3)
      (_data[i], _data[i + 1], _data[i + 2]),
  ];
}

/// A part of a drawn line, whose characters all look the same.
class const RenderedPart({
  /// The text as it is shown: a space is U+00A0, a tab as many of them as it is
  /// wide, and white space and control characters may be replaced by signs.
  required final String text,

  /// The names of the styles, with a space between them.
  required final String className,

  /// Whether it has characters that are read from right to left. Its direction
  /// must not reach the parts beside it.
  final bool containsRtl = false,

  /// Set when the part is not as wide as its text.
  final double? width,

  /// Whether it is a single full-width character in the middle of [width].
  final bool isCentered = false,
});

/// A line of the view as it is drawn, without a word on how a view does that.
class const RenderedLine({
  required final List<RenderedPart> parts,
  required final CharacterMapping characterMapping,

  /// How many characters at the end are not in [parts], because the line is too
  /// long.
  final int overflowingCharCount = 0,

  /// Whether something that is not text may stand before or in the text, so that
  /// its places cannot be computed from the width of the characters.
  final bool hasForeignElementsBefore = false,

  /// Whether something that is not text stands behind the text.
  final bool hasForeignElementsAfter = false,

  /// Whether the line is empty and has a line break as its text.
  final bool isNewLine = false,
}) {
  /// What stands behind a line that is too long, or null.
  String? get overflowText => overflowingCharCount == 0
      ? null
      : _kNls.localize('showMore', 'Show more ({0})', [
          _formatCharCount(overflowingCharCount),
        ]);
}

const _kNls = Nls('vs/editor/common/viewLayout/viewLineRenderer');

String _formatCharCount(int count) => switch (count) {
  < 1024 => _kNls.localize('overflow.chars', '{0} chars', [count]),
  < 1024 * 1024 => '${(count / 1024).toStringAsFixed(1)} KB',
  _ => '${(count / 1024 / 1024).toStringAsFixed(1)} MB',
};

RenderedLine _renderEmptyLine(RenderLineInput input) {
  final parts = <RenderedPart>[];
  var beforeCount = 0;
  for (final LineDecoration(:className, :type) in input.lineDecorations) {
    switch (type) {
      case .after:
        parts.add(RenderedPart(text: '', className: className));
      case .before || .widthOnly:
        parts.add(RenderedPart(text: '', className: className));
        beforeCount++;
      case .regular || .regularAffectingLetterSpacing:
        break;
    }
  }
  if (input.lineDecorations.isEmpty) {
    return RenderedLine(
      parts: const [],
      characterMapping: CharacterMapping(0),
      isNewLine: input.renderNewLineWhenEmpty,
    );
  }
  return RenderedLine(
    parts: parts,
    characterMapping: CharacterMapping(1)
      ..setColumnInfo(
        1,
        partIndex: beforeCount,
        charIndex: 0,
        horizontalOffset: 0,
      ),
    hasForeignElementsBefore: beforeCount > 0,
    hasForeignElementsAfter: beforeCount < parts.length,
  );
}

/// Parts that are longer than this are divided. Browsers find the place of a
/// character in a very long part slowly.
/// See https://github.com/microsoft/vscode/issues/6885.
const _kLongPart = 50;

const _kWhitespaceClass = 'mtkw';

/// White space that has a width of its own.
const _kWhitespaceWithWidthClass = 'mtkz';
const _kControlCharacterClass = 'mtkcontrol';
const _kFullWidthClass = 'mtkfullwidth';

class _LineRenderer(final RenderLineInput _input) {
  final String _text = _input.lineContent;

  /// The number of characters that are drawn.
  final int _length =
      _input.stopRenderingLineAfter == -1 ||
          _input.stopRenderingLineAfter >= _input.lineContent.length
      ? _input.lineContent.length
      : _input.stopRenderingLineAfter;

  /// The part of the indentation of a wrapped line that is drawn.
  late final int _fauxIndentLength = math.min(_input.fauxIndentLength, _length);

  RenderedLine render() {
    var hasForeignElementsBefore = false;
    var hasForeignElementsAfter = false;
    for (final LineDecoration(:type) in _input.lineDecorations) {
      switch (type) {
        // Pretend there are foreign elements... although not 100% accurate.
        case .regularAffectingLetterSpacing || .widthOnly || .before:
          hasForeignElementsBefore = true;
        case .after:
          hasForeignElementsAfter = true;
        case .regular:
          break;
      }
    }
    final parts = _resolveParts();
    final mapping = CharacterMapping(_length + 1);
    return RenderedLine(
      parts: _renderParts(
        parts,
        mapping,
        hasForeignElements: hasForeignElementsBefore || hasForeignElementsAfter,
      ),
      characterMapping: mapping,
      overflowingCharCount: _text.length - _length,
      hasForeignElementsBefore: hasForeignElementsBefore,
      hasForeignElementsAfter: hasForeignElementsAfter,
    );
  }

  /// Divides the line where its look changes.
  List<LinePart> _resolveParts() {
    var parts = _getTokenParts();
    if (_input.renderControlCharacters && !_input.isBasicAscii && _length > 0) {
      // Before the decorations, whose parts can be empty. This removes empty
      // ones.
      parts = _extractControlCharacters(parts);
    }
    if (switch (_input.renderWhitespace) {
      .all || .boundary => true,
      .selection => _input.selectionsOnLine != null,
      .trailing => !_input.continuesWithWrappedLine,
      .none => false,
    }) {
      parts = _extractWhitespace(parts);
    }
    if (_input.lineDecorations.isNotEmpty) {
      parts = _applyInlineDecorations(parts);
    }
    parts = _input.containsRtl
        // We can never split RTL text, as it ruins the rendering
        ? _splitLeadingWhitespaceFromRtl(parts)
        : _splitLongParts(parts);
    return _input.useTwoCellFullwidthCharacters
        ? _splitFullWidthCharacters(parts)
        : parts;
  }

  /// The tokens up to the end of what is drawn.
  List<LinePart> _getTokenParts() {
    final RenderLineInput(lineTokens: tokens, containsRtl: lineContainsRtl) =
        _input;
    final result = [
      // The faux indent part of the line should have no token type
      if (_fauxIndentLength > 0)
        LinePart(_fauxIndentLength, '', .none, containsRtl: false),
    ];
    var start = _fauxIndentLength;
    for (var i = 0, count = tokens.count; i < count; i++) {
      final tokenEnd = tokens.getEndOffset(i);
      if (tokenEnd <= _fauxIndentLength) {
        continue;
      }
      final end = math.min(tokenEnd, _length);
      result.add(
        LinePart(
          end,
          tokens.getClassName(i),
          .none,
          containsRtl:
              lineContainsRtl &&
              containsRtl(_text.clampedSubstring(start, end)),
        ),
      );
      if (tokenEnd >= _length) {
        break;
      }
      start = tokenEnd;
    }
    return result;
  }

  /// Gives each control character a part of its own.
  List<LinePart> _extractControlCharacters(List<LinePart> parts) {
    final result = <LinePart>[];
    var lastEnd = 0;
    var offset = 0;
    for (final part in parts) {
      for (; offset < part.endIndex; offset++) {
        if (!_isControlCharacter(_text.codeUnitAt(offset))) {
          continue;
        }
        if (offset > lastEnd) {
          result.add(part._endingAt(offset));
        }
        lastEnd = offset + 1;
        result.add(
          LinePart(
            lastEnd,
            _kControlCharacterClass,
            part.metadata,
            containsRtl: false,
          ),
        );
      }
      if (offset > lastEnd) {
        lastEnd = part.endIndex;
        result.add(part);
      }
    }
    return result;
  }

  /// Puts the white space that is shown by signs into parts of its own.
  ///
  /// In a font without a fixed width each step of the indentation gets one, as
  /// the signs are not as wide as spaces there.
  List<LinePart> _extractWhitespace(List<LinePart> parts) {
    final RenderLineInput(
      :tabSize,
      :renderWhitespace,
      selectionsOnLine: selections,
    ) = _input;
    final onlyBoundary = renderWhitespace == .boundary;
    final onlyTrailing = renderWhitespace == .trailing;
    // A sign that is not as wide as a space needs a part for itself.
    final hasPartForEach = _input.renderSpaceWidth != _input.spaceWidth;

    // Both are -1 in a line that has only white space, so that all of it is
    // behind them.
    final firstNonWhitespace = firstNonWhitespaceIndex(_text);
    final lastNonWhitespace = lastNonWhitespaceIndex(_text);

    final result = <LinePart>[];
    void addWhitespace(int end) {
      for (
        var i = hasPartForEach ? (result.lastOrNull?.endIndex ?? 0) + 1 : end;
        i <= end;
        i++
      ) {
        result.add(
          LinePart(i, _kWhitespaceClass, .whitespace, containsRtl: false),
        );
      }
    }

    var partIndex = 0;
    var part = parts[0];
    var wasInWhitespace = false;
    var selectionIndex = 0;
    var columnInIndent = _input.startVisibleColumn % tabSize;
    for (var i = _fauxIndentLength; i < _length; i++) {
      final charCode = _text.codeUnitAt(i);
      final isOutside = i < firstNonWhitespace || i > lastNonWhitespace;
      var isInWhitespace =
          isOutside ||
          charCode == CharCode.tab ||
          charCode == CharCode.space &&
              (!onlyBoundary ||
                  wasInWhitespace ||
                  i + 1 < _length && _isSpaceOrTab(_text.codeUnitAt(i + 1)));
      if (isInWhitespace && selections != null) {
        while (selectionIndex < selections.length &&
            selections[selectionIndex].endExclusive <= i) {
          selectionIndex++;
        }
        isInWhitespace =
            selectionIndex < selections.length &&
            selections[selectionIndex].start <= i;
      }
      if (onlyTrailing) {
        isInWhitespace = isInWhitespace && i > lastNonWhitespace;
      }
      // To divide a text from right to left might change its order. White space
      // at the start or the end of the line does not.
      if (part.containsRtl && !isOutside) {
        isInWhitespace = false;
      }

      if (wasInWhitespace) {
        if (!isInWhitespace ||
            !_input.useMonospaceOptimizations && columnInIndent >= tabSize) {
          addWhitespace(i);
          columnInIndent %= tabSize;
        }
      } else if (i == part.endIndex ||
          isInWhitespace && i > _fauxIndentLength) {
        result.add(
          LinePart(i, part.type, .none, containsRtl: part.containsRtl),
        );
        columnInIndent %= tabSize;
      }

      if (charCode == CharCode.tab) {
        columnInIndent = tabSize.toDouble();
      } else {
        columnInIndent += isFullWidthCharacter(charCode) ? 2 : 1;
      }
      wasInWhitespace = isInWhitespace;
      while (i == part.endIndex && partIndex + 1 < parts.length) {
        part = parts[++partIndex];
      }
    }

    // A single space at the end of a line that goes on is not at the boundary.
    if (wasInWhitespace &&
        !(onlyBoundary &&
            _input.continuesWithWrappedLine &&
            _endsWithSingleSpace())) {
      addWhitespace(_length);
    } else {
      result.add(
        LinePart(_length, part.type, .none, containsRtl: part.containsRtl),
      );
    }
    return result;
  }

  bool _endsWithSingleSpace() =>
      _text.codeUnitAt(_length - 1) == CharCode.space &&
      (_length == 1 || !_isSpaceOrTab(_text.codeUnitAt(_length - 2)));

  /// Puts the decorations on top of the parts.
  List<LinePart> _applyInlineDecorations(List<LinePart> parts) {
    final segments = normalizeLineDecorations(_text, _input.lineDecorations);
    final result = <LinePart>[];
    var segmentIndex = 0;
    var lastEnd = 0;
    for (final part in parts) {
      while (segmentIndex < segments.length &&
          segments[segmentIndex].startOffset < part.endIndex) {
        final segment = segments[segmentIndex];
        if (segment.startOffset > lastEnd) {
          lastEnd = segment.startOffset;
          result.add(part._endingAt(lastEnd));
        }
        // It ends in this part, or goes on in the next.
        final segmentEnd = segment.endOffset + 1;
        lastEnd = math.min(segmentEnd, part.endIndex);
        result.add(
          LinePart(
            lastEnd,
            '${part.type} ${segment.className}',
            part.metadata | segment.metadata,
            containsRtl: part.containsRtl,
          ),
        );
        if (segmentEnd > part.endIndex) {
          break;
        }
        segmentIndex++;
      }
      if (part.endIndex > lastEnd) {
        lastEnd = part.endIndex;
        result.add(part);
      }
    }
    for (
      final end = parts.last.endIndex;
      segmentIndex < segments.length &&
          segments[segmentIndex].startOffset == end;
      segmentIndex++
    ) {
      final DecorationSegment(:className, :metadata) = segments[segmentIndex];
      result.add(LinePart(lastEnd, className, metadata, containsRtl: false));
    }
    return result;
  }

  List<LinePart> _splitLongParts(List<LinePart> parts) {
    var start = 0;
    var hasLongPart = false;
    for (final LinePart(:endIndex) in parts) {
      if (endIndex - start > _kLongPart) {
        hasLongPart = true;
        break;
      }
      start = endIndex;
    }
    if (!hasLongPart) {
      return parts;
    }
    // Signs that are joined to one, as in a ligature, must stay in one part.
    final onlyAtSpaces = !_input.isBasicAscii || _input.fontLigatures;
    final result = <LinePart>[];
    start = 0;
    for (final part in parts) {
      final end = part.endIndex;
      if (end - start > _kLongPart) {
        if (onlyAtSpaces) {
          var afterSpace = -1;
          for (var i = start; i < end; i++) {
            if (_text.codeUnitAt(i) == CharCode.space) {
              afterSpace = i + 1;
            }
            if (afterSpace != -1 && i - start >= _kLongPart) {
              result.add(part._endingAt(afterSpace));
              start = afterSpace;
              afterSpace = -1;
            }
          }
        } else {
          for (var i = start + _kLongPart; i < end; i += _kLongPart) {
            result.add(part._endingAt(i));
          }
        }
        if (start < end) {
          result.add(part);
        }
      } else {
        result.add(part);
      }
      start = end;
    }
    return result;
  }

  /// Takes the white space at the start of the line out of a text from right to
  /// left.
  List<LinePart> _splitLeadingWhitespaceFromRtl(List<LinePart> parts) {
    if (parts.isEmpty || !parts.first.containsRtl) {
      return parts;
    }
    final first = parts.first;
    final indentLength = firstNonWhitespaceIndex(_text);
    if (indentLength <= 0 || indentLength >= first.endIndex) {
      return parts;
    }
    return [
      LinePart(indentLength, first.type, first.metadata, containsRtl: false),
      ...parts,
    ];
  }

  /// Gives every full-width character a part of its own.
  List<LinePart> _splitFullWidthCharacters(List<LinePart> parts) {
    final result = <LinePart>[];
    var start = 0;
    for (final part in parts) {
      final isEmpty = part.endIndex == start;
      for (var i = start; i < part.endIndex; i++) {
        if (isFullWidthCharacter(_text.codeUnitAt(i))) {
          if (i > start) {
            result.add(part._endingAt(i));
          }
          result.add(part._endingAt(i + 1));
          start = i + 1;
        }
      }
      if (isEmpty || part.endIndex > start) {
        result.add(part);
      }
      start = part.endIndex;
    }
    return result;
  }

  /// Finds the text that each part shows, and writes the place of each
  /// character into [mapping].
  List<RenderedPart> _renderParts(
    List<LinePart> parts,
    CharacterMapping mapping, {
    required bool hasForeignElements,
  }) {
    final RenderLineInput(:tabSize, :spaceWidth, :renderControlCharacters) =
        _input;
    final showsWhitespace = _input.renderWhitespace != .none;
    final buffer = _CharacterBuffer();
    final result = <RenderedPart>[];
    var i = 0;
    var visibleColumn = _input.startVisibleColumn;
    var horizontalOffset = 0;
    var charIndex = 0;
    // The parts before this one that are empty and have something behind them
    var displacement = 0;
    var isEndDefined = false;

    for (var partIndex = 0; partIndex < parts.length; partIndex++) {
      final part = parts[partIndex];
      final LinePart(:endIndex, :type, :isPseudoAfter) = part;
      final isWhitespace = showsWhitespace && part.isWhitespace;
      final isEmptyWithPseudoAfter = i == endIndex && isPseudoAfter;
      final isCentered =
          _input.useTwoCellFullwidthCharacters &&
          !part.containsRtl &&
          i < endIndex &&
          isFullWidthCharacter(_text.codeUnitAt(i));
      final startOffset = horizontalOffset;
      charIndex = 0;
      var hasSurrogates = false;
      buffer.clear();
      // The characters from here on are shown as they are, but not yet written.
      // Most parts consist only of such ones.
      var copyStart = i;

      for (; i < endIndex; i++) {
        mapping.setColumnInfo(
          i + 1,
          partIndex: partIndex - displacement,
          charIndex: charIndex,
          horizontalOffset: horizontalOffset,
        );
        displacement = 0;
        final charCode = _text.codeUnitAt(i);
        if (!isWhitespace &&
            _isShownAsItIs(
              charCode,
              renderControlCharacters: renderControlCharacters,
            )) {
          final width = isFullWidthCharacter(charCode) ? 2 : 1;
          hasSurrogates = hasSurrogates || charCode & 0xF800 == 0xD800;
          charIndex++;
          horizontalOffset += width;
          if (i >= _fauxIndentLength) {
            visibleColumn += width;
          }
          continue;
        }
        if (i > copyStart) {
          buffer.addRange(_text, copyStart, i);
        }
        copyStart = i + 1;
        // How many characters are shown for it, and how many cells they take
        var count = 1;
        var width = 1;
        var columns = 1.0;
        switch (charCode) {
          case CharCode.tab:
            columns = tabSize - visibleColumn % tabSize;
            count = width = columns.toInt();
            if (isWhitespace) {
              columns = width.toDouble();
              // RIGHTWARDS ARROW or HALFWIDTH RIGHTWARDS ARROW
              buffer.add(
                !_input.canUseHalfwidthRightwardsArrow || width > 1
                    ? 0x2192
                    : 0xFFEB,
              );
            }
            for (var j = isWhitespace ? 1 : 0; j < count; j++) {
              buffer.add(CharCode.noBreakSpace);
            }
          case _ when isWhitespace:
            count = 2;
            buffer
              ..add(_input.renderSpaceCharCode)
              // ZERO WIDTH NON-JOINER
              ..add(0x200C);
          case CharCode.space:
            buffer.add(CharCode.noBreakSpace);
          case CharCode.utf8Bom ||
              CharCode.lineSeparator ||
              CharCode.paragraphSeparator ||
              CharCode.nextLine:
            buffer.add(0xFFFD);
          default:
            // A control character
            if (charCode < 32) {
              // See https://unicode-table.com/en/blocks/control-pictures/
              buffer.add(0x2400 + charCode);
            } else if (charCode == 127) {
              buffer.add(0x2421);
            } else {
              final hex = charCode.toRadixString(16).toUpperCase();
              final text = '[U+${hex.padLeft(4, '0')}]';
              buffer.addRange(text, 0, text.length);
              count = width = 8;
              columns = 8;
            }
        }
        charIndex += count;
        horizontalOffset += width;
        if (i >= _fauxIndentLength) {
          visibleColumn += columns;
        }
      }

      final hasWidth =
          isWhitespace &&
          !_input.useMonospaceOptimizations &&
          (type == _kWhitespaceClass || !hasForeignElements);
      if (endIndex > copyStart) {
        buffer.addRange(_text, copyStart, endIndex);
      }
      final text = buffer.toString();
      result.add(
        RenderedPart(
          // UTF-8 has no lone surrogates, so that each becomes a U+FFFD. Flutter
          // would replace the whole part.
          text: hasSurrogates ? utf8.decode(utf8.encode(text)) : text,
          className: hasWidth
              ? _kWhitespaceWithWidthClass
              : isCentered
              ? '$type $_kFullWidthClass'
              : type,
          containsRtl: part.containsRtl,
          width: hasWidth
              ? spaceWidth * (horizontalOffset - startOffset)
              : isCentered
              ? 2 * spaceWidth
              : null,
          isCentered: isCentered,
        ),
      );

      if (isEmptyWithPseudoAfter) {
        displacement++;
      } else {
        displacement = 0;
      }
      if (i >= _length && !isEndDefined && isPseudoAfter) {
        isEndDefined = true;
        mapping.setColumnInfo(
          i + 1,
          partIndex: partIndex,
          charIndex: charIndex,
          horizontalOffset: horizontalOffset,
        );
      }
    }

    if (!isEndDefined) {
      // The end of the line is at the end of the last part, not at the start of
      // a next one.
      mapping.setColumnInfo(
        _length + 1,
        partIndex: math.max(0, parts.length - 1),
        charIndex: charIndex,
        horizontalOffset: horizontalOffset,
      );
    }
    return result;
  }
}

/// The text of a part while it is put together.
///
/// A list of numbers is up to twice as fast on the VM as joined texts, and three
/// times as slow in JavaScript.
class _CharacterBuffer() {
  static const _isWeb = bool.fromEnvironment('dart.library.js_interop');

  Uint16List _characters = Uint16List(_isWeb ? 0 : 64);
  int _length = 0;
  String _joined = '';

  void clear() {
    _length = 0;
    _joined = '';
  }

  void add(int character) {
    if (_isWeb) {
      _joined += String.fromCharCode(character);
      return;
    }
    if (_length == _characters.length) {
      _characters = Uint16List(2 * _length)..setAll(0, _characters);
    }
    _characters[_length++] = character;
  }

  void addRange(String text, int start, int end) {
    if (_isWeb) {
      _joined += text.substring(start, end);
      return;
    }
    for (var i = start; i < end; i++) {
      add(text.codeUnitAt(i));
    }
  }

  @override
  String toString() =>
      _isWeb ? _joined : String.fromCharCodes(_characters, 0, _length);
}

extension on LinePart {
  /// The start of this part.
  LinePart _endingAt(int endIndex) =>
      LinePart(endIndex, type, metadata, containsRtl: this.containsRtl);
}

bool _isSpaceOrTab(int charCode) =>
    charCode == CharCode.space || charCode == CharCode.tab;

/// Whether a character that is not white space is shown by itself.
bool _isShownAsItIs(int charCode, {required bool renderControlCharacters}) =>
    charCode > CharCode.space && charCode < 127 ||
    switch (charCode) {
      CharCode.tab ||
      CharCode.space ||
      CharCode.utf8Bom ||
      CharCode.lineSeparator ||
      CharCode.paragraphSeparator ||
      CharCode.nextLine => false,
      _ => !(renderControlCharacters && _isControlCharacter(charCode)),
    };

bool _isControlCharacter(int charCode) => switch (charCode) {
  < 32 => charCode != CharCode.tab,
  127 => true,
  // Unicode Directional Formatting Characters:
  // ALM, ARABIC LETTER MARK
  0x061C => true,
  // LRM and RLM, LEFT-TO-RIGHT MARK and RIGHT-TO-LEFT MARK
  0x200E || 0x200F => true,
  // LRE, RLE, PDF, LRO and RLO: EMBEDDING, OVERRIDE and what ends them
  >= 0x202A && <= 0x202E => true,
  // LRI, RLI, FSI and PDI: ISOLATE and what ends it
  >= 0x2066 && <= 0x2069 => true,
  _ => false,
};
