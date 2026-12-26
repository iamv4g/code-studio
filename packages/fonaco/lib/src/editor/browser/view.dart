import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/painting.dart' show PaintingBinding;

import '../../platform/colors.dart';
import '../../platform/frames.dart';
import 'view/rendering_context.dart';
import 'view/view_part.dart';
import 'view_parts/editor_scrollbar/editor_scrollbar.dart';
import 'view_parts/editor_scrollbar/wheel_scroller.dart';
import 'view_parts/scroll_decoration/scroll_decoration.dart';
import 'view_parts/view_lines/line_text.dart';
import 'view_parts/view_lines/view_lines.dart';

/// How often the parts are prepared for one picture. The lines can scroll while
/// they are prepared, which concerns the other parts; that ends by itself.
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

  /// The look of the classes of decorations.
  final PartStyle? Function(String className)? _styleOfDecoration,
  final IDisposable Function(void Function() callback)
      scheduleAtNextAnimationFrame =
      scheduleAtNextFrame,

  /// The time in milliseconds, from any start.
  final int Function() _now = _elapsedMilliseconds,
}) extends ViewEventHandler {
  final ViewContext _context = ViewContext(configuration, theme, viewModel);
  late final ViewLines _lines;
  late final EditorScrollbar scrollbar;
  late final ScrollDecoration _scrollDecoration;
  late final WheelScroller wheel;
  late final List<ViewPart> _parts = [scrollbar, _scrollDecoration];

  /// The background and the text.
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
    _lines = ViewLines(_context, styleOfDecoration: _styleOfDecoration);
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
    PaintingBinding.instance.systemFonts.addListener(_onFontsChanged);
  }

  @override
  void dispose() {
    onNeedsRender = null;
    PaintingBinding.instance.systemFonts.removeListener(_onFontsChanged);
    wheel.dispose();
    _context
      ..removeEventHandler(this)
      ..removeEventHandler(_renderRequest);
    _renderRequest.dispose();
    _lines.dispose();
    for (final part in _parts) {
      part.dispose();
    }
    textLayer.dispose();
    scrollLayer.dispose();
    super.dispose();
  }

  ViewModel get _viewModel => _context.viewModel;

  @override
  void handleEvents(List<ViewEvent> events) {
    for (final event in events) {
      if (event case ViewThemeChangedEvent(:final theme)) {
        _context.theme.value = theme;
      }
    }
  }

  void _onFontsChanged() {
    _lines.onFontsChanged();
    onNeedsRender?.call();
  }

  // ---- A frame

  /// Whether [render] has something to do.
  bool get needsRender =>
      _lines.shouldRender || _parts.any((part) => part.shouldRender);

  /// Prepares what has changed since the last time, and has it painted. Returns
  /// whether the next picture has to go on with it.
  ///
  /// It does not throw: an error is reported, and what comes after the lines waits
  /// if they fail, as in upstream. They are tried again when something changes, and
  /// not by themselves, as they could fail with each picture.
  bool render() {
    if (_isRendering) {
      return false;
    }
    _isRendering = true;
    try {
      for (var i = 0; i < _kMaxRounds && needsRender; i++) {
        _prepare();
      }
      return needsRender;
    } catch (error, stackTrace) {
      onUnexpectedError(error, stackTrace);
      return false;
    } finally {
      _isRendering = false;
    }
  }

  void _prepare() {
    final ViewContext(:viewLayout) = _context;
    final lines = viewLayout.getLinesViewportData();
    _viewModel.setViewport(lines.startLineNumber);
    final viewport = ViewportData(
      selections: [
        for (final state in _viewModel.cursorStates) state.viewState.selection,
      ],
      lines: lines,
      whitespaces: viewLayout.getWhitespaceViewportData(),
      viewModel: _viewModel,
    );
    if (_lines.shouldRender) {
      try {
        _lines.prepare(viewport);
      } finally {
        // Some of them are ready.
        textLayer.needsPaint();
      }
    }
    // The lines may have scrolled, so that it concerns more parts now.
    final parts = [
      for (final part in _parts)
        if (part.shouldRender) part,
    ];
    final context = RenderingContext(viewLayout, viewport, _lines);
    for (final part in parts) {
      part.prepareRender(context);
      part.onDidRender();
    }
    if (parts.isNotEmpty) {
      scrollLayer.needsPaint();
    }
  }

  void _paintText(Canvas canvas, Size size) {
    if (_context.theme.getColor(kEditorBackground)?.toUi()
        case final background?) {
      canvas.drawRect(Offset.zero & size, Paint()..color = background);
    }
    final EditorLayoutInfo(:contentLeft, :contentWidth, :height) = _context
        .configuration
        .options
        .get(.layoutInfo);
    final content = Size(contentWidth.toDouble(), height.toDouble());
    canvas
      ..save()
      ..translate(contentLeft.toDouble(), 0)
      ..clipRect(Offset.zero & content);
    _lines.paint(canvas, content);
    canvas.restore();
  }

  // ---- For the editor

  /// Where a place of the text is from the left, or null if it is not in view.
  int? getOffsetForColumn(Position position) {
    final ViewModel(:model, :coordinatesConverter) = _viewModel;
    final viewPosition = coordinatesConverter
        .convertModelPositionToViewPosition(model.validatePosition(position));
    render();
    return _lines.visibleRangeForPosition(viewPosition)?.left;
  }

  /// The width of the last line of the view that shows this line of the text, or
  /// null if it is not in view.
  double? getLineWidth(int lineNumber) {
    final ViewModel(:model, :coordinatesConverter) = _viewModel;
    final Position(lineNumber: viewLineNumber) = coordinatesConverter
        .convertModelPositionToViewPosition(
          Position(lineNumber, model.getLineMaxColumn(lineNumber)),
        );
    render();
    return _lines.getLineWidth(viewLineNumber);
  }
}
