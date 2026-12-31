import 'dart:typed_data';

import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart';
import '../config/editor_options.dart';
import '../config/font_info.dart';
import '../core/character_classifier.dart';
import '../model_line_projection_data.dart';
import '../text_model_events.dart';

/// Wraps lines on the assumption that all characters are of the same width,
/// apart from full-width and control characters.
class MonospaceLineBreaksComputerFactory({
  required String breakBeforeCharacters,
  required String breakAfterCharacters,
}) implements ILineBreaksComputerFactory {
  final _classifier = _WrappingCharacterClassifier(
    breakBeforeCharacters,
    breakAfterCharacters,
  );

  new fromOptions(ComputedEditorOptions options)
    : this(
        breakBeforeCharacters: options.get(.wordWrapBreakBeforeCharacters),
        breakAfterCharacters: options.get(.wordWrapBreakAfterCharacters),
      );

  @override
  ILineBreaksComputer createLineBreaksComputer(
    ILineBreaksComputerContext context, {
    required FontInfo fontInfo,
    required int tabSize,
    required int wrappingColumn,
    required WrappingIndent wrappingIndent,
    required WordBreak wordBreak,
    required bool wrapOnEscapedLineFeeds,
    required bool useTwoCellFullwidthCharacters,
  }) => _MonospaceLineBreaksComputer(
    context,
    _classifier,
    fontInfo,
    tabSize: tabSize,
    wrappingColumn: wrappingColumn,
    wrappingIndent: wrappingIndent,
    breaksIdeographs: wordBreak == .normal,
    wrapOnEscapedLineFeeds: wrapOnEscapedLineFeeds,
    useTwoCells: useTwoCellFullwidthCharacters,
  );
}

const _kNone = 0;
const _kBreakBefore = 1;
const _kBreakAfter = 2;

/// For Han and Kana.
const _kBreakIdeographic = 3;

class _WrappingCharacterClassifier(String breakBefore, String breakAfter)
    extends CharacterClassifier {
  this : super(_kNone) {
    for (var i = 0; i < breakBefore.length; i++) {
      set(breakBefore.codeUnitAt(i), _kBreakBefore);
    }
    for (var i = 0; i < breakAfter.length; i++) {
      set(breakAfter.codeUnitAt(i), _kBreakAfter);
    }
  }

  @override
  int get(int charCode) =>
      // 1. CJK Unified Ideographs (0x4E00 -- 0x9FFF)
      // 2. CJK Unified Ideographs Extension A (0x3400 -- 0x4DBF)
      // 3. Hiragana and Katakana (0x3040 -- 0x30FF)
      charCode >= 0x3040 &&
          (charCode <= 0x30FF ||
              charCode >= 0x3400 && charCode <= 0x4DBF ||
              charCode >= 0x4E00 && charCode <= 0x9FFF)
      ? _kBreakIdeographic
      : super.get(charCode);
}

/// Rounds [width] to 24 bits, so that the width of any number of characters is
/// exact. Else a line that is as wide as the window may be a bit too wide.
///
/// The widths that VS Code measures stay as they are: the width of 256
/// characters is a whole number of pixels there.
double _roundWidth(double width) {
  _rounded[0] = width;
  return _rounded[0];
}

/// Always the same list: a computer is made for each edit, and to make a list
/// for each width took a third of the time of a letter on the web.
final _rounded = Float32List(1);

/// Stands for a line that is not of the kind that can be wrapped faster.
const _kNotNarrow = ModelLineProjectionData(
  breakOffsets: [],
  breakOffsetsVisibleColumn: [],
  wrappedTextIndentLength: 0,
);

class _MonospaceLineBreaksComputer(
  final ILineBreaksComputerContext _context,
  final _WrappingCharacterClassifier _classifier,
  FontInfo fontInfo, {
  required final int _tabSize,
  required final int _wrappingColumn,
  required final WrappingIndent _wrappingIndent,
  required final bool _breaksIdeographs,
  required final bool _wrapOnEscapedLineFeeds,
  required bool useTwoCells,
}) implements ILineBreaksComputer {
  final double _fontSize = fontInfo.fontSize;

  /// A font that was not measured yet has no width.
  final bool _isMeasured = fontInfo.typicalHalfwidthCharacterWidth > 0;

  final double _halfwidthPixels = _widthOfColumn(fontInfo);
  final double _tabPixels = _tabSize * _widthOfColumn(fontInfo);

  /// The width of a control character. When using
  /// `editor.renderControlCharacters`, the substitutions are often wide.
  final double _controlPixels = _roundWidth(
    fontInfo.typicalFullwidthCharacterWidth,
  );

  /// The width of a full-width character: exactly two cells when these are
  /// forced into two monospace cells, otherwise the one measured from the font.
  final double _fullwidthPixels = useTwoCells
      ? 2 * _widthOfColumn(fontInfo)
      : _roundWidth(fontInfo.typicalFullwidthCharacterWidth);
  final double _fullwidthColumns = useTwoCells
      ? 2
      : fontInfo.typicalFullwidthCharacterWidth /
            fontInfo.typicalHalfwidthCharacterWidth;

  final List<int> _lineNumbers = [];

  /// Without a measured font any width but 0 will do: no line is wrapped for its
  /// width then, but its columns are counted in this one.
  static double _widthOfColumn(FontInfo fontInfo) =>
      fontInfo.typicalHalfwidthCharacterWidth > 0
      ? _roundWidth(fontInfo.typicalHalfwidthCharacterWidth)
      : 1;

  @override
  void addRequest(
    int lineNumber,
    ModelLineProjectionData? previousLineBreakData,
  ) => _lineNumbers.add(lineNumber);

  @override
  List<ModelLineProjectionData?> finalize() {
    final injected = _context.getInjectedTexts(_lineNumbers);
    final isWrapping = _wrappingColumn != -1;
    if (!isWrapping && injected.isEmpty) {
      return List.filled(_lineNumbers.length, null);
    }
    return [
      for (final lineNumber in _lineNumbers)
        switch (injected[lineNumber]) {
          // The line is shown as it is, so that its text is not needed.
          null when !isWrapping => null,
          final texts => _wrap(
            _context.getLineContent(lineNumber),
            texts ?? const [],
          ),
        },
    ];
  }

  ModelLineProjectionData? _wrap(
    String text,
    List<LineInjectedText> injectedTexts,
  ) {
    final wrapsOnLineFeeds =
        _wrapOnEscapedLineFeeds && text.contains('"') && text.contains(r'\n');
    if (injectedTexts.isEmpty) {
      if (!wrapsOnLineFeeds) {
        final result = _wrapNarrow(text);
        if (!identical(result, _kNotNarrow)) {
          return result;
        }
      }
      return _wrapAny(text, wrapsOnLineFeeds: wrapsOnLineFeeds);
    }
    final injections = [
      for (final LineInjectedText(:column, :options) in injectedTexts)
        LineInjection(column - 1, options),
    ];
    text = LineInjectedText.applyInjectedText(text, injectedTexts);
    return _wrappingColumn == -1 || text.length <= 1
        ? ModelLineProjectionData(
            injections: injections,
            breakOffsets: [text.length],
            // Nobody asks for a column of a line that has no second part.
            breakOffsetsVisibleColumn: const [],
            wrappedTextIndentLength: 0,
          )
        : _wrapAny(
            text,
            injections: injections,
            fixedWidthRanges: LineInjectedText.getFixedWidthInjectedTextRanges(
              injectedTexts,
            ),
            wrapsOnLineFeeds: wrapsOnLineFeeds,
          );
  }

  /// Wraps a line that has only characters of one column behind its
  /// indentation, as nearly all lines have. Returns [_kNotNarrow] for any other.
  ///
  /// Here a column follows from an offset, so that each break is searched
  /// backwards from the first character that does not fit. [_wrapAny] gives the
  /// same.
  ModelLineProjectionData? _wrapNarrow(String text) {
    final length = text.length;
    var indentLength = 0;
    var indentColumns = 0;
    while (indentLength < length) {
      final charCode = text.codeUnitAt(indentLength);
      if (charCode == CharCode.tab) {
        indentColumns = _afterTab(indentColumns);
      } else if (charCode == CharCode.space) {
        indentColumns++;
      } else {
        break;
      }
      indentLength++;
    }
    for (var i = indentLength; i < length; i++) {
      final charCode = text.codeUnitAt(i);
      // From 0x2E80 on some are wide, and some are half of a pair.
      if (charCode < CharCode.space || charCode >= 0x2E80) {
        return _kNotNarrow;
      }
    }
    final tabColumns = indentColumns - indentLength;
    if (length + tabColumns <= _wrappingColumn) {
      return null;
    }
    // The first offset that does not fit
    var end = _wrappingColumn - tabColumns;
    if (end < indentLength) {
      return _kNotNarrow;
    }

    final wrappedIndent = _computeWrappedIndent(indentColumns);
    final wrappedColumns = _wrappingColumn - wrappedIndent;
    // Without a measured font nothing is wrapped, or no character fits behind the
    // indentation.
    if (!_isMeasured || wrappedColumns <= 0) {
      return _kNotNarrow;
    }
    final breakOffsets = <int>[];
    final visibleColumns = <double>[];
    while (end < length) {
      // What is moved to the next line has to fit there.
      final first = end + 1 - wrappedColumns;
      var breakOffset = end;
      var charClass = _classifier.get(text.codeUnitAt(end));
      while (true) {
        if (breakOffset < first) {
          breakOffset = end;
          break;
        }
        if (breakOffset < indentLength) {
          return _kNotNarrow;
        }
        final previousClass = _classifier.get(text.codeUnitAt(breakOffset - 1));
        if (_canBreak(previousClass, text.codeUnitAt(breakOffset), charClass)) {
          break;
        }
        charClass = previousClass;
        breakOffset--;
      }
      breakOffsets.add(breakOffset);
      visibleColumns.add((breakOffset + tabColumns).toDouble());
      end = breakOffset + wrappedColumns;
    }
    breakOffsets.add(length);
    visibleColumns.add((length + tabColumns).toDouble());
    return ModelLineProjectionData(
      breakOffsets: breakOffsets,
      breakOffsetsVisibleColumn: visibleColumns,
      wrappedTextIndentLength: wrappedIndent,
    );
  }

  /// Wraps a line with characters of any width and with injected text.
  ///
  /// The decision is taken in pixels, because injected text can request an
  /// arbitrary width that is no whole number of columns. These widths are all
  /// rounded, so that their sums are exact.
  ///
  /// The visible column only drives the tabs. These have to stay in sync with the
  /// rendering, which does not know the width of injected text, so that it does
  /// not count here. It is kept in pixels too: a wide character need not be a
  /// whole number of columns, and in columns a tab behind it would be inexact.
  ModelLineProjectionData? _wrapAny(
    String text, {
    List<LineInjection> injections = const [],
    List<FixedWidthInjectedTextRange> fixedWidthRanges = const [],
    required bool wrapsOnLineFeeds,
  }) {
    final length = text.length;
    final wrappedIndent = _computeWrappedIndent(
      _indentColumns(
        text,
        end: fixedWidthRanges.firstOrNull?.startOffset ?? length,
      ),
    );
    final wrappedPixels = _limitOf(_wrappingColumn - wrappedIndent);

    final breakOffsets = <int>[];
    final visibleColumns = <double>[];
    var lineStart = 0;
    var lineEndPixels = _limitOf(_wrappingColumn);

    // The last place where a break is good, if this line has one.
    int? breakOffset;
    var breakColumnPixels = 0.0;
    var breakPixels = 0.0;

    var columnPixels = 0.0;
    var pixels = 0.0;
    var previousClass = _kNone;
    var nextRange = 0;
    var next = 0;
    while (next < length) {
      final offset = next;
      var charCode = text.codeUnitAt(offset);
      int charClass;
      double width;
      double? injectedWidth;
      if (nextRange < fixedWidthRanges.length &&
          fixedWidthRanges[nextRange].startOffset == offset) {
        // This is never broken.
        final range = fixedWidthRanges[nextRange++];
        charCode = CharCode.nul;
        charClass = _kNone;
        width = 0;
        for (var i = offset; i < range.endOffset; i++) {
          // An injected text between `\r` and `\n` ends behind [text].
          width += i < length
              ? _widthOf(text.codeUnitAt(i), columnPixels + width)
              : _halfwidthPixels;
        }
        injectedWidth = _roundWidth(range.widthInEm * _fontSize);
        next = range.endOffset;
      } else if (isHighSurrogate(charCode)) {
        // A surrogate pair must always be considered as a single unit, so it is
        // never to be broken
        charClass = _kNone;
        width = 2 * _halfwidthPixels;
        next = offset + 2;
      } else {
        charClass = _classifier.get(charCode);
        width = _widthOf(charCode, columnPixels);
        next = offset + 1;
      }

      final drawnWidth = injectedWidth ?? width;

      // literal \n shall trigger a softwrap
      final wrapsHere =
          wrapsOnLineFeeds && _isAfterEscapedLineFeed(text, offset);
      if (offset > 0 &&
          (wrapsHere || _canBreak(previousClass, charCode, charClass))) {
        breakOffset = offset;
        breakColumnPixels = columnPixels;
        breakPixels = pixels;
      }

      // check if this character goes over the breaking width
      if (offset > 0 && (pixels + drawnWidth > lineEndPixels || wrapsHere)) {
        if (breakOffset == null ||
            pixels + drawnWidth - breakPixels > wrappedPixels) {
          // Cannot break at a good place, must break here
          breakOffset = offset;
          breakColumnPixels = columnPixels;
          breakPixels = pixels;
        }
        // An injected text without characters that is too wide for the line would
        // leave an empty one. Then the break waits.
        if (breakOffset > lineStart) {
          breakOffsets.add(breakOffset);
          visibleColumns.add(breakColumnPixels / _halfwidthPixels);
          lineStart = breakOffset;
          lineEndPixels = breakPixels + wrappedPixels;
          breakOffset = null;
        }
      }

      columnPixels += width;
      pixels += drawnWidth;
      previousClass = charClass;
    }

    if (breakOffsets.isEmpty && injections.isEmpty) {
      return null;
    }
    return ModelLineProjectionData(
      injections: injections,
      breakOffsets: breakOffsets..add(length),
      breakOffsetsVisibleColumn: visibleColumns
        ..add(columnPixels / _halfwidthPixels),
      wrappedTextIndentLength: wrappedIndent,
    );
  }

  /// Where a line of [columns] ends.
  double _limitOf(int columns) =>
      _isMeasured ? columns * _halfwidthPixels : double.infinity;

  /// The width of a character that starts [columnPixels] behind the start of the
  /// line.
  double _widthOf(int charCode, double columnPixels) => charCode == CharCode.tab
      ? _tabPixels - columnPixels % _tabPixels
      : isFullWidthCharacter(charCode)
      ? _fullwidthPixels
      : charCode < CharCode.space
      ? _controlPixels
      : _halfwidthPixels;

  /// The column behind a tab at [column].
  int _afterTab(int column) => column + _tabSize - column % _tabSize;

  /// The columns of the white space at the start of [text], up to [end], or null
  /// for a line that has nothing else.
  int? _indentColumns(String text, {required int end}) {
    var columns = 0;
    for (var i = 0; i < text.length; i++) {
      switch (text.codeUnitAt(i)) {
        case CharCode.tab when i < end:
          columns = _afterTab(columns);
        case CharCode.space when i < end:
          columns++;
        case CharCode.tab || CharCode.space:
          break;
        default:
          return columns;
      }
    }
    return null;
  }

  /// The indentation of the lines that go on, for a line that is indented by
  /// [columns], or has nothing but white space.
  int _computeWrappedIndent(int? columns) {
    if (columns == null) {
      return 0;
    }
    final indent = switch (_wrappingIndent) {
      .none => 0,
      .same => columns,
      .indent => _afterTab(columns),
      .deepIndent => _afterTab(columns) + _tabSize,
    };
    // Force sticking to beginning of line if no character would fit except for
    // the indentation
    return indent + _fullwidthColumns > _wrappingColumn ? 0 : indent;
  }

  /// Kinsoku Shori : Don't break after a leading character, like an open bracket
  /// Kinsoku Shori : Don't break before a trailing character, like a period
  bool _canBreak(int previousClass, int charCode, int charClass) =>
      charCode != CharCode.space &&
      // break at the end of multiple characters that end a word
      (previousClass == _kBreakAfter && charClass != _kBreakAfter ||
          // break at the start of multiple characters that start one
          previousClass != _kBreakBefore && charClass == _kBreakBefore ||
          _breaksIdeographs &&
              (previousClass == _kBreakIdeographic &&
                      charClass != _kBreakAfter ||
                  charClass == _kBreakIdeographic &&
                      previousClass != _kBreakBefore));
}

/// Whether the text before [offset] ends with `\n`, where the backslash is not
/// itself behind another one.
bool _isAfterEscapedLineFeed(String text, int offset) {
  if (offset == 0 || text.codeUnitAt(offset - 1) != CharCode.lowerN) {
    return false;
  }
  var start = offset - 1;
  var isEscape = false;
  while (start > 0 && text.codeUnitAt(start - 1) == CharCode.backslash) {
    start--;
    isEscape = !isEscape;
  }
  // Upstream finds none if there are only backslashes before.
  return start > 0 && isEscape;
}
