import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../../platform/colors.dart';
import '../../platform/frames.dart';
import 'view/view_part.dart';
import 'view_parts/editor_scrollbar/editor_scrollbar.dart';
import 'view_parts/editor_scrollbar/wheel_scroller.dart';
import 'view_parts/scroll_decoration/scroll_decoration.dart';

/// How often the parts are prepared for one picture. One can scroll the editor
/// while it is prepared, which concerns the others; that ends by itself.
const _kMaxRounds = 3;

int _elapsedMilliseconds() => _clock.elapsedMilliseconds;
final _clock = Stopwatch()..start();

/// Asks for a picture when all parts have heard what changes.
class _RenderRequest(final EditorView _view) extends ViewEventHandler {
  @override
  void handleEvents(List<ViewEvent> events) {
    if (!_view._isRendering && _view.needsRender) {
      _view.onNeedsRender?.call();
    }
  }
}

/// What of an editor is painted together, and again when it changes.
class EditorLayer(final void Function(Canvas canvas, Size size) paint)
    extends ChangeNotifier {
  void needsPaint() => notifyListeners();
}

/// The view of an editor: hears what changes, prepares its parts once for each
/// picture and hands their layers to Flutter.
///
/// It has no size and no window of its own. The configuration says how much room
/// there is.
class EditorView(
  IEditorConfiguration configuration,
  IColorTheme theme,
  ViewModel viewModel, {

  final IDisposable Function(void Function() callback)
      scheduleAtNextAnimationFrame =
      scheduleAtNextFrame,

  /// The time in milliseconds, from any start.
  final int Function() _now = _elapsedMilliseconds,
}) extends ViewEventHandler {
  final ViewContext _context = ViewContext(configuration, theme, viewModel);
  late final EditorScrollbar scrollbar;
  late final ScrollDecoration _scrollDecoration;
  late final WheelScroller wheel;
  late final List<ViewPart> _parts = [scrollbar, _scrollDecoration];

  /// The background, on which the text will be.
  late final EditorLayer textLayer = EditorLayer(_paintText);

  /// What lies above all, and is painted more often than it changes the text.
  late final EditorLayer scrollLayer = EditorLayer((canvas, size) {
    scrollbar.paint(canvas, size);
    _scrollDecoration.paint(canvas, size);
  });

  /// Called when [render] has something to do before the next picture.
  void Function()? onNeedsRender;
  bool _isRendering = false;
  late final _RenderRequest _renderRequest = _RenderRequest(this);

  /// Whether it is on the screen. Otherwise nothing moves by itself in it, apart
  /// from a smooth scroll that has begun, which goes to its end.
  bool get isShown => _isShown;
  bool _isShown = false;
  set isShown(bool value) {
    _isShown = value;
    scrollbar.isShown = value;
    if (!value) {
      wheel.stop();
    }
  }

  this {
    // Before its parts, which find the new theme when they hear of it.
    _context.addEventHandler(this);
    scrollbar = EditorScrollbar(
      _context,
      scheduleAtNextAnimationFrame: scheduleAtNextAnimationFrame,
      now: _now,
      onNeedsPaint: scrollLayer.needsPaint,
    );
    _scrollDecoration = ScrollDecoration(_context);
    wheel = WheelScroller(
      _context,
      scheduleAtNextAnimationFrame: scheduleAtNextAnimationFrame,
      now: _now,
    );
    _context.addEventHandler(_renderRequest);
  }

  @override
  void dispose() {
    onNeedsRender = null;
    wheel.dispose();
    _context
      ..removeEventHandler(this)
      ..removeEventHandler(_renderRequest);
    _renderRequest.dispose();
    for (final part in _parts) {
      part.dispose();
    }
    textLayer.dispose();
    scrollLayer.dispose();
    super.dispose();
  }

  @override
  void handleEvents(List<ViewEvent> events) {
    for (final event in events) {
      if (event case ViewThemeChangedEvent(:final theme)) {
        _context.theme.value = theme;
        textLayer.needsPaint();
      }
    }
  }

  // ---- A frame

  /// Whether [render] has something to do.
  bool get needsRender => _parts.any((part) => part.shouldRender);

  /// Prepares what has changed since the last time, and has it painted.
  void render() {
    if (_isRendering) {
      return;
    }
    _isRendering = true;
    try {
      for (var i = 0; i < _kMaxRounds && needsRender; i++) {
        _prepare();
      }
    } finally {
      _isRendering = false;
    }
  }

  void _prepare() {
    _context.viewModel.setViewport(
      _context.viewLayout.getLinesViewportData().startLineNumber,
    );
    for (final part in _parts) {
      if (part.shouldRender) {
        part.onDidRender();
      }
    }
    scrollLayer.needsPaint();
  }

  void _paintText(Canvas canvas, Size size) {
    if (_context.theme.getColor(kEditorBackground)?.toUi()
        case final background?) {
      canvas.drawRect(Offset.zero & size, Paint()..color = background);
    }
  }
}
