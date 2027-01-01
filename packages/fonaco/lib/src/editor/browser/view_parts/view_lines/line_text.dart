import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:donaco/donaco.dart'
    show CharacterSet, EditorFontLigatures, FontInfo;
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show immutable, visibleForTesting;

import '../../config/font_style.dart';
import '../../view/view_part.dart' show kPixelNudge;
import 'glyph_atlas.dart';
import 'painted_baseline.dart';

/// How the characters of a part of a line look.
@immutable
class const PartStyle({
  final Color? color,
  final Color? background,
  final bool isBold = false,
  final bool isItalic = false,
  final bool isUnderlined = false,

  /// If it is not the one of the characters.
  final Color? underlineColor,
  final bool isUnderlineThick = false,
  final bool isStruckThrough = false,

  /// The color of a line around the button behind a line that is too long. Only
  /// that has one.
  final Color? border,

  /// The width of a part that has no text.
  final double emptyWidth = 0,

  /// What is drawn in a part that has no text, with this room at each side of it, in
  /// widths of the size of the font.
  final ({String text, double margin})? placeholder,

  /// Whether it wins against every other class, as `!important` in CSS.
  final bool isImportant = false,
}) {
  /// This style with what [other] adds to it.
  PartStyle merge(PartStyle other) => PartStyle(
    color: other.color ?? color,
    background: other.background ?? background,
    border: other.border ?? border,
    isBold: isBold || other.isBold,
    isItalic: isItalic || other.isItalic,
    isUnderlined: isUnderlined || other.isUnderlined,
    underlineColor: other.underlineColor ?? underlineColor,
    isUnderlineThick: isUnderlineThick || other.isUnderlineThick,
    isStruckThrough: isStruckThrough || other.isStruckThrough,
    emptyWidth: math.max(emptyWidth, other.emptyWidth),
    placeholder: other.placeholder ?? placeholder,
  );

  /// Whether white space can be seen in it.
  bool get _isVisibleSpace =>
      isUnderlined || isStruckThrough || background != null;

  /// Whether white space looks the same in both.
  bool _hasSameSpace(PartStyle other) =>
      !_isVisibleSpace &&
      !other._isVisibleSpace &&
      isBold == other.isBold &&
      isItalic == other.isItalic;

  @override
  bool operator ==(Object other) =>
      other is PartStyle &&
      color == other.color &&
      background == other.background &&
      border == other.border &&
      isBold == other.isBold &&
      isItalic == other.isItalic &&
      isUnderlined == other.isUnderlined &&
      underlineColor == other.underlineColor &&
      isUnderlineThick == other.isUnderlineThick &&
      isStruckThrough == other.isStruckThrough &&
      emptyWidth == other.emptyWidth &&
      placeholder == other.placeholder &&
      isImportant == other.isImportant;

  @override
  int get hashCode => Object.hash(
    color,
    background,
    border,
    isBold,
    isItalic,
    isUnderlined,
    underlineColor,
    isUnderlineThick,
    isStruckThrough,
    emptyWidth,
    placeholder,
    isImportant,
  );
}

/// From where to where something reaches in a line, in pixels.
typedef HorizontalExtent = ({double left, double width});

/// What is known of the widths of texts in one font. When the font changes, or the
/// engine gets another one for it, this begins anew.
class FontWidths() {
  /// How wide a character of ASCII is.
  double? _cell;

  /// Whether all of them are as wide as that.
  final Map<_FontStyle, bool> _hasAsciiCells = {};

  /// Whether these letters are as wide as that.
  final Map<(int letter, _FontStyle), bool> _areCells = {};

  @visibleForTesting
  int get letterCount => _areCells.length;
}

typedef _FontStyle = ({bool isBold, bool isItalic});

/// Makes lines ready to be drawn in one font and with one set of colors.
///
/// This file alone knows how a line is drawn.
class LineTypesetter({
  required final FontInfo font,

  /// The look of characters without a class.
  required final PartStyle _defaultStyle,

  /// What a class adds to it, or null if it does not change the characters.
  required final PartStyle? Function(String className) _styleOf,

  /// Whether all digits are as wide, also in a font that can have others.
  final bool hasTabularDigits = false,

  /// The same object for all with the same font.
  FontWidths? widths,
}) {
  final FontWidths widths = widths ?? FontWidths();
  final Map<String, PartStyle> _styles = {};
  final Map<({PartStyle style, bool isMark}), TextStyle> _textStyles = {};

  /// How far the font reaches up and down from the baseline.
  ///
  /// Some fonts ask for a gap between two lines, such as Monaco. `LineMetrics` has
  /// half of it on each side, a browser leaves it out of a line whose height is
  /// given. The engine does that when nothing is added above and below the text.
  late final ({double ascent, double descent}) _metrics = () {
    final paragraph = _layout(
      const [_Run('0', PartStyle())],
      .ltr,
      heightBehavior: const TextHeightBehavior(
        applyHeightToFirstAscent: false,
        applyHeightToLastDescent: false,
      ),
    );
    final Paragraph(:alphabeticBaseline, :ideographicBaseline) = paragraph;
    paragraph.dispose();
    return (
      ascent: alphabeticBaseline,
      // This one is where the characters end below.
      descent: ideographicBaseline - alphabeticBaseline,
    );
  }();

  /// How far the engine draws a text to the right of where it is put: half of the
  /// space between letters, which a browser puts behind each letter instead.
  late final double _indent = font.letterSpacing / 2;

  /// Whether there is space between letters.
  late final bool _hasSpace = font.letterSpacing != 0;

  /// How far below the top of a line of this height its characters stand.
  ///
  /// That is a whole number of the pixels of the screen, so that all lines are as
  /// sharp, and the one that Chrome takes: it rounds how far the font reaches up and
  /// down, each by itself, and gives the smaller half of what is left to the top.
  ///
  /// [kPixelNudge] comes to it.
  double baselineIn(double lineHeight) {
    final FontInfo(:pixelRatio) = font;
    final (:ascent, :descent) = _metrics;
    // On Windows the engine says 4.499999 for a font that reaches 4.5 pixels down.
    // This is more than such errors, and less than any other place that a size in
    // whole points has from a half.
    double rounded(double value) =>
        (value * pixelRatio + 0.5 + 1e-4).floorToDouble();
    final up = rounded(ascent), down = rounded(descent);
    // 21 points with 1.1 pixels for each are not exactly 23.1.
    final left = lineHeight * pixelRatio - up - down + 1e-6;
    return (up + (left / 2).floorToDouble() + kPixelNudge) / pixelRatio;
  }

  /// What draws plain text, or null if the font joins letters or has space between
  /// them, so that only the engine knows how it looks. Who asks releases it.
  GlyphAtlas? acquireAtlas() =>
      GlyphAtlas.isEnabled &&
          !_hasSpace &&
          font.isMonospace &&
          font.fontFeatureSettings == EditorFontLigatures.off.settings
      ? .acquire(
          font,
          cell: _cell,
          ascent: _metrics.ascent,
          descent: _metrics.descent,
          layout: _layoutWith(
            LineTypesetter(
              font: font,
              defaultStyle: const PartStyle(),
              styleOf: (_) => null,
              hasTabularDigits: hasTabularDigits,
            ),
          ),
        )
      : null;

  /// The atlas can be there for longer than the editor that asked first. So this one
  /// knows no view.
  static Paragraph Function(String text, GlyphStyle look) _layoutWith(
    LineTypesetter typesetter,
  ) =>
      (text, look) => typesetter._layout([
        _Run(
          text,
          PartStyle(
            color: look.color,
            isBold: look.isBold,
            isItalic: look.isItalic,
          ),
        ),
      ], .ltr);

  /// [hasOtherFonts] tells that the places of the characters cannot be computed
  /// from the widths of [font].
  LineText typeset(RenderLineInput input, {required bool hasOtherFonts}) =>
      LineText._(this, input, input.render(), hasOtherFonts: hasOtherFonts);

  /// Draws [text] apart from its line, in another color. [origin] is the upper
  /// left corner of the box, which is [lineHeight] high.
  void paintAlone(
    Canvas canvas,
    Offset origin,
    String text, {
    required String classNames,
    required Color color,
    required double lineHeight,
  }) =>
      LineLabel._(
          this,
          text,
          _getStyle(classNames).merge(PartStyle(color: color)),
        )
        ..paint(canvas, origin, lineHeight: lineHeight)
        ..dispose();

  /// A text that stands apart from the lines and is drawn more than once.
  LineLabel createLabel(String text, {required String classNames}) {
    final PartStyle(
      :color,
      :isBold,
      :isItalic,
      :isUnderlined,
      :isStruckThrough,
    ) = _getStyle(
      classNames,
    );
    return LineLabel._(
      this,
      text,
      PartStyle(
        color: color,
        isBold: isBold,
        isItalic: isItalic,
        isUnderlined: isUnderlined,
        isStruckThrough: isStruckThrough,
      ),
    );
  }

  /// The background of what has these classes.
  Color? backgroundOf(String classNames) => _getStyle(classNames).background;

  PartStyle _getStyle(String classNames) => _styles[classNames] ??= () {
    final added = classNames.split(' ').map(_styleOf).nonNulls.toList();
    return [
      ...added.where((style) => !style.isImportant),
      ...added.where((style) => style.isImportant),
    ].fold(_defaultStyle, (style, added) => style.merge(added));
  }();

  /// The style of characters, or with [isMark] of those without a width.
  TextStyle _getTextStyle(PartStyle style, {required bool isMark}) =>
      _textStyles[(style: style, isMark: isMark)] ??= font.toTextStyle(
        color: style.color,
        background: style.background,
        isBold: style.isBold,
        isItalic: style.isItalic,
        decoration: style.isUnderlined || style.isStruckThrough
            ? .combine([
                if (style.isUnderlined) .underline,
                if (style.isStruckThrough) .lineThrough,
              ])
            : null,
        decorationColor: style.underlineColor,
        decorationThickness: style.isUnderlineThick ? 2 : null,
        hasLetterSpacing: !isMark,
        hasTabularDigits: hasTabularDigits,
      );

  void _addRun(ParagraphBuilder builder, _Run run) {
    void add(String text, {required bool isMark}) => builder
      ..pushStyle(_getTextStyle(run.style, isMark: isMark))
      ..addText(text)
      ..pop();

    if (!_hasSpace) {
      add(run.text, isMark: false);
      return;
    }
    // The engine makes the space also behind what has no width, a browser not.
    run.text.splitMapJoin(
      _marks,
      onMatch: (match) {
        add(match[0]!, isMark: true);
        return '';
      },
      onNonMatch: (text) {
        if (text.isNotEmpty) {
          add(text, isMark: false);
        }
        return '';
      },
    );
  }

  /// How wide [items] are, or null if the engine has to be asked for all of them
  /// together. That is for a monospace font.
  double? _computeWidth(List<_Item> items) {
    var count = 0;
    for (final item in items) {
      if (item is! _Run) {
        return null;
      }
      final _Run(:text, style: PartStyle(:isBold, :isItalic)) = item;
      final style = (isBold: isBold, isItalic: isItalic);
      if (!_hasAsciiCells(style)) {
        return null;
      }
      for (var i = 0; i < text.length; i++) {
        final charCode = text.codeUnitAt(i);
        if (!_asciiSet.has(charCode) &&
            !(_isLetter(charCode) && _isCell(charCode, style))) {
          return null;
        }
      }
      count += text.length;
    }
    return count * _cell;
  }

  static final _ascii = String.fromCharCodes([
    for (var charCode = CharCode.space; charCode < 0x7F; charCode++) charCode,
    CharCode.noBreakSpace,
  ]);
  static final CharacterSet _asciiSet = _ascii.codeUnits.fold(
    CharacterSet(),
    (set, charCode) => set..add(charCode),
  );

  /// Whether it is one of the letters whose width depends on no other one, if the
  /// font is monospace: those of Latin with the marks of Vietnamese, of Greek and
  /// of Cyrillic, each of which is a single character.
  static bool _isLetter(int charCode) =>
      charCode >= 0xC0 &&
          charCode <= 0x24F &&
          charCode != 0xD7 &&
          charCode != 0xF7 ||
      charCode >= 0x1E00 && charCode <= 0x1EFF ||
      charCode >= 0x388 && charCode <= 0x3CE ||
      charCode >= 0x400 && charCode <= 0x45F;

  /// The width of the font itself is not taken: that is rounded, and a line can
  /// have 10000 characters.
  double get _cell => widths._cell ??= _widthOf('xxxx', const PartStyle()) / 4;

  /// Whether the characters of ASCII are as wide as [_cell]. That a font is
  /// monospace is only said by some of them.
  bool _hasAsciiCells(_FontStyle style) =>
      widths._hasAsciiCells[style] ??= _hasCells(_ascii, style);

  /// Whether [letter] is as wide as [_cell]. It is measured between others: the
  /// engine can take one that the font lacks from another font, and what is beside
  /// it, too.
  bool _isCell(int letter, _FontStyle style) =>
      widths._areCells[(letter, style)] ??= () {
        final it = String.fromCharCode(letter);
        return _hasCells('x$it${it}x', style);
      }();

  /// Whether [text] takes its cells. At some sizes the engine gives a character a
  /// little more or less than another one of the same width in the font: with less
  /// than 0.0001 pixels for each, 10000 of them are less than one pixel off.
  bool _hasCells(String text, _FontStyle style) {
    final (:isBold, :isItalic) = style;
    final width = _widthOf(text, PartStyle(isBold: isBold, isItalic: isItalic));
    return ((width / text.length - _cell) * 1e4).truncate() == 0;
  }

  double _widthOf(String text, PartStyle look) {
    final paragraph = _layout([_Run(text, look)], .ltr);
    final width = paragraph.maxIntrinsicWidth;
    paragraph.dispose();
    return width;
  }

  /// How wide a part without a text is, by its style.
  final Map<PartStyle, double> _emptyWidths = {};

  _Gap _createGap(PartStyle style) {
    final placeholder = style.placeholder;
    if (placeholder == null) return _Gap(style.emptyWidth);
    final run = _Run(placeholder.text, style);
    final width = _emptyWidths[style] ??= () {
      final paragraph = _layout([run], .ltr);
      final width = paragraph.maxIntrinsicWidth;
      paragraph.dispose();
      return math.max(
        style.emptyWidth,
        width + 2 * placeholder.margin * font.fontSize,
      );
    }();
    return _Gap(
      width,
      content: (run: run, isCentered: true),
      isPlaceholder: true,
    );
  }

  Paragraph _layout(
    List<_Item> items,
    TextDirection direction, {
    TextHeightBehavior? heightBehavior,
  }) {
    final builder = ParagraphBuilder(
      ParagraphStyle(
        // The width has no end, so that nothing can be at the right side.
        textAlign: .left,
        textDirection: direction,
        textHeightBehavior: heightBehavior,
      ),
    );
    for (final item in items) {
      switch (item) {
        case final _Run run:
          _addRun(builder, run);
        case _Gap(:final width):
          builder.addPlaceholder(
            width,
            1,
            .baseline,
            baseline: TextBaseline.alphabetic,
          );
      }
    }
    return builder.build()
      ..layout(const ParagraphConstraints(width: .infinity));
  }
}

/// A line that is ready to be drawn, with the places of its characters.
class LineText._(
  final LineTypesetter _typesetter,
  final RenderLineInput _input,
  RenderedLine line, {
  required bool hasOtherFonts,
}) {
  final CharacterMapping _mapping = line.characterMapping;

  /// Whether the characters of the font are cells of one width.
  final bool _isMonospace = !hasOtherFonts && _input.useMonospaceOptimizations;

  /// Whether each character is as many cells wide as [_mapping] says, so that
  /// nothing has to be measured.
  final bool _isGrid =
      !hasOtherFonts &&
      _input.useMonospaceOptimizations &&
      _input.isBasicAscii &&
      _input.isLtr &&
      !line.hasForeignElementsBefore &&
      !line.hasForeignElementsAfter;

  final _Pieces _all = _Pieces.of(_typesetter, _input, line);

  /// What stands behind a line that is too long.
  final _OverflowButton? _overflow = switch (line.overflowText) {
    null => null,
    final text => _OverflowButton(
      _typesetter,
      text,
      _typesetter._getStyle('mtkoverflow'),
    ),
  };

  TextDirection get _direction => _input.textDirection == .rtl ? .rtl : .ltr;

  /// How many pieces have their place. The first is at the start.
  int _placedCount = 1;

  /// Whether [width] needs no layout, or only that of what is drawn anyway.
  bool get isWidthKnown => _isGrid || _placedCount >= _all.pieces.length;

  double get width => _textWidth + (_overflow?.width ?? 0);

  /// Where the text begins. In a line from right to left the button is on its left
  /// side.
  double get _start => _direction == .rtl ? _overflow?.width ?? 0 : 0;

  /// Takes over the widths of the pieces that are in [old] too, before and behind
  /// what has changed. They need no layout then.
  void reuseWidths(LineText old) {
    final pieces = _all.pieces;
    if (_isGrid ||
        pieces.length < 2 ||
        _typesetter.widths != old._typesetter.widths) {
      return;
    }
    final others = old._all.pieces;
    final count = math.min(pieces.length, others.length);
    var start = 0;
    while (start < count && pieces[start].reuseWidth(others[start])) {
      start++;
    }
    for (
      var i = 1;
      i <= count - start &&
          pieces[pieces.length - i].reuseWidth(others[others.length - i]);
      i++
    ) {}
    _place(0);
  }

  /// Finds the widths that can be added up from those of the letters.
  void computeWidths() {
    final pieces = _all.pieces;
    if (_isGrid || !_isMonospace || pieces.length < 2) {
      return;
    }
    for (final piece in pieces) {
      piece._width ??= _typesetter._computeWidth(piece.items);
    }
    _place(0);
  }

  /// The texts of the pieces, each divided where the look changes. Room without
  /// a text is `\uFFFC`, as in the engine, or empty if it has no width.
  @visibleForTesting
  List<List<String>> get texts => [
    for (final piece in _all.pieces)
      [
        for (final item in piece.items)
          switch (item) {
            _Run(:final text) => text,
            _Gap(width: 0) => '',
            _Gap() => '\uFFFC',
          },
      ],
  ];

  /// Of which pieces the width is known.
  @visibleForTesting
  List<int> get measured => [
    for (final (i, piece) in _all.pieces.indexed)
      if (piece._width != null) i,
  ];

  /// Which pieces have what an atlas needs now.
  @visibleForTesting
  List<int> get withGrid => [
    for (final (i, piece) in _all.pieces.indexed)
      if (piece._grid != null) i,
  ];

  /// Which pieces are laid out now.
  @visibleForTesting
  List<int> get laidOut => [
    for (final (i, piece) in _all.pieces.indexed)
      if (piece._paragraph != null) i,
  ];

  /// Where the pieces are whose place is known.
  @visibleForTesting
  Iterable<double> get lefts =>
      _all.pieces.take(_placedCount).map((piece) => piece.left);

  /// Of which pieces there is a picture now.
  @visibleForTesting
  List<int> get recorded => [
    for (final (i, piece) in _all.pieces.indexed)
      if (piece._picture != null) i,
  ];

  double get _textWidth {
    if (_isGrid) {
      return _computeLeft(_mapping.length);
    }
    final pieces = _all.pieces;
    if (pieces.length > 1) {
      // What is only measured is not kept.
      for (final piece in pieces) {
        final wasLaidOut = piece._paragraph != null;
        piece.widthWith(this);
        if (!wasLaidOut && piece._paragraph != null) {
          piece.dispose();
        }
      }
    }
    // All widths are known now.
    _place(0);
    return switch (_all.pieces.lastOrNull) {
      null => 0,
      final piece => piece.left + piece.widthWith(this),
    };
  }

  /// Whether a [PartStyle.placeholder] behind the text of the line is at [left].
  bool hasPlaceholderAt(double left) {
    final pieces = _all.pieces;
    if (pieces.isEmpty || pieces.last.items.lastOrNull is! _Gap) return false;
    // How far it is from where the line ends
    var rest = _direction == .ltr ? _textWidth - left : left - _start;
    for (final item in pieces.last.items.reversed) {
      if (item is! _Gap || rest <= 0) return false;
      if (rest <= item.width) return item.isPlaceholder;
      rest -= item.width;
    }
    return false;
  }

  double _computeLeft(int column) =>
      _input.spaceWidth * _mapping.getHorizontalOffset(column);

  /// Finds the place of the pieces up to [index], for which those before them
  /// have to be measured, and of those behind that need no measuring.
  void _place(int index) {
    final pieces = _all.pieces;
    bool isFree(int index) =>
        index < pieces.length &&
        pieces[index - 1]._width != null &&
        // With the last one all that is missing would be its width, for which it
        // would be laid out without being in view.
        (index < pieces.length - 1 || pieces[index]._width != null);
    for (; _placedCount <= index || isFree(_placedCount); _placedCount++) {
      final piece = pieces[_placedCount];
      final previous = pieces[_placedCount - 1];
      if (_isGrid) {
        // Not from a column: a piece can begin inside a tab, which is several
        // cells but one column.
        piece
          ..firstCell = previous.firstCell + previous.cellCount
          ..left = _input.spaceWidth * piece.firstCell;
      } else {
        piece.left = previous.left + previous.widthWith(this);
      }
    }
  }

  /// Where a cursor stands that is in front of the character at [column].
  double getLeft(int column) {
    if (_isGrid) {
      return _computeLeft(column);
    }
    final (:offset, :inGap) = _find(column);
    final indent = _input.fauxIndentLength;
    if (_input.isLtr && indent > 0 && column == indent + 1) {
      // An accent whose letter is on the line above is one character with the
      // indentation before it, but the text begins behind that.
      return _leftAt(offset - 1, isBehind: true);
    }
    if (_input.isLtr) {
      return _leftAt(offset) + (inGap ?? 0);
    }
    if (inGap != null) {
      return _slice(offset, inGap, inGap).left;
    }
    if (_mapping.getPartPosition(column).charIndex == 0) {
      return _leftAt(offset);
    }
    final behind = _leftAt(offset - 1, isBehind: true);
    // Behind the last character may be a mark that ends its direction.
    if (column >= _mapping.length) {
      return behind;
    }
    // Where the direction changes there are two places, and a joined character has
    // none inside. Upstream takes what is on the left.
    return math.min(behind, _leftAt(offset));
  }

  /// The column up to [lastColumn] whose cursor is nearest to [left].
  int getColumnAt(double left, {required int lastColumn}) {
    if (_isGrid) {
      // None has to be laid out.
      final behind = _firstColumn(
        lastColumn,
        (column) => _computeLeft(column) >= left,
      );
      return behind > 1 &&
              left - _computeLeft(behind - 1) <= _computeLeft(behind) - left
          ? behind - 1
          : behind;
    }
    if (_all.pieces.isEmpty) {
      return 1;
    }
    final (:start, :end) = charactersAt(left);
    int columnAt(int offset) =>
        _firstColumn(lastColumn, (column) => _find(column).offset >= offset);
    // A tab is drawn as several characters, but is one column.
    final first = math.max(
      math.min(columnAt(start), columnAt(start + 1) - 1),
      1,
    );
    final last = columnAt(end);
    var nearest = first;
    var distance = (getLeft(first) - left).abs();
    for (var column = first + 1; column <= last; column++) {
      if ((getLeft(column) - left).abs() case final it when it < distance) {
        nearest = column;
        distance = it;
      }
    }
    return nearest;
  }

  /// From where to where the character nearest to [left] is in the shown text, or
  /// all of its piece when the engine does not tell.
  @visibleForTesting
  ({int start, int end}) charactersAt(double left) {
    final pieces = _all.pieces;
    var index = 0;
    // Those behind it are not laid out.
    while (index + 1 < pieces.length) {
      _place(index + 1);
      if (pieces[index + 1].left > left) {
        break;
      }
      index++;
    }
    final piece = pieces[index];
    final place = left - _start - piece.left + piece.indentWith(this);
    final glyph = piece
        .paragraphWith(this)
        .getClosestGlyphInfoForOffset(Offset(place, 0));
    // The engine parts some characters with several accents, and then gives the one
    // in front of them.
    if (glyph == null ||
        place < glyph.graphemeClusterLayoutBounds.left ||
        place > glyph.graphemeClusterLayoutBounds.right) {
      return (start: piece.start, end: piece.end);
    }
    final TextRange(:start, :end) = glyph.graphemeClusterCodeUnitRange;
    return (start: piece.start + start, end: piece.start + end);
  }

  /// The first column for which [isBehind] is true, as for all that follow it, or
  /// [lastColumn].
  static int _firstColumn(int lastColumn, bool Function(int column) isBehind) {
    var first = 1;
    var last = lastColumn;
    while (first < last) {
      final middle = (first + last) >> 1;
      if (isBehind(middle)) {
        last = middle;
      } else {
        first = middle + 1;
      }
    }
    return first;
  }

  /// Where the character at [column] is in the shown text. A gap is one place of
  /// it, but can be several columns wide: then it is that far into the gap.
  ({int offset, double? inGap}) _find(int column) {
    final PartPosition(:partIndex, :charIndex) = _mapping.getPartPosition(
      column,
    );
    final start = _all.partStarts[partIndex];
    return _all.gapParts.contains(partIndex)
        ? (
            offset: start,
            inGap:
                _computeLeft(column) -
                _computeLeft(_mapping.getColumn(PartPosition(partIndex, 0), 1)),
          )
        : (offset: start + charIndex, inGap: null);
  }

  /// What is between [from] and [to] of the gap at [offset], or behind [from], in
  /// a line that is one piece. It runs in the direction of the line.
  HorizontalExtent _slice(int offset, double from, [double? to]) {
    final TextBox(:left, :right) = _all.pieces.single
        .paragraphWith(this)
        .getBoxesForRange(offset, offset + 1)
        .single;
    final start = _start - _all.pieces.single.indentWith(this);
    final end = to ?? right - left;
    return (
      left: start + (_direction == .rtl ? right - end : left + from),
      width: end - from,
    );
  }

  /// The places of the characters from [startColumn] to [endColumn]. There are
  /// several where the direction changes.
  List<HorizontalExtent> getExtents(int startColumn, int endColumn) {
    if (_input.isLtr || startColumn == endColumn) {
      final left = getLeft(startColumn);
      return [(left: left, width: getLeft(endColumn) - left)];
    }
    final from = _find(startColumn);
    final to = _find(endColumn);
    if (from.offset == to.offset) {
      return switch ((from.inGap, to.inGap)) {
        (final start?, final end?) => [_slice(from.offset, start, end)],
        _ => [(left: getLeft(startColumn), width: 0)],
      };
    }
    final start = _start - _all.pieces.single.indentWith(this);
    // Such a line has one piece.
    final paragraph = _all.pieces.single.paragraphWith(this);
    TextRange characterAt(int offset) =>
        paragraph.getGlyphInfoAt(offset)!.graphemeClusterCodeUnitRange;
    // The engine has no box for a part of a joined character, a browser that of
    // the whole one.
    final boxes = paragraph.getBoxesForRange(
      from.inGap == null ? characterAt(from.offset).start : from.offset + 1,
      characterAt(to.offset - 1).end,
    );
    final extents = joinExtents([
      if (from.inGap case final inGap?) _slice(from.offset, inGap),
      for (final TextBox(:left, :right) in boxes)
        // It gives one without a width where the direction changes.
        if (left < right) (left: start + left, width: right - left),
      if (to.inGap case final end? when end != 0) _slice(to.offset, 0, end),
    ]);
    // A part of a joined character has no box.
    return extents.isEmpty ? [(left: getLeft(startColumn), width: 0)] : extents;
  }

  /// Sorts them, and makes one of those with less than a pixel between them.
  @visibleForTesting
  static List<HorizontalExtent> joinExtents(List<HorizontalExtent> extents) {
    extents.sort((a, b) => a.left.compareTo(b.left));
    final result = <HorizontalExtent>[];
    for (final extent in extents) {
      if (result.lastOrNull case final last?
          when last.left + last.width + 0.9 >= extent.left) {
        result.last = (
          left: last.left,
          width: math.max(last.width, extent.left + extent.width - last.left),
        );
      } else {
        result.add(extent);
      }
    }
    return result;
  }

  /// The place in front of the character at [offset] of the shown text, or behind
  /// it.
  double _leftAt(int offset, {bool isBehind = false}) {
    final pieces = _all.pieces;
    if (pieces.isEmpty) {
      return 0;
    }
    var index = 0;
    while (index + 1 < pieces.length && pieces[index].end <= offset) {
      index++;
    }
    _place(index);
    final piece = pieces[index];
    if (_input.isLtr && !isBehind && offset == piece.start) {
      return piece.left;
    }
    final isEnd = isBehind || offset >= piece.end;
    final GlyphInfo(
      graphemeClusterLayoutBounds: bounds,
      :writingDirection,
    ) = piece
        .paragraphWith(this)
        .getGlyphInfoAt(math.min(offset, piece.end - 1) - piece.start)!;
    return _start +
        piece.left -
        piece.indentWith(this) +
        (isEnd == (writingDirection == .ltr) ? bounds.right : bounds.left);
  }

  /// Draws what is between [from] and [to] of the line, whose start is at
  /// [origin], on the line on which its characters stand.
  void paint(
    Canvas canvas,
    Offset origin, {
    required double from,
    required double to,
    GlyphAtlas? atlas,
  }) {
    final pieces = _all.pieces;
    for (var i = 0; i < pieces.length; i++) {
      _place(i);
      final piece = pieces[i];
      if (piece.left >= to) {
        break;
      }
      if (i + 1 < pieces.length) {
        _place(i + 1);
        if (pieces[i + 1].left <= from) {
          continue;
        }
      }
      final place = origin.translate(_start + piece.left, 0);
      // In a draft what is ready comes as it will stay: to draw all of a page for the
      // first time in one picture takes as long as two.
      if (atlas != null && !(atlas.isDraft && piece._picture != null)) {
        if (piece.gridWith(this) case final grid? when atlas.add(grid, place)) {
          if (!atlas.isDraft) {
            piece.sparePicture();
          }
          continue;
        }
      }
      atlas?.drawAdded();
      piece.paint(canvas, place, this);
    }
    if (_overflow case final overflow?) {
      if (!isWidthKnown) {
        return;
      }
      final left = _direction == .rtl ? 0.0 : _textWidth;
      if (left < to) {
        atlas?.drawAdded();
        overflow.paint(canvas, origin.translate(left, 0));
      }
    }
  }

  /// Makes the paragraphs between [from] and [to] as long as [mayGoOn] says so. Returns
  /// whether all are there.
  bool prepareParagraphs({
    required double from,
    required double to,
    required bool Function() mayGoOn,
  }) {
    final pieces = _all.pieces;
    for (var i = 0; i < pieces.length; i++) {
      _place(i);
      final piece = pieces[i];
      if (piece.left >= to) {
        break;
      }
      if (i + 1 < pieces.length) {
        _place(i + 1);
        if (pieces[i + 1].left <= from) {
          continue;
        }
      }
      if (piece._picture == null) {
        if (!mayGoOn()) {
          return false;
        }
        piece.prepare(this);
      }
    }
    return true;
  }

  /// Lets go what is far from [from] and [to]. It is made again when it is
  /// needed.
  void release({required double from, required double to}) {
    final pieces = _all.pieces;
    if (pieces.length < 2) {
      return;
    }
    final margin = to - from;
    for (var i = 0; i < _placedCount; i++) {
      final right = i + 1 < _placedCount ? pieces[i + 1].left : double.infinity;
      if (right < from - margin || pieces[i].left > to + margin) {
        pieces[i].dispose();
      }
    }
  }

  void dispose() {
    for (final piece in _all.pieces) {
      piece.dispose();
    }
    _overflow?.dispose();
  }
}

sealed class const _Item();

/// Characters that look the same.
class const _Run(final String text, final PartStyle style) extends _Item;

const _kZeroWidthNonJoiner = 0x200C;

/// Characters that are never seen and have no width: that one, a soft hyphen, and
/// the marks of the direction. A mark that is drawn on its letter, or that joins
/// emojis, is not among them, as the engine has to lay it out together with them.
final RegExp _marks = RegExp(
  r'[\u00AD\u061C\u200B\u200C\u200E\u200F\u202A-\u202E'
  r'\u2060-\u2064\u2066-\u2069\uFEFF]+',
);

/// Room of a given width. It takes one place in the text of a paragraph.
class const _Gap(
  final double width, {

  /// What is drawn in it.
  final ({_Run run, bool isCentered})? content,

  /// Whether it is the [PartStyle.placeholder] of a part without a text.
  final bool isPlaceholder = false,
}) extends _Item;

/// A part of the shown text that is laid out by itself.
class _Piece(final int start) {
  final List<_Item> items = [];
  int end = start;
  double left = 0;

  /// How many cells are before it. Only a line whose characters are all as wide
  /// asks for it.
  int firstCell = 0;
  double? _width;
  double? _indent;
  Paragraph? _paragraph;

  bool _isDrawn = false;

  /// What [paint] draws, kept until the line changes or is out of view.
  Picture? _picture;

  /// Each character takes one, but the one behind the sign for a space has no
  /// width.
  int get cellCount {
    var count = 0;
    for (final item in items) {
      if (item case _Run(:final text)) {
        for (var i = 0; i < text.length; i++) {
          if (text.codeUnitAt(i) != _kZeroWidthNonJoiner) {
            count++;
          }
        }
      }
    }
    return count;
  }

  // The longest line would leave out the space at its end.
  double widthWith(LineText line) =>
      _width ??= paragraphWith(line).maxIntrinsicWidth;

  /// Takes over the width of [old] if that is the same, and returns whether it is.
  bool reuseWidth(_Piece old) {
    if (!_hasSameCharacters(old)) {
      return false;
    }
    _width = old._width;
    return true;
  }

  /// Whether both have the same characters in the same fonts. Their colors do not
  /// matter: the engine joins letters also where the color changes.
  bool _hasSameCharacters(_Piece other) {
    final others = other.items;
    var (i, j) = (0, 0);
    // How much of the runs there is compared
    var (start, otherStart) = (0, 0);
    while (i < items.length && j < others.length) {
      switch ((items[i], others[j])) {
        case (_Gap(:final width), _Gap(width: final otherWidth)):
          if (width != otherWidth) {
            return false;
          }
          i++;
          j++;
        case (
          _Run(:final text, :final style),
          _Run(text: final otherText, style: final otherStyle),
        ):
          final length = math.min(
            text.length - start,
            otherText.length - otherStart,
          );
          if (style.isBold != otherStyle.isBold ||
              style.isItalic != otherStyle.isItalic ||
              !otherText.startsWith(
                text.substring(start, start + length),
                otherStart,
              )) {
            return false;
          }
          start += length;
          if (start == text.length) {
            i++;
            start = 0;
          }
          otherStart += length;
          if (otherStart == otherText.length) {
            j++;
            otherStart = 0;
          }
        default:
          return false;
      }
    }
    return i == items.length && j == others.length;
  }

  /// How far right the engine puts its start. That is nothing if the first
  /// character is a mark without a width.
  double indentWith(LineText line) => _indent ??= line._typesetter._hasSpace
      ? paragraphWith(line)
            .getBoxesForRange(0, end)
            .map((box) => box.left)
            .reduce(math.min)
      : 0;

  GridGlyphs? _grid;
  bool _hasGrid = true;

  /// The characters as those of an atlas, or null if one of them is not a cell with a
  /// look of its own.
  GridGlyphs? gridWith(LineText line) {
    if (_grid case final grid?) {
      return grid;
    }
    if (!_hasGrid) {
      return null;
    }
    _hasGrid =
        line._isMonospace &&
        line._input.isLtr &&
        line._typesetter._computeWidth(items) != null &&
        items.every(
          (item) =>
              item is _Run &&
              !item.style._isVisibleSpace &&
              item.style.emptyWidth == 0,
        );
    if (_hasGrid) {
      _grid = GridGlyphs([
        for (final item in items)
          if (item case _Run(:final text, :final style))
            (
              text,
              (
                color: style.color,
                isBold: style.isBold,
                isItalic: style.isItalic,
              ),
            ),
      ]);
    }
    return _grid;
  }

  /// The paragraph, to find places in it.
  Paragraph paragraphWith(LineText line) {
    _isMeasured = true;
    return _paragraphOf(line);
  }

  bool _isMeasured = false;

  Paragraph _paragraphOf(LineText line) =>
      _paragraph ??= line._typesetter._layout(items, line._direction);

  void paint(Canvas canvas, Offset origin, LineText line) {
    canvas
      ..save()
      ..translate(origin.dx, origin.dy);
    // To draw a paragraph costs time for each of its runs, to draw a picture of it
    // does not. A picture is made for what is drawn a second time: most lines while
    // someone types, but none while they scroll by pages.
    if (_isDrawn) {
      canvas.drawPicture(_picture ??= _record(line));
    } else {
      _isDrawn = true;
      _draw(canvas, line);
    }
    canvas.restore();
  }

  /// Does the work of [paint] ahead.
  void prepare(LineText line) {
    _isDrawn = true;
    _picture ??= _record(line);
  }

  Picture _record(LineText line) {
    final recorder = PictureRecorder();
    _draw(Canvas(recorder), line);
    return recorder.endRecording();
  }

  /// Draws the piece with its baseline at 0.
  void _draw(Canvas canvas, LineText line) {
    final typesetter = line._typesetter;
    final paragraph = _paragraphOf(line);
    canvas.drawParagraph(
      paragraph,
      Offset(-indentWith(line), -paragraph.paintedBaseline),
    );
    final gaps = [
      for (final item in items)
        if (item is _Gap) item,
    ];
    if (gaps.any((gap) => gap.content != null)) {
      final boxes = paragraph.getBoxesForPlaceholders();
      for (final (i, _Gap(:width, :content)) in gaps.indexed) {
        if (content == null) {
          continue;
        }
        final text = typesetter._layout([content.run], .ltr);
        final indent = content.isCentered
            ? (width - text.maxIntrinsicWidth) / 2
            : 0.0;
        canvas.drawParagraph(
          text,
          Offset(
            boxes[i].left + indent - indentWith(line) - typesetter._indent,
            -text.paintedBaseline,
          ),
        );
        text.dispose();
      }
    }
  }

  /// Lets go of what only [paint] needs, most likely not again. A paragraph that was
  /// asked for places is asked for them in each picture, such as by a selection.
  void sparePicture() {
    if (!_isMeasured) {
      _paragraph?.dispose();
      _paragraph = null;
    }
    _picture?.dispose();
    _picture = null;
    _isDrawn = false;
  }

  void dispose() {
    _isMeasured = false;
    sparePicture();
    _grid = null;
  }
}

/// The button behind a line that is too long, which says how much is left out.
class _OverflowButton(
  final LineTypesetter _typesetter,
  String text,
  final PartStyle _style,
) {
  static const _borderWidth = 1.0;

  /// Between the text and the outside of the border.
  static const _margin = 4 + _borderWidth;

  final Paragraph _paragraph = _typesetter._layout([
    _Run(
      text,
      PartStyle(
        color: _style.color,
        isBold: _style.isBold,
        isItalic: _style.isItalic,
      ),
    ),
  ], .ltr);

  double get width => _paragraph.maxIntrinsicWidth + 2 * _margin;

  /// It is higher than the text and may reach into the lines around it. The text
  /// counts with whole pixels, as in a browser, so that the border is sharp.
  void paint(Canvas canvas, Offset origin) {
    final (:ascent, :descent) = _typesetter._metrics;
    final box = Rect.fromLTRB(
      origin.dx,
      origin.dy - ascent.roundToDouble() - _margin,
      origin.dx + width,
      origin.dy + descent.roundToDouble() + _margin,
    );
    if (_style.background case final background?) {
      canvas.drawRRect(
        .fromRectAndRadius(box, const .circular(2)),
        Paint()..color = background,
      );
    }
    if (_style.border case final border?) {
      canvas.drawRRect(
        .fromRectAndRadius(
          box.deflate(_borderWidth / 2),
          const .circular(2 - _borderWidth / 2),
        ),
        Paint()
          ..color = border
          ..style = .stroke
          ..strokeWidth = _borderWidth,
      );
    }
    canvas.drawParagraph(
      _paragraph,
      origin.translate(
        _margin - _typesetter._indent,
        -_paragraph.paintedBaseline,
      ),
    );
  }

  void dispose() => _paragraph.dispose();
}

/// A text apart from the lines, such as the number of one.
class LineLabel._(
  final LineTypesetter _typesetter,
  String text,
  PartStyle style,
) {
  final Paragraph _paragraph = _typesetter._layout([_Run(text, style)], .ltr);

  /// With the space behind the last letter, as in a browser.
  double get width => _paragraph.maxIntrinsicWidth;

  /// Draws it into a line whose upper left corner is [origin].
  void paint(Canvas canvas, Offset origin, {required double lineHeight}) =>
      canvas.drawParagraph(
        _paragraph,
        origin.translate(
          -_typesetter._indent,
          _typesetter.baselineIn(lineHeight) - _paragraph.paintedBaseline,
        ),
      );

  void dispose() => _paragraph.dispose();
}

/// From this length on a piece ends where the text can be divided.
const _kPieceLength = 200;

/// From this length on it also ends where that could change its look, in a font
/// that joins a letter with the sign beside it.
const _kLongPieceLength = 2 * _kPieceLength;

/// From this length on it ends between any two signs, even if the font joins them.
///
/// The engine adds up the widths of the characters with a small error. After
/// 10000 signs the last one can be 14 pixels beside its cell, after 1000 it is
/// less than half a pixel.
const _kLongestPieceLength = 1000;

/// The pieces of a line, and where its parts are in them.
///
/// The engine needs as long for a paragraph as it is long, also if only a few of
/// its characters are in view.
class _Pieces._(
  final List<_Piece> pieces,

  /// Where the text of each part begins in the shown text, and the end.
  final Uint32List partStarts,

  /// The parts that are a [_Gap] with a text.
  final Set<int> gapParts,
) {
  /// What ends a line for the engine, although it does not in the editor. It gets
  /// the look of another character that is not shown.
  static const _verticalTab = '\u000B', _formFeed = '\u000C';

  static String _withoutLineBreaks(String text) =>
      text.replaceAll(_verticalTab, '\u0001').replaceAll(_formFeed, '\u0001');

  factory of(
    LineTypesetter typesetter,
    RenderLineInput input,
    RenderedLine line,
  ) {
    final parts = line.parts;
    // Asked once, as a long line has thousands of parts.
    final hasLineBreaks =
        input.lineContent.contains(_verticalTab) ||
        input.lineContent.contains(_formFeed);
    final result = _Pieces._([], Uint32List(parts.length + 1), {});
    final builder = _PieceBuilder(
      result.pieces,
      canDivide: input.isLtr,
      isAscii: input.isBasicAscii,
    );
    for (final (i, part) in parts.indexed) {
      final RenderedPart(:text, :width, :containsRtl) = part;
      final style = typesetter._getStyle(part.className);
      if (containsRtl) {
        // Its direction must not reach the parts beside it.
        builder.add(input.textDirection == .rtl ? '\u2067' : '\u2066', style);
      }
      result.partStarts[i] = builder.offset;
      if (width != null) {
        result.gapParts.add(i);
        builder.addGap(
          _Gap(
            width,
            content: (run: _Run(text, style), isCentered: part.isCentered),
          ),
        );
      } else if (text.isEmpty) {
        builder.addGap(typesetter._createGap(style));
      } else {
        builder.add(hasLineBreaks ? _withoutLineBreaks(text) : text, style);
      }
      if (containsRtl) {
        builder.add('\u2069', style);
      }
    }
    builder.end();
    result.partStarts[parts.length] = builder.offset;
    return result;
  }
}

class _PieceBuilder(
  final List<_Piece> _pieces, {
  required final bool canDivide,

  /// Whether the line has only ASCII, apart from what is shown for white space.
  required final bool _isAscii,
}) {
  /// The length of the shown text so far.
  int offset = 0;

  final StringBuffer _text = StringBuffer();
  PartStyle? _style;

  /// Whether [_text] is only white space, whose color nobody sees.
  late bool _isBlank;
  int _lastCharCode = CharCode.noBreakSpace;

  int get _length => _pieces.isEmpty ? 0 : offset - _pieces.last.start;

  void add(String text, PartStyle style) {
    var start = 0;
    if (canDivide) {
      for (var i = math.max(0, _kPieceLength - _length); i < text.length; i++) {
        if (_canDivideBetween(
          i == 0 ? _lastCharCode : text.codeUnitAt(i - 1),
          text.codeUnitAt(i),
          length: _length + i - start,
        )) {
          _addRun(text.substring(start, i), style);
          _startPiece();
          start = i;
          i += _kPieceLength - 1;
        }
      }
    }
    _addRun(text.substring(start), style);
    _lastCharCode = text.codeUnitAt(text.length - 1);
  }

  void addGap(_Gap gap) {
    if (canDivide && _length >= _kPieceLength) {
      _startPiece();
    }
    _endRun();
    _items.add(gap);
    offset++;
    _lastCharCode = CharCode.noBreakSpace;
  }

  void end() {
    _endRun();
    _pieces.lastOrNull?.end = offset;
  }

  List<_Item> get _items {
    if (_pieces.isEmpty) {
      _pieces.add(_Piece(0));
    }
    return _pieces.last.items;
  }

  void _startPiece() {
    end();
    _pieces.add(_Piece(offset));
  }

  /// Puts texts that look the same into one run, which is drawn faster.
  void _addRun(String text, PartStyle style) {
    _items;
    final isBlank = _isBlankText(text);
    if (_style case final current? when current != style) {
      if (!(isBlank || _isBlank) || !current._hasSameSpace(style)) {
        _endRun();
      } else if (_isBlank) {
        _style = style;
      }
    }
    if (_style == null) {
      _style = style;
      _isBlank = isBlank;
    } else {
      _isBlank = _isBlank && isBlank;
    }
    _text.write(text);
    offset += text.length;
  }

  void _endRun() {
    if (_style case final style? when _text.isNotEmpty) {
      _items.add(_Run(_text.toString(), style));
      _text.clear();
    }
    _style = null;
  }

  static bool _isBlankText(String text) {
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) != CharCode.noBreakSpace) {
        return false;
      }
    }
    return true;
  }

  /// Whether a piece of [length] characters can end between these two. That is
  /// where they look the same when they are laid out apart, in a long one also
  /// where few fonts join them, and in the longest between any two of ASCII. The
  /// places in a line that has only ASCII are computed, so that none of its pieces
  /// may be longer.
  bool _canDivideBetween(int last, int next, {required int length}) =>
      switch (last) {
        // It belongs to the sign for a space before it.
        _ when _isAscii && next == _kZeroWidthNonJoiner => false,
        CharCode.noBreakSpace || _kZeroWidthNonJoiner when _isAscii => true,
        CharCode.noBreakSpace => next < 0x300 || _standsAlone(next),
        _ when _standsAlone(last) => _standsAlone(next),
        _ when last >= 0x7F || next >= 0x7F =>
          _isAscii && length >= _kLongestPieceLength,
        _ when length >= _kLongestPieceLength => true,
        _ =>
          length >= _kLongPieceLength &&
              (_isAlphanumeric(last) ||
                  _isAlphanumeric(next) ||
                  last != next && _isPunctuation(last) && _isPunctuation(next)),
      };

  static bool _standsAlone(int charCode) =>
      isFullWidthCharacter(charCode) &&
      // The tone marks and the voiced sound marks, which join the character
      // before them
      !(charCode >= 0x302A && charCode <= 0x302F) &&
      charCode != 0x3099 &&
      charCode != 0x309A;

  /// Whether it is a sign that fonts join with none of the others here.
  static bool _isPunctuation(int charCode) => switch (charCode) {
    CharCode.openParen || CharCode.closeParen => true,
    CharCode.openSquareBracket || CharCode.closeSquareBracket => true,
    CharCode.openCurlyBrace || CharCode.closeCurlyBrace => true,
    CharCode.comma || CharCode.semicolon => true,
    CharCode.singleQuote || CharCode.doubleQuote => true,
    _ => false,
  };

  static bool _isAlphanumeric(int charCode) =>
      charCode >= CharCode.digit0 && charCode <= CharCode.digit9 ||
      charCode >= CharCode.upperA && charCode <= CharCode.upperZ ||
      charCode >= CharCode.lowerA && charCode <= CharCode.lowerZ;
}
