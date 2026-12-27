import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/view.dart';

import 'line_text.dart';

/// What of a line is known to be as it is drawn.
enum _Known { all, allButDecorations, nothing }

/// A line that the view shows.
class ViewLine() implements IVisibleLine {
  _Known _known = .nothing;
  ViewLineDecorations? _decorations;
  RenderLineInput? _input;
  LineTypesetter? _typesetter;
  LineText? _text;

  /// Whether the line has to be compared with what is drawn of it.
  bool get isInvalid => _known != .all;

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

  /// Some decorations have changed, and nothing else that this line shows.
  void invalidateDecorations() {
    if (_known == .all) {
      _known = .allButDecorations;
    }
  }

  /// Whether the line stays as it is, because only decorations have changed and
  /// it has the same [decorations] as before.
  bool keepsWith(ViewLineDecorations decorations) {
    if (_known != .nothing && decorations == _decorations) {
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
    required ViewLineDecorations decorations,
    required bool hasOtherFonts,
  }) {
    if (_input != input || _typesetter != typesetter) {
      final text = typesetter.typeset(input, hasOtherFonts: hasOtherFonts);
      _text?.dispose();
      _text = text;
      _input = input;
      _typesetter = typesetter;
    }
    _decorations = decorations;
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
  }) => _text
    ?..paint(canvas, origin, from: from, to: to)
    ..release(from: from, to: to);

  @override
  void dispose() => clear();
}
