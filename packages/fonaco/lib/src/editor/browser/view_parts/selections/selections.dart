import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show protected;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';

const _kRadius = Radius.circular(3);

/// How a corner of a selected piece of a line meets the line above or below.
enum _Corner {
  /// Nothing is selected beside it: it is round.
  extern,

  /// The selection reaches further there: the angle between both is filled.
  intern,

  /// The selection goes on straight.
  flat,
}

/// The corners of a piece on its left or on its right side.
typedef _Corners = ({_Corner top, _Corner bottom});

/// The selected part of a line.
class const _Piece(
  final double left,
  final double right, {
  final _Corners start = _sharp,
  final _Corners end = _sharp,

  /// How much is left free above and below.
  required final double top,
  required final double bottom,
}) {
  static const _Corners _sharp = (top: .flat, bottom: .flat);

  static Radius _radiusOf(_Corner corner) =>
      corner == .extern ? _kRadius : .zero;

  Rect boxIn(Rect line) => Rect.fromLTRB(
    line.left + left,
    line.top + top,
    line.left + right,
    line.bottom - bottom,
  );

  RRect rounded(Rect box) => RRect.fromRectAndCorners(
    box,
    topLeft: _radiusOf(start.top),
    bottomLeft: _radiusOf(start.bottom),
    topRight: _radiusOf(end.top),
    bottomRight: _radiusOf(end.bottom),
  );

  bool get hasFilledAngles =>
      [start.top, start.bottom, end.top, end.bottom].contains(_Corner.intern);

  /// Adds the angles beside [box] that are filled.
  void addAnglesTo(Path path, Rect box) {
    void add(double x, double y, {required bool toLeft, required bool down}) {
      final dx = toLeft ? -_kRadius.x : _kRadius.x;
      final dy = down ? _kRadius.y : -_kRadius.y;
      path
        ..moveTo(x, y)
        ..lineTo(x + dx, y)
        ..arcToPoint(
          Offset(x, y + dy),
          radius: _kRadius,
          clockwise: toLeft == down,
        )
        ..close();
    }

    if (start.top == .intern) add(box.left, box.top, toLeft: true, down: true);
    if (start.bottom == .intern) {
      add(box.left, box.bottom, toLeft: true, down: false);
    }
    if (end.top == .intern) add(box.right, box.top, toLeft: false, down: true);
    if (end.bottom == .intern) {
      add(box.right, box.bottom, toLeft: false, down: false);
    }
  }
}

/// Paints what is selected, behind the text.
class SelectionsOverlay(super.context) extends ViewOverlay {
  /// The selected pieces of the lines in view.
  Map<int, List<_Piece>> _pieces = const {};
  bool _hasSelection = false;

  @override
  @protected
  bool concerns(ViewEvent event) {
    // Without a selection there was nothing before and is nothing now.
    final concernsAll = super.concerns(event);
    return switch (event) {
      ViewCursorStateChangedEvent(:final selections) =>
        _hasSelection || selections.any((it) => !it.isEmpty),
      // The characters may have other widths and places.
      // A letter brings a change of the decorations, but no selection.
      ViewDecorationsChangedEvent() ||
      ViewLinesChangedEvent() ||
      ViewTokensChangedEvent() ||
      ViewTokensColorsChangedEvent() => _hasSelection,
      _ => concernsAll,
    };
  }

  @override
  bool prepareLines(RenderingContext context) {
    final ViewportData(:selections) = context.viewport;
    final pieces = <int, List<_Piece>>{};
    final hadSelection = _hasSelection;
    _hasSelection = false;
    for (final selection in selections) {
      if (!selection.isEmpty) {
        _hasSelection = true;
        _addPieces(pieces, selection, context, isAlone: selections.length == 1);
      }
    }
    _pieces = pieces;
    // Hardly an event that it asks for leaves all as it was.
    return hadSelection || _hasSelection;
  }

  void _addPieces(
    Map<int, List<_Piece>> pieces,
    Selection selection,
    RenderingContext context, {
    required bool isAlone,
  }) {
    final options = this.context.configuration.options;
    final lines = context.linesVisibleRangesForRange(
      selection,
      includesNewLines: true,
    );
    final isRounded =
        options.get(.roundedSelection) &&
        !this.context.theme.type.isHighContrast &&
        // Where the direction changes it is not clear what is beside a piece.
        lines.every((line) => line.ranges.length == 1);
    // Closer than this counts as straight.
    final tolerance = options.get(.fontInfo).typicalHalfwidthCharacterWidth / 4;

    /// The corners towards the line beside, which is null if it is not in view.
    ({_Corner start, _Corner end}) cornersTowards(
      HorizontalRange range,
      LineVisibleRanges? beside, {
      required bool goesOn,
    }) {
      if (beside == null) {
        // Nobody knows how far it reaches in a line out of view.
        return goesOn
            ? (start: .flat, end: .flat)
            : (start: .extern, end: .extern);
      }
      final HorizontalRange(:left, :right) = range;
      final HorizontalRange(left: otherLeft, right: otherRight) =
          beside.ranges.first;
      _Corner cornerAt(int edge, int otherEdge) =>
          (edge - otherEdge).abs() < tolerance
          ? .flat
          : otherLeft < edge && edge < otherRight
          ? .intern
          : .extern;
      return (
        start: cornerAt(left, otherLeft),
        end: cornerAt(right, otherRight),
      );
    }

    for (final (i, line) in lines.indexed) {
      final LineVisibleRanges(:lineNumber, :ranges) = line;
      // Several selections can touch each other.
      final top = !isAlone && i == 0 ? 1.0 : 0.0;
      final bottom = !isAlone && i > 0 && i == lines.length - 1 ? 1.0 : 0.0;
      final above = cornersTowards(
        ranges.first,
        i == 0 ? null : lines[i - 1],
        goesOn: selection.startLineNumber < lineNumber,
      );
      final below = cornersTowards(
        ranges.first,
        i == lines.length - 1 ? null : lines[i + 1],
        goesOn: selection.endLineNumber > lineNumber,
      );
      (pieces[lineNumber] ??= []).addAll([
        for (final HorizontalRange(:left, :right) in ranges)
          if (left < right)
            if (isRounded)
              _Piece(
                left.toDouble(),
                right.toDouble(),
                top: top,
                bottom: bottom,
                start: (top: above.start, bottom: below.start),
                end: (top: above.end, bottom: below.end),
              )
            else
              _Piece(
                left.toDouble(),
                right.toDouble(),
                top: top,
                bottom: bottom,
              ),
      ]);
    }
  }

  @override
  void paintLine(Canvas canvas, int lineNumber, Rect box) {
    final pieces = _pieces[lineNumber];
    final color = context.theme
        .getColor(
          isFocused ? kEditorSelectionBackground : kEditorInactiveSelection,
        )
        ?.toUi();
    if (pieces == null || color == null) {
      return;
    }
    final paint = Paint()..color = color;
    if (!pieces.any((piece) => piece.hasFilledAngles)) {
      for (final piece in pieces) {
        canvas.drawRRect(piece.rounded(snap(piece.boxIn(box))), paint);
      }
      return;
    }
    // One shape, as an angle can reach over the next selection, and what is
    // painted twice would be darker.
    final path = Path();
    for (final piece in pieces) {
      final shape = snap(piece.boxIn(box));
      path.addRRect(piece.rounded(shape));
      piece.addAnglesTo(path, shape);
    }
    canvas.drawPath(path, paint);
  }
}
