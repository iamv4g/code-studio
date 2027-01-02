import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/view.dart';

import 'glyph_atlas.dart';
import 'line_text.dart';

/// What of a line is known to be as it is drawn.
enum _Known { all, allButConditions, text, nothing }

/// A line that the view shows.
class ViewLine() implements IVisibleLine {
  _Known _known = .nothing;
  ViewLineConditions? _conditions;
  RenderLineInput? _input;
  LineTypesetter? _typesetter;
  LineText? _text;

  /// Whether the line has to be compared with what is drawn of it.
  bool get isInvalid => _known != .all;

  /// Whether its text may be another one than the one that is drawn.
  bool get isTextInvalid => _known == .nothing;

  bool get isRtl => _input?.textDirection == .rtl;

  /// Whether the line looks different when the selection changes.
  bool get showsSelection => _input?.renderWhitespace == .selection;

  RenderLineInput? get input => _input;

  LineText? get text => _text;

  /// Without a layout of its own the width of a line is 0.
  double get width => _text?.width ?? 0;

  bool get isWidthKnown => _text?.isWidthKnown ?? true;

  @override
  void invalidate() => _known = .nothing;

  /// Its text is the same, but may look different.
  void invalidateLook() {
    if (_known != .nothing) {
      _known = .text;
    }
  }

  /// Its [ViewLineConditions] may be others, and nothing else has changed.
  void invalidateConditions() {
    if (_known == .all) {
      _known = .allButConditions;
    }
  }

  /// Whether the line stays as it is: with the same text and tokens, and with
  /// [conditions] that are those of before.
  bool keepsWith(ViewLineConditions conditions) {
    if (_known case .all || .allButConditions when conditions == _conditions) {
      _known = .all;
      return true;
    }
    return false;
  }

  /// Takes over what the line looks like now. It is made anew only when that is
  /// something else than before.
  void update(
    RenderLineInput input,
    LineTypesetter typesetter, {
    required ViewLineConditions conditions,
    required bool hasOtherFonts,
  }) {
    if (_input != input || _typesetter != typesetter) {
      final text = typesetter.typeset(input, hasOtherFonts: hasOtherFonts);
      if (_text case final old?) {
        text.reuseWidths(old);
        old.dispose();
      }
      text.computeWidths();
      _text = text;
      _input = input;
      _typesetter = typesetter;
    }
    _conditions = conditions;
    _known = .all;
  }

  /// Shows nothing until the next [update].
  void clear() {
    _text?.dispose();
    _text = null;
    _input = null;
    _known = .nothing;
  }

  /// The start of the text in a box of the width [boxWidth]. A line from right
  /// to left is at its right side.
  double leftIn(double boxWidth) => switch (_input) {
    RenderLineInput(textDirection: .rtl, :final verticalScrollbarSize) =>
      boxWidth - verticalScrollbarSize - width,
    _ => 0,
  };

  /// The places of the characters from [startColumn] to [endColumn], counted
  /// from the start of the text.
  ({List<HorizontalExtent> extents, bool isOutside})? getExtents(
    int startColumn,
    int endColumn,
  ) {
    final (input, text) = (_input, _text);
    if (input == null || text == null) {
      return null;
    }
    final last = input.lineContent.length + 1;
    final start = startColumn.clamp(1, last);
    var end = endColumn.clamp(1, last);
    if (input.stopRenderingLineAfter case final limit when limit != -1) {
      if (start > limit + 1) {
        return (extents: [(left: width, width: 0)], isOutside: true);
      }
      end = math.min(end, limit + 1);
    }
    return (extents: text.getExtents(start, end), isOutside: false);
  }

  /// The column whose cursor is nearest to [left], counted from the start of the
  /// text.
  int? getColumnAt(double left) {
    final (input, text) = (_input, _text);
    if (input == null || text == null) {
      return null;
    }
    final last = input.lineContent.length + 1;
    final limit = input.stopRenderingLineAfter;
    return text.getColumnAt(
      left,
      lastColumn: limit == -1 ? last : math.min(last, limit + 1),
    );
  }

  /// See [LineText.paint].
  void paint(
    Canvas canvas,
    Offset origin, {
    required double from,
    required double to,
    GlyphAtlas? atlas,
  }) => _text
    ?..paint(canvas, origin, from: from, to: to, atlas: atlas)
    ..release(from: from, to: to);

  /// See [LineText.prepareParagraphs].
  bool prepareParagraphs({
    required double from,
    required double to,
    required bool Function() mayGoOn,
  }) => _text?.prepareParagraphs(from: from, to: to, mayGoOn: mayGoOn) ?? true;

  @override
  void dispose() => clear();
}
