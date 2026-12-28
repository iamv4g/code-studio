import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart'
    show protected, setEquals, visibleForTesting;

import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';
import '../view_lines/line_text.dart';

/// An arrow to the left with a hook.
const _kSign = '\u21A9';

/// Paints a sign at the wrapping column of each line that goes on in the next one, so
/// that it can be told apart from the end of a line.
class WordWrapIndicatorOverlay(super.context) extends ViewOverlay {
  /// The lines in view that go on in the next one.
  @visibleForTesting
  Set<int> get lines => _lines;
  Set<int> _lines = const {};

  /// Where the sign is, from the start of the text. Null if there is none.
  @visibleForTesting
  double? get left => _look?.left;

  /// Null as long as nothing can have a sign.
  late ({double left, FontInfo font})? _look = _findLook();

  /// How often the lines were looked for.
  @visibleForTesting
  int searchCount = 0;

  /// What was drawn, with its text.
  @visibleForTesting
  Map<LineLabel, String> get texts => {?_sign: _kSign};

  LineTypesetter? _typesetter;
  LineLabel? _sign;

  ({double left, FontInfo font})? _findLook() {
    final ComputedEditorOptions(:get) = context.configuration.options;
    final EditorLayoutInfo(:wrappingColumn) = get(.layoutInfo);
    final font = get(.fontInfo);
    return get(.wordWrapIndicator) && wrappingColumn != -1
        ? (
            left: wrappingColumn * font.typicalHalfwidthCharacterWidth,
            font: font,
          )
        : null;
  }

  @override
  void dispose() {
    _sign?.dispose();
    super.dispose();
  }

  @override
  @protected
  bool get scrollsSideways => _look != null;

  @override
  @protected
  bool concerns(ViewEvent event) {
    switch (event) {
      case ViewConfigurationChangedEvent():
        final before = _look;
        _look = _findLook();
        // Where the text begins has changed for the whole layer.
        return before != _look && super.concerns(event);
      case ViewFocusChangedEvent():
        return false;
      // It does not need all the room of a line.
      case ViewScrollChangedEvent(:final source)
          when !source.scrollTopChanged && !source.scrollLeftChanged:
        return false;
      case _:
        return _look != null &&
            (super.concerns(event) ||
                event is ViewDecorationsChangedEvent ||
                event is ViewLineMappingChangedEvent ||
                event is ViewLinesChangedEvent);
    }
  }

  @override
  bool get hasChanged => super.hasChanged && (_hadLines || _lines.isNotEmpty);
  bool _hadLines = false;

  @override
  @protected
  bool prepareLines(RenderingContext context) {
    searchCount++;
    final before = _lines;
    final viewport = context.viewport;
    _lines = {
      if (_look != null)
        for (var i = viewport.startLineNumber; i <= viewport.endLineNumber; i++)
          if (viewport.getViewLineContinuesWithWrappedLine(i)) i,
    };
    if (_typesetter != context.typesetter) {
      _typesetter = context.typesetter;
      _sign?.dispose();
      _sign = null;
    }
    return !setEquals(before, _lines);
  }

  @override
  void paint(Canvas canvas, Size size) {
    _hadLines = _lines.isNotEmpty;
    if (_hadLines) {
      super.paint(canvas, size);
    }
  }

  @override
  void paintLine(Canvas canvas, int lineNumber, Rect box) {
    if (_lines.contains(lineNumber)) {
      (_sign ??= _typesetter!.createLabel(_kSign, classNames: 'wwi')).paint(
        canvas,
        Offset(box.left + _look!.left, box.top),
        lineHeight: box.height,
      );
    }
  }
}
