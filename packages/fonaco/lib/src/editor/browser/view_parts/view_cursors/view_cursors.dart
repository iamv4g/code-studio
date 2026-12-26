import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/foundation.dart' show listEquals;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_part.dart';
import '../view_lines/line_text.dart';
import 'cursor_blink.dart';

/// How long a cursor glides to its new place, in milliseconds.
const _kGlideDuration = 80;

/// Which of the cursors it is, for its colors.
enum _Role { only, first, other }

/// A cursor in view, at a place of the text that does not depend on the scroll.
typedef _Cursor = ({
  int index,
  int lineNumber,
  Rect box,

  /// The character that is seen again in the cursor, and where it begins.
  ({String character, String classNames, double left})? text,
});

/// All that decides how the cursors look, beside what they are themselves.
typedef _Look = ({
  CursorStyle style,

  /// How far the text is scrolled, with the margin on its left.
  Offset origin,
  bool hasSideBorders,
  List<({Color? foreground, Color? background})> colors,
});

/// Shows where the user types, while the editor has the focus.
class ViewCursors(
  super.context, {
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start.
  required final int Function() _now,

  /// Called when the cursors look different. Being prepared is no reason to
  /// paint them.
  required final void Function() _onNeedsPaint,
}) extends ViewPart {
  late final CursorBlink _blink = CursorBlink(
    scheduleAtNextAnimationFrame: _scheduleAtNextAnimationFrame,
    now: _now,
    onChange: _onNeedsPaint,
  );

  bool _isFocused = false;
  bool _isShown = false;

  /// How many cursors there were with the last change, also out of view.
  int _count = 1;

  /// Whether they glide to the next place.
  bool _glides = false;

  List<_Cursor> _cursors = const [];
  _Look? _look;
  LineTypesetter? _typesetter;

  /// Where the cursors that glide come from, and since when.
  final Map<int, ({Rect from, int start})> _gliding = {};
  IDisposable? _animationFrame;

  @override
  void dispose() {
    _blink.dispose();
    _stopGliding();
    super.dispose();
  }

  ComputedEditorOptions get _options => context.configuration.options;

  /// Whether the editor is on the screen. Otherwise nothing moves in it.
  set isShown(bool value) {
    if (value != _isShown) {
      _isShown = value;
      _stopGliding();
      _restartBlinking();
      if (_cursors.isNotEmpty) {
        _onNeedsPaint();
      }
    }
  }

  @override
  bool handleEvent(ViewEvent event) {
    switch (event) {
      case ViewFocusChangedEvent(:final isFocused):
        _isFocused = isFocused;
        if (!isFocused) {
          _clear();
        }
        _restartBlinking();
        return isFocused;
      case ViewConfigurationChangedEvent():
        _restartBlinking();
      case ViewCursorStateChangedEvent(:final selections, :final reason):
        _glides =
            selections.length == _count &&
            switch (_options.get(.cursorSmoothCaretAnimation)) {
              .off => false,
              .explicit => reason == .explicit,
              .on => true,
            };
        _count = selections.length;
        _restartBlinking();
      case ViewTokensChangedEvent(:final ranges):
        return _cursors.any(
          (cursor) => ranges.any(
            (range) =>
                range.fromLineNumber <= cursor.lineNumber &&
                cursor.lineNumber <= range.toLineNumber,
          ),
        );
      case ViewDecorationsChangedEvent() ||
          ViewFlushedEvent() ||
          ViewLinesChangedEvent() ||
          ViewLinesDeletedEvent() ||
          ViewLinesInsertedEvent() ||
          ViewScrollChangedEvent() ||
          ViewThemeChangedEvent() ||
          ViewZonesChangedEvent():
        break;
      default:
        return false;
    }
    // Without the focus there is none.
    return _isFocused;
  }

  void _clear() {
    if (_cursors.isNotEmpty) {
      _cursors = const [];
      _onNeedsPaint();
    }
    _stopGliding();
  }

  void _restartBlinking() => _blink.restart(
    _isFocused && _isShown && _cursors.isNotEmpty && !_options.get(.readOnly)
        ? _options.get(.cursorBlinking)
        : .solid,
  );

  // ---- Where they are

  @override
  void prepareRender(RenderingContext context) {
    final before = _cursors;
    final lookBefore = _look;
    final typesetterBefore = _typesetter;
    // Should this fail, the next time finds something new.
    _cursors = const [];
    _look = null;
    if (!_isFocused) {
      return;
    }
    final ViewportData(:selections, :startLineNumber, :endLineNumber) =
        context.viewport;
    final cursors = [
      for (final (i, Selection(:positionLineNumber, :positionColumn))
          in selections.indexed)
        if (startLineNumber <= positionLineNumber &&
            positionLineNumber <= endLineNumber)
          ?_find(i, Position(positionLineNumber, positionColumn), context),
    ];
    final look = _createLook(selections);
    _glideFrom(before, cursors);
    _cursors = cursors;
    _look = look;
    _typesetter = context.typesetter;
    if (before.isEmpty != cursors.isEmpty) {
      _restartBlinking();
    }
    if (!listEquals(before, cursors) ||
        cursors.isNotEmpty &&
            (!_looksSame(look, lookBefore) ||
                _typesetter != typesetterBefore)) {
      _onNeedsPaint();
    }
  }

  _Cursor? _find(int index, Position position, RenderingContext context) {
    final options = _options;
    final Position(:lineNumber, :column) = position;
    final viewModel = this.context.viewModel;
    final content = viewModel.getLineContent(lineNumber);
    // It never stands inside a character.
    final (:startOffset, :endOffset) = getCharContainingOffset(
      content,
      column - 1,
    );
    final character = content.substring(
      startOffset,
      math.min(endOffset, content.length),
    );
    final start = Position(lineNumber, startOffset + 1);
    final style = options.get(.cursorStyle);
    final FontInfo(:pixelRatio, typicalHalfwidthCharacterWidth: cellWidth) =
        options.get(.fontInfo);
    final layout = context.viewLayout;
    final lineHeight = layout.getLineHeightForLineNumber(lineNumber).toDouble();
    final top = layout.getVerticalOffsetForLineNumber(lineNumber).toDouble();

    _Cursor create(Rect box, {required double? textLeft}) {
      final tokens = viewModel.getViewLineData(lineNumber).tokens;
      return (
        index: index,
        lineNumber: lineNumber,
        box: box,
        text: textLeft == null || character.trim().isEmpty
            ? null
            : (
                character: character,
                classNames: tokens.getClassName(
                  tokens.findTokenIndexAtOffset(startOffset),
                ),
                left: textLeft,
              ),
      );
    }

    switch (style) {
      case .line || .lineThin:
        final place = context.visibleRangeForPosition(start);
        if (place == null || place.isOutsideRenderedLine) {
          return null;
        }
        // Whole pixels of the screen
        double onScreen(num width) =>
            math.max(1, (width * pixelRatio).floor()) / pixelRatio;
        final wanted = math.min(options.get(.cursorWidth), cellWidth);
        final width = onScreen(
          style == .lineThin
              ? 1
              : wanted > 0
              ? wanted
              : 2,
        );
        final left = place.left.toDouble();
        final cursorHeight = options.get(.cursorHeight);
        final height = cursorHeight == 0
            ? lineHeight
            : math.min(lineHeight, cursorHeight.toDouble());
        return create(
          Rect.fromLTWH(
            // A bit between the characters
            width >= 2 && left >= 1 ? left - 1 : left,
            top + (lineHeight - height) / 2,
            width,
            height,
          ),
          textLeft: style == .line && width > 2 ? left : null,
        );
      case .block || .blockOutline || .underline || .underlineThin:
        final line = context
            .linesVisibleRangesForRange(
              Range(
                lineNumber,
                start.column,
                lineNumber,
                start.column + character.length,
              ),
              includesNewLines: false,
            )
            .firstOrNull;
        if (line == null || line.isOutsideRenderedLine) {
          return null;
        }
        final HorizontalRange(:left, :width) = line.ranges.first;
        final isUnderline = style == .underline || style == .underlineThin;
        return create(
          Rect.fromLTWH(
            left.toDouble(),
            isUnderline ? top + lineHeight - 2 : top,
            character == '\t' || width < 1 ? cellWidth : width.toDouble(),
            isUnderline ? 2 : lineHeight,
          ),
          textLeft: style == .block ? left.toDouble() : null,
        );
    }
  }

  _Look _createLook(List<Selection> selections) {
    final EditorTheme(:getColor, :type) = context.theme;
    ({Color? foreground, Color? background}) colorsOf(
      ColorContribution foreground,
      ColorContribution background,
    ) {
      final color = getColor(foreground) ?? getColor(kEditorCursorForeground);
      return (
        foreground: color?.toUi(),
        background: (getColor(background) ?? color?.opposite())?.toUi(),
      );
    }

    final layout = context.viewLayout;
    return (
      style: _options.get(.cursorStyle),
      origin: Offset(
        (_options.get(.layoutInfo).contentLeft - layout.currentScrollLeft)
            .toDouble(),
        -layout.currentScrollTop.toDouble(),
      ),
      hasSideBorders: type.isHighContrast && !selections.first.isEmpty,
      // As [_Role] has them
      colors: [
        colorsOf(kEditorCursorForeground, kEditorCursorBackground),
        colorsOf(
          kEditorMultiCursorPrimaryForeground,
          kEditorMultiCursorPrimaryBackground,
        ),
        colorsOf(
          kEditorMultiCursorSecondaryForeground,
          kEditorMultiCursorSecondaryBackground,
        ),
      ],
    );
  }

  static bool _looksSame(_Look a, _Look? b) =>
      b != null &&
      a.style == b.style &&
      a.origin == b.origin &&
      a.hasSideBorders == b.hasSideBorders &&
      listEquals(a.colors, b.colors);

  // ---- Gliding

  Rect _boxNow(_Cursor cursor) => switch (_gliding[cursor.index]) {
    (:final from, :final start) => Rect.lerp(
      from,
      cursor.box,
      Curves.ease.transform(
        ((_now() - start) / _kGlideDuration).clamp(0, 1).toDouble(),
      ),
    )!,
    null => cursor.box,
  };

  void _glideFrom(List<_Cursor> before, List<_Cursor> after) {
    if (!_glides || !_isShown) {
      _stopGliding();
      return;
    }
    final boxes = {for (final cursor in after) cursor.index: cursor.box};
    _gliding.removeWhere((index, _) => !boxes.containsKey(index));
    for (final cursor in before) {
      final box = boxes[cursor.index];
      if (box != null && box != cursor.box) {
        _gliding[cursor.index] = (from: _boxNow(cursor), start: _now());
      }
    }
    if (_gliding.isNotEmpty) {
      _animationFrame ??= _scheduleAtNextAnimationFrame(_glide);
    }
  }

  void _glide() {
    final now = _now();
    _gliding.removeWhere((_, it) => now - it.start >= _kGlideDuration);
    _animationFrame = _gliding.isEmpty
        ? null
        : _scheduleAtNextAnimationFrame(_glide);
    _onNeedsPaint();
  }

  void _stopGliding() {
    _gliding.clear();
    _animationFrame?.dispose();
    _animationFrame = null;
  }

  // ---- How they look

  @override
  void paint(Canvas canvas, Size size) {
    final look = _look;
    final visibility = _blink.visibility;
    if (look == null || visibility == 0) {
      return;
    }
    final expands = _options.get(.cursorBlinking) == .expand;
    for (final cursor in _cursors) {
      var box = snap(_boxNow(cursor).shift(look.origin));
      if (look.hasSideBorders) {
        // So that the borders leave something of a line between them.
        box = Rect.fromLTWH(
          box.left,
          box.top,
          math.max(3, box.width),
          box.height,
        );
      }
      if (!box.overlaps(Offset.zero & size)) {
        continue;
      }
      if (expands) {
        final middle = box.center.dy;
        canvas
          ..save()
          ..translate(0, middle)
          ..scale(1, visibility)
          ..translate(0, -middle);
      } else if (visibility < 1) {
        final paint = Paint();
        // Only how opaque it is counts.
        canvas.saveLayer(
          box,
          paint..color = paint.color.withValues(alpha: visibility),
        );
      } else {
        canvas.save();
      }
      _paintCursor(canvas, cursor, box, look);
      canvas.restore();
    }
  }

  void _paintCursor(Canvas canvas, _Cursor cursor, Rect box, _Look look) {
    final role = _count == 1
        ? _Role.only
        : cursor.index == 0
        ? _Role.first
        : _Role.other;
    final (:foreground, :background) = look.colors[role.index];
    if (foreground == null || background == null) {
      return;
    }
    final paint = Paint()..color = foreground;
    switch (look.style) {
      case .line || .lineThin || .block:
        canvas.drawRect(box, paint);
        if (cursor.text case (
          :final character,
          :final classNames,
          :final left,
        )) {
          canvas
            ..save()
            ..clipRect(box);
          _typesetter?.paintAlone(
            canvas,
            Offset(box.left + left - cursor.box.left, box.top),
            character,
            classNames: classNames,
            color: background,
            lineHeight: box.height,
          );
          canvas.restore();
        }
      case .blockOutline:
        canvas.drawRect(
          box.deflate(0.5),
          paint
            ..style = .stroke
            ..strokeWidth = 1,
        );
      case .underline || .underlineThin:
        final height = look.style == .underline ? 2.0 : 1.0;
        canvas.drawRect(
          Rect.fromLTRB(box.left, box.bottom - height, box.right, box.bottom),
          paint,
        );
    }
    if (look.hasSideBorders) {
      final paint = Paint()..color = background;
      canvas
        ..drawRect(Rect.fromLTWH(box.left, box.top, 1, box.height), paint)
        ..drawRect(Rect.fromLTWH(box.right - 1, box.top, 1, box.height), paint);
    }
  }
}
