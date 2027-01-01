import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart'
    show
        ChangeNotifier,
        ValueListenable,
        ValueNotifier,
        listEquals,
        visibleForTesting;
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/rendering.dart' show Matrix4, RenderBox;
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../../platform/colors.dart';
import '../../platform/frames.dart';
import 'controller/edit_context/screen_reader_page_size.dart';
import 'view/rendering_context.dart';
import 'view/view_part.dart';
import 'view_parts/block_decorations/block_decorations.dart';
import 'view_parts/current_line_highlight/current_line_highlight.dart';
import 'view_parts/decorations/decoration_overlay.dart';
import 'view_parts/decorations/decoration_style.dart';
import 'view_parts/decorations/decorations.dart';
import 'view_parts/editor_scrollbar/editor_scrollbar.dart';
import 'view_parts/editor_scrollbar/wheel_scroller.dart';
import 'view_parts/glyph_margin/glyph_margin.dart';
import 'view_parts/indent_guides/indent_guides.dart';
import 'view_parts/line_numbers/line_numbers.dart';
import 'view_parts/margin/margin.dart';
import 'view_parts/margin_decorations/margin_decorations.dart';
import 'view_parts/overview_ruler/decorations_overview_ruler.dart';
import 'view_parts/rulers/rulers.dart';
import 'view_parts/scroll_decoration/scroll_decoration.dart';
import 'view_parts/selections/selections.dart';
import 'view_parts/view_cursors/view_cursors.dart';
import 'view_parts/view_lines/glyph_atlas.dart';
import 'view_parts/view_lines/line_text.dart';
import 'view_parts/view_lines/view_lines.dart';
import 'view_parts/whitespace/whitespace.dart';
import 'view_parts/widget_layer.dart';
import 'view_parts/word_wrap_indicator/word_wrap_indicator.dart';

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
      _view._askForPicture();
    }
  }
}

/// What the mouse asks of the lines.
class const _PaintedText(final ViewLines _lines, final ViewCursors _cursors)
    implements IPaintedText {
  @override
  ({double left, double right})? getExtentOfLine(int lineNumber) =>
      _lines.getExtentOfLine(lineNumber);

  @override
  int? getLeftOf(Position position) =>
      switch (_lines.visibleRangeForPosition(position)) {
        // On the button behind a line that is too long nobody can type.
        HorizontalPosition(isOutsideRenderedLine: false, :final left) => left,
        _ => null,
      };

  @override
  int? getColumnAt(int lineNumber, double left) =>
      _lines.getColumnAt(lineNumber, left);

  @override
  Iterable<PaintedCursor> get cursors => _cursors.painted;
}

/// Where the mouse is, as far as its pointer depends on it.
enum PointerPlace {
  onText,

  /// On something that a click changes, such as the arrow that folds lines.
  onControl,

  /// In the margin, where a click puts the cursor into the text.
  besideText,

  /// Where the pointer is that of what is around the editor.
  elsewhere;

  /// The pointer here if [style] is the one for the text, or null for that of what
  /// is around the editor.
  MouseStyle? styleFor(MouseStyle style) => switch ((this, style)) {
    (.onText, _) => style,
    (.besideText, .text) => .text,
    (.besideText || .onControl || .elsewhere, _) => null,
  };
}

/// What of an editor is painted together, and again when it changes.
class EditorLayer(final void Function(Canvas canvas, Size size) paint)
    extends ChangeNotifier {
  void needsPaint() => notifyListeners();
}

/// The one with the text. How its letters are drawn depends on where it lies.
class TextLayer(
  final void Function(Canvas canvas, Size size, TextPicture picture)
  paintPlaced, {

  /// Whether what it paints now is what it was told to paint last. Not so when the text
  /// has changed and the next frame has yet to prepare it.
  required final bool Function() isPrepared,
}) extends EditorLayer {
  this : super((canvas, size) => paintPlaced(canvas, size, TextPicture()));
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

  /// The room between the lines for something else. It belongs to the editor.
  required final ViewZones zones,

  /// What stands above the text, at its places and at those of the editor.
  required final ContentWidgets contentWidgets,
  required final OverlayWidgets overlayWidgets,

  /// What stands in the margin beside the text.
  required final GlyphMarginWidgets glyphMarginWidgets,

  /// Carries out what the mouse does. Without it nothing can be selected.
  ICommandEditor? editor,

  /// Who is told what the mouse does. Without them [mouse] has some of its own.
  EditorMouseEvents? mouseEvents,

  /// The look of the classes of decorations, in the text and in the numbers of
  /// the lines.
  final PartStyle? Function(String className)? _styleOfDecoration,

  /// The look of the boxes of decorations, by their class, behind the text and
  /// in the margin.
  final DecorationStyle? Function(String className)? _boxStyleOfDecoration,
  final IDisposable Function(void Function() callback)
      scheduleAtNextAnimationFrame =
      scheduleAtNextFrame,

  /// The time in milliseconds, from any start.
  final int Function() _now = _elapsedMilliseconds,
}) extends ViewEventHandler {
  final ViewContext _context = ViewContext(configuration, theme, viewModel);
  late final ViewLines _lines;

  @visibleForTesting
  ViewLines get lines => _lines;

  /// What a screen reader finds of the editor.
  late final ScreenReaderContent screenReaderContent = ScreenReaderContent(
    _context,
    linesPerPage: () => screenReaderPageSizeOf(_context.configuration.options),
  );

  late final EditorScrollbar scrollbar;
  late final WheelScroller wheel;
  late final WheelZoom zoom;

  /// The pointer over the text.
  ValueListenable<MouseStyle> get mouseStyle => _mouseStyle;
  late final ValueNotifier<MouseStyle> _mouseStyle = ValueNotifier(
    _context.configuration.options.get(.mouseStyle),
  );

  /// Selects with the mouse.
  late final MouseHandler? mouse;

  // The parts of each layer from the back to the front.
  late final List<ViewPart> _backgroundParts;
  @visibleForTesting
  late final IndentGuidesOverlay indentGuides = IndentGuidesOverlay(_context);
  @visibleForTesting
  late final WhitespaceOverlay whitespace = WhitespaceOverlay(_context);
  @visibleForTesting
  late final WordWrapIndicatorOverlay wordWrapIndicator =
      WordWrapIndicatorOverlay(_context);
  @visibleForTesting
  late final BlockDecorations blockDecorations = BlockDecorations(
    _context,
    styleOf: _boxStyleOfDecoration,
  );
  late final LineNumbersOverlay _lineNumbers;
  late final LineDecorationsOverlay _lineDecorations;
  @visibleForTesting
  LineNumbersOverlay get lineNumbers => _lineNumbers;
  late final List<ViewPart> _marginParts;
  late final GlyphMarginOverlay _glyphMargin;
  @visibleForTesting
  GlyphMarginOverlay get glyphMargin => _glyphMargin;
  late final List<ViewPart> _scrollParts;
  late final GlyphLanes _glyphLanes = GlyphLanes(
    _viewModel,
    glyphMarginWidgets,
  );
  late final ViewCursors _cursors;

  @visibleForTesting
  ViewCursors get cursors => _cursors;
  late final List<ViewPart> _parts = [
    ..._backgroundParts,
    ..._marginParts,
    _cursors,
    _glyphMargin,
    overviewRuler,
    ..._scrollParts,
  ];

  /// The number of the first line in view, and for each line where it begins and
  /// how high it is, for which the parts behind and beside the text and the cursors
  /// were prepared.
  List<int> _linePlaces = const [];

  /// The parts that could not be prepared, and so are not painted.
  final Set<ViewPart> _failedParts = {};

  /// The background with what lies on it behind the text. It is apart from the
  /// text, so that a selection does not paint that again.
  late final EditorLayer backgroundLayer = EditorLayer(_paintBackground);
  late final TextLayer textLayer = TextLayer(
    _paintText,
    isPrepared: () => !needsRender,
  );

  /// What lies left of the text: the numbers of the lines, on their background.
  /// Neither a letter nor a selection changes it.
  late final EditorLayer marginLayer = EditorLayer(_paintMargin);

  /// The cursors, which blink without anything else changing.
  late final EditorLayer cursorLayer = EditorLayer(
    (canvas, size) => _clipToContent(
      canvas,
      size,
      () => _paintParts([_cursors], canvas, size),
    ),
  );

  @visibleForTesting
  late final DecorationsOverviewRuler overviewRuler = DecorationsOverviewRuler(
    _context,
  );

  /// The marks under the scrollbar. They are apart from it, so that scrolling does not
  /// paint them again.
  late final EditorLayer overviewRulerLayer = EditorLayer(
    (canvas, size) => _paintParts([overviewRuler], canvas, size),
  );

  /// What lies above all, also above the zones: the signs in the margin, the boxes
  /// around whole lines, and what is painted more often than it changes the text.
  late final EditorLayer scrollLayer = EditorLayer((canvas, size) {
    _clipToMargin(
      canvas,
      size,
      () => _paintParts([_glyphMargin], canvas, size),
    );
    // A block can begin above the view and end below it.
    final EditorLayoutInfo(:width, :height) = layoutInfo;
    _clip(
      canvas,
      size,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      () => _paintParts(_scrollParts, canvas, size),
    );
  });

  /// What shows the widgets in the zones.
  final WidgetLayerLink<ViewZone> zoneLayer = WidgetLayerLink();

  /// What shows the widgets.
  final WidgetLayerLink<ContentWidget> contentWidgetLayer = WidgetLayerLink();
  final WidgetLayerLink<OverlayWidget> overlayWidgetLayer = WidgetLayerLink();

  /// What shows those that can be larger than the editor, if there is a window for it.
  final WidgetLayerLink<ContentWidget> contentWidgetsInWindow =
      WidgetLayerLink();
  final WidgetLayerLink<OverlayWidget> overlayWidgetsInWindow =
      WidgetLayerLink();
  final WidgetLayerLink<GlyphMarginWidget> glyphMarginWidgetLayer =
      WidgetLayerLink();
  late final _widgetListeners = DisposableStore();
  bool _haveWidgetsChanged = false;

  /// Whether one of them can be larger than the editor.
  ValueListenable<bool> get hasOverflowingWidgets => _hasOverflowingWidgets;
  late final _hasOverflowingWidgets = ValueNotifier(_findOverflowing());
  (int, int)? _widgetCounts;

  bool _findOverflowing() =>
      contentWidgets.all.any((it) => it.overflowsEditor) ||
      overlayWidgets.all.any((it) => it.overflowsEditor);

  void _onWidgetsChanged(List<WidgetLayerLink<Object>> layers) {
    for (final layer in layers) {
      layer.haveSomeGone = true;
    }
    _haveWidgetsChanged = true;
    final counts = (contentWidgets.all.length, overlayWidgets.all.length);
    if (counts != _widgetCounts) {
      _widgetCounts = counts;
      _hasOverflowingWidgets.value = _findOverflowing();
    }
    _askForPicture();
  }

  /// After [render], when it is known what is in view. The layers in the window look for
  /// it in each frame.
  void askForPlaces() {
    _haveWidgetsChanged = false;
    zoneLayer.askForPlaces(isEmpty: zones.isEmpty);
    contentWidgetLayer.askForPlaces(isEmpty: contentWidgets.isEmpty);
    overlayWidgetLayer.askForPlaces(isEmpty: overlayWidgets.isEmpty);
    glyphMarginWidgetLayer.askForPlaces(isEmpty: glyphMarginWidgets.isEmpty);
  }

  /// Where the content widgets are for which [test] holds and whose place is in view,
  /// counted from the corner of [contentArea].
  List<ContentWidgetInView> findContentWidgets(
    bool Function(ContentWidget widget) test,
  ) {
    if (isLeft || contentWidgets.isEmpty) {
      return const [];
    }
    final PartialViewLinesViewportData(:startLineNumber, :endLineNumber) =
        _context.viewLayout.getLinesViewportData();
    return contentWidgets.findInView(
      startLineNumber: startLineNumber,
      endLineNumber: endLineNumber,
      where: test,
      getLeftOf: (position) =>
          _lines.visibleRangeForPosition(position)?.left.toDouble(),
    );
  }

  /// About where [widget] would be, which is out of view: in its line, at the left side.
  ContentWidgetInView? findContentWidget(ContentWidget widget) {
    final layout = _context.viewLayout;
    return switch (contentWidgets.findLineOf(widget)) {
      final lineNumber? => ContentWidgetInView(
        widget,
        left: 0,
        secondaryLeft: null,
        top:
            (layout.getVerticalOffsetForLineNumber(lineNumber) -
                    layout.currentScrollTop)
                .toDouble(),
        lineHeight: layout.getLineHeightForLineNumber(lineNumber).toDouble(),
      ),
      null => null,
    };
  }

  /// The widgets that are seen in the lanes of the glyph margin.
  List<GlyphWidgetInView> get glyphMarginWidgetsInView =>
      isLeft ? const [] : _glyphMargin.widgetsInView;

  /// Whether something else than a scroll hides [widget]: there is no glyph margin, its
  /// lines are folded away, or something else has its lane in the line where it would be
  /// now.
  bool isHiddenInGlyphMargin(GlyphMarginWidget widget) {
    if (!_context.configuration.options.get(.glyphMargin) ||
        glyphMarginWidgets.findLineOf(widget) == null) {
      return true;
    }
    final lines = _context.viewLayout.getLinesViewportData();
    final line = glyphMarginWidgets.findLineOf(
      widget,
      startLineNumber: lines.startLineNumber,
    );
    return line != null &&
        line <= lines.endLineNumber &&
        !glyphMarginWidgetsInView.any((it) => it.widget == widget);
  }

  /// Where a widget is in a lane of a line of the view. It is as high as a line without
  /// a height of its own, as in upstream.
  Rect getPlaceInGlyphMargin(int lineNumber, int laneIndex) {
    final ViewContext(:viewLayout, :configuration) = _context;
    return _glyphMargin.placeOf(
      laneIndex,
      top:
          (viewLayout.getVerticalOffsetForLineNumber(lineNumber) -
                  viewLayout.currentScrollTop)
              .toDouble(),
      height: configuration.options.get(.lineHeight).toDouble(),
    );
  }

  /// The room for the content widgets.
  WidgetRoom get widgetRoom {
    final Rect(:width, :height) = contentArea;
    return .inEditor(width: width, height: height);
  }

  /// How wide a widget is seen at least at its second place.
  double get widgetCharacterWidth => _context.configuration.options
      .get(.fontInfo)
      .typicalFullwidthCharacterWidth;

  /// The sides of those that each layer shows.
  final Map<Object, Map<ContentWidget, ContentWidgetSide>> _sides = {};

  /// The content widgets in [layer] are on [sides] now. Who listens hears of it after
  /// the frame.
  void setSidesOfWidgets(
    WidgetLayerLink<ContentWidget> layer,
    Map<ContentWidget, ContentWidgetSide> sides,
  ) {
    _sides[layer] = sides;
    _tellSides();
  }

  void _tellSides() {
    final sides = {
      for (final ofLayer in _sides.values)
        for (final MapEntry(key: widget, value: side) in ofLayer.entries)
          // The other layer has perhaps not heard yet that it has gone.
          if (contentWidgets.contains(widget)) widget: side,
    };
    if (contentWidgets.setSides(sides)) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => contentWidgets.tellSides(),
      );
    }
  }

  /// Where the text is seen, also below the scrollbar. It is empty where the margin and
  /// the minimap leave no room for the text, and can be behind the edge of the editor then.
  Rect get contentArea {
    final EditorLayoutInfo(:contentLeft, :contentWidth, :height) = layoutInfo;
    return Rect.fromLTWH(
      contentLeft.toDouble(),
      0,
      math.max(0, contentWidth).toDouble(),
      height.toDouble(),
    );
  }

  /// The widget that is in front at [place], if there is one.
  EditorWidget? widgetAt(Offset place) =>
      overlayWidgetsInWindow.findAt?.call(place) ??
      contentWidgetsInWindow.findAt?.call(place) ??
      overlayWidgetLayer.findAt?.call(place) ??
      contentWidgetLayer.findAt?.call(place);

  bool isOnOverlayWidget(Offset place) =>
      overlayWidgetLayer.findAt?.call(place) != null;

  /// The places of the zones that are in view. One that is folded away has none.
  Map<ViewZone, Rect> get zonesInView => {
    // Else they would be in two widgets.
    if (!isLeft)
      for (final (:id, afterLineNumber: _, :verticalOffset, :height)
          in _context.viewLayout.getWhitespaceViewportData())
        if (zones[id] case final zone? when height > 0)
          zone: _placeOfRoom(zone, verticalOffset, height),
  };

  /// The place of [zone], in view or not, or null if it has none. It is looked for
  /// among all rooms.
  Rect? placeOfZone(ViewZone zone) {
    final layout = _context.viewLayout;
    final id = zones.idOf(zone);
    final rooms = layout.whitespaces;
    final index = rooms.indexWhere((room) => room.id == id);
    return index < 0 || rooms[index].height == 0
        ? null
        : _placeOfRoom(
            zone,
            layout.getVerticalOffsetForWhitespaceIndex(index),
            rooms[index].height,
          );
  }

  Rect _placeOfRoom(ViewZone zone, int verticalOffset, int height) {
    final layout = _context.viewLayout;
    final content = zoneContentArea;
    return Rect.fromLTWH(
      zone.width == .text
          ? content.left - layout.currentScrollLeft
          : content.left,
      (verticalOffset - layout.currentScrollTop).toDouble(),
      zone.width == .text
          ? math.max(layout.scrollWidth.toDouble(), content.width)
          : content.width,
      height.toDouble(),
    );
  }

  /// Where the text is seen, beside the margin and the scrollbar.
  Rect get zoneContentArea {
    final EditorLayoutInfo(
      :contentLeft,
      :contentWidth,
      :verticalScrollbarWidth,
      :height,
    ) = _context.configuration.options.get(
      .layoutInfo,
    );
    return Rect.fromLTWH(
      contentLeft.toDouble(),
      0,
      math.max(0, contentWidth - verticalScrollbarWidth).toDouble(),
      height.toDouble(),
    );
  }

  /// Whether [zone], which is one of [zones], takes no room.
  bool isFolded(ViewZone zone) =>
      _context.viewLayout.getWhitespaceById(zones.idOf(zone)!)?.height == 0;

  /// Scrolls until [rect] of the picture is in view, as far as that is possible, and
  /// to the side only if it [isInText], which moves with it. Returns by how much.
  Offset reveal(Rect rect, {required bool isInText}) {
    final layout = _context.viewLayout;
    final area = zoneContentArea;
    final down = _missing(rect.top, rect.bottom - area.bottom);
    final right = isInText
        ? _missing(rect.left - area.left, rect.right - area.right)
        : 0.0;
    if (down == 0 && right == 0) {
      return .zero;
    }
    final (left, top) = (layout.currentScrollLeft, layout.currentScrollTop);
    layout.setScrollPosition(
      .immediate,
      scrollLeft: (left + right).roundToDouble(),
      scrollTop: (top + down).roundToDouble(),
    );
    return Offset(
      (layout.currentScrollLeft - left).toDouble(),
      (layout.currentScrollTop - top).toDouble(),
    );
  }

  /// The shorter way to bring something into view that begins [start] behind the
  /// beginning of the view and ends [end] behind its end. There is none if it is
  /// all in view or fills the view.
  static double _missing(double start, double end) =>
      clampDouble(0, math.min(start, end), math.max(start, end));

  /// Runs [build], which makes widgets while Flutter lays out. What it changes in the
  /// editor is shown with the next picture, and reported, as it belongs elsewhere.
  void whileBuilding(void Function() build) {
    final needsRender = onNeedsRender;
    var hasChanged = false;
    onNeedsRender = () => hasChanged = true;
    try {
      build();
    } finally {
      onNeedsRender = needsRender;
    }
    if (hasChanged) {
      onUnexpectedError(
        StateError('The editor was changed while a widget in it was built.'),
      );
      _renderWithNextFrame();
    }
  }

  /// Asks for a picture. A frame that goes on can be past the point at which it would
  /// still show the change, such as when a widget that goes away makes it.
  void _askForPicture() {
    if (SchedulerBinding.instance.schedulerPhase == .persistentCallbacks) {
      _renderWithNextFrame();
    }
    onNeedsRender?.call();
  }

  void _renderWithNextFrame() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if ((needsRender || _haveWidgetsChanged) && onNeedsRender != null) {
        onNeedsRender!();
        SchedulerBinding.instance.ensureVisualUpdate();
      }
    });
  }

  /// From the back to the front.
  late final List<EditorLayer> layers = [
    backgroundLayer,
    marginLayer,
    textLayer,
    cursorLayer,
    overviewRulerLayer,
    scrollLayer,
  ];

  /// What it is shown in, while it is.
  RenderBox? box;

  /// Where [range], which is in one line of the view, was painted the last time,
  /// or null if that is not in view. [transform] leads from the view to the window.
  ({Size size, Matrix4 transform, Rect rect})? placeOf(Range range) {
    final box = this.box;
    final start = _lines.visibleRangeForPosition(range.startPosition);
    final end = _lines.visibleRangeForPosition(range.endPosition);
    if (box == null || !box.hasSize || start == null || end == null) {
      return null;
    }
    final layout = _viewModel.viewLayout;
    final lineNumber = range.startLineNumber;
    final x =
        _context.configuration.options.get(.layoutInfo).contentLeft -
        layout.currentScrollLeft;
    final y =
        layout.getVerticalOffsetForLineNumber(lineNumber) -
        layout.currentScrollTop;
    return (
      size: box.size,
      transform: box.getTransformTo(null),
      rect: Rect.fromPoints(
        Offset(x + start.originalLeft, y.toDouble()),
        Offset(
          x + end.originalLeft,
          (y + layout.getLineHeightForLineNumber(lineNumber)).toDouble(),
        ),
      ),
    );
  }

  /// Called when [render] has something to do before the next picture.
  void Function()? onNeedsRender;
  bool _isRendering = false;
  late final _RenderRequest _renderRequest = _RenderRequest(this);

  /// Whether another one shows the editor now. A widget that still has this one
  /// paints it as it was, until it is built again, and makes nothing for its zones.
  bool get isLeft => _isLeft;
  bool _isLeft = false;

  /// For another one that shows the editor. What is left is to dispose of it.
  void leave() {
    _isLeft = true;
    _sides.clear();
    _tellSides();
    onNeedsRender = null;
    box = null;
    isShown = false;
  }

  /// Whether it is on the screen. Otherwise nothing moves by itself in it, apart
  /// from a smooth scroll that has begun, which goes to its end.
  bool get isShown => _isShown;
  bool _isShown = false;
  set isShown(bool value) {
    if (value != _isShown) {
      _isShown = value;
      // The window does not hide what belongs to a tab that is hidden.
      contentWidgetsInWindow.onNeedsPlaces?.call();
      overlayWidgetsInWindow.onNeedsPlaces?.call();
    }
    scrollbar.isShown = value;
    _cursors.isShown = value;
    wheel.isShown = value;
    if (!value) {
      wheel.stop();
      zoom.stop();
      mouse?.stop();
    }
  }

  this {
    // Before its parts, which find the new theme when they hear of it.
    _context.addEventHandler(this);
    _lines = ViewLines(_context, styleOfDecoration: _styleOfDecoration);
    _backgroundParts = [
      CurrentLineHighlight(_context),
      SelectionsOverlay(_context),
      indentGuides,
      DecorationsOverlay(_context, styleOf: _boxStyleOfDecoration),
      whitespace,
      wordWrapIndicator,
      Rulers(_context),
    ];
    _lineNumbers = LineNumbersOverlay(
      _context,
      styleOfDecoration: _styleOfDecoration,
    );
    _lineDecorations = LineDecorationsOverlay(
      _context,
      styleOf: _boxStyleOfDecoration,
      scheduleAtNextAnimationFrame: scheduleAtNextAnimationFrame,
      now: _now,
      onNeedsPaint: marginLayer.needsPaint,
    );
    _marginParts = [
      Margin(_context),
      CurrentLineMarginHighlight(_context),
      MarginDecorationsOverlay(_context, styleOf: _boxStyleOfDecoration),
      _lineDecorations,
      _lineNumbers,
    ];
    _cursors = ViewCursors(
      _context,
      scheduleAtNextAnimationFrame: scheduleAtNextAnimationFrame,
      now: _now,
      onNeedsPaint: cursorLayer.needsPaint,
    );
    scrollbar = EditorScrollbar(
      _context,
      scheduleAtNextAnimationFrame: scheduleAtNextAnimationFrame,
      now: _now,
      onNeedsPaint: scrollLayer.needsPaint,
    );
    _glyphMargin = GlyphMarginOverlay(
      _context,
      styleOf: _boxStyleOfDecoration,
      widgets: glyphMarginWidgets,
    );
    _scrollParts = [ScrollDecoration(_context), blockDecorations, scrollbar];
    wheel = WheelScroller(
      _context,
      scheduleAtNextAnimationFrame: scheduleAtNextAnimationFrame,
      now: _now,
    );
    zoom = WheelZoom(
      _context,
      scheduleAtNextAnimationFrame: scheduleAtNextAnimationFrame,
      now: _now,
    );
    mouse = editor == null
        ? null
        : MouseHandler(
            _context,
            ViewController(editor),
            targets: _targets,
            zones: zones,
            getTargetAt: (x, y) => getTargetAt(Offset(x, y)),
            scheduleAtNextAnimationFrame: scheduleAtNextAnimationFrame,
            now: _now,
            eventsOfEditor: mouseEvents,
          );
    _context.addEventHandler(_renderRequest);
    _widgetListeners
      ..add(screenReaderContent)
      ..add(
        contentWidgets.onDidChange.listen(
          (_) =>
              _onWidgetsChanged([contentWidgetLayer, contentWidgetsInWindow]),
        ),
      )
      ..add(
        overlayWidgets.onDidChange.listen(
          (_) =>
              _onWidgetsChanged([overlayWidgetLayer, overlayWidgetsInWindow]),
        ),
      )
      ..add(
        glyphMarginWidgets.onDidChange.listen((_) {
          // They can need other lanes, and hide a sign.
          _glyphMargin.forceShouldRender();
          _onWidgetsChanged([glyphMarginWidgetLayer]);
        }),
      );
    PaintingBinding.instance.systemFonts.addListener(_onFontsChanged);
  }

  @override
  void dispose() {
    onNeedsRender = null;
    _widgetListeners.dispose();
    _hasOverflowingWidgets.dispose();
    PaintingBinding.instance.systemFonts.removeListener(_onFontsChanged);
    wheel.dispose();
    zoom.dispose();
    mouse?.dispose();
    _mouseStyle.dispose();
    _context
      ..removeEventHandler(this)
      ..removeEventHandler(_renderRequest);
    _renderRequest.dispose();
    _lines.dispose();
    for (final part in _parts) {
      part.dispose();
    }
    for (final layer in layers) {
      layer.dispose();
    }
    super.dispose();
  }

  ViewModel get _viewModel => _context.viewModel;

  @override
  void handleEvents(List<ViewEvent> events) {
    _hasFailed = false;
    for (final event in events) {
      switch (event) {
        case ViewThemeChangedEvent(:final theme):
          _context.theme.value = theme;
        case ViewConfigurationChangedEvent():
          _mouseStyle.value = _context.configuration.options.get(.mouseStyle);
        case ViewZonesChangedEvent():
          zoneLayer.haveSomeGone = true;
        case _:
      }
    }
  }

  void _onFontsChanged() {
    _hasFailed = false;
    _lines.onFontsChanged();
    _lineNumbers.onFontsChanged();
    // They ask the lines where the characters are.
    for (final part in [..._backgroundParts, _cursors]) {
      part.forceShouldRender();
    }
    for (final part in _parts.whereType<DecorationPainter>()) {
      part.forgetIcons();
    }
    backgroundLayer.needsPaint();
    marginLayer.needsPaint();
    scrollLayer.needsPaint();
    _askForPicture();
  }

  // ---- A frame

  /// Whether [render] has something to do.
  bool get needsRender =>
      _lines.shouldRender || _parts.any((part) => part.shouldRender);

  /// Prepares what has changed since the last time, and has it painted. Returns
  /// whether the next picture has to go on with it.
  ///
  /// It does not throw: an error is reported. What failed is tried again when
  /// something changes, and not by itself, as it could fail with each picture.
  bool render() {
    if (_isRendering) {
      return false;
    }
    _isRendering = true;
    _failedParts.clear();
    // What has failed is not tried again for this picture.
    bool goesOn() =>
        _lines.shouldRender ||
        _parts.any((it) => it.shouldRender && !_failedParts.contains(it));
    try {
      for (var i = 0; i < _kMaxRounds && goesOn(); i++) {
        _prepare();
        if (_lines.hasFailed) {
          return false;
        }
      }
      return goesOn();
    } catch (error, stackTrace) {
      _hasFailed = true;
      onUnexpectedError(error, stackTrace);
      return false;
    } finally {
      _hasFailed = _hasFailed || _lines.hasFailed || _failedParts.isNotEmpty;
      _isRendering = false;
    }
  }

  /// Whether something could not be prepared, and nothing has changed since.
  bool _hasFailed = false;

  /// Before a question about what is in view: the text may have changed since the
  /// last picture.
  void _prepareAnswer() {
    if (!_hasFailed) {
      render();
    }
  }

  /// How often something was prepared. Until it changes, all is where it was.
  int get preparedCount => _preparedCount;
  int _preparedCount = 0;

  void _prepare() {
    _preparedCount++;
    final ViewContext(:viewLayout, :configuration) = _context;
    // It can move the text, and wrap it at another place.
    configuration.glyphMarginDecorationLaneCount = _glyphLanes.update();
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
    final hadFailed = _lines.hasFailed;
    if (_lines.shouldRender) {
      _lines.prepare(viewport);
      textLayer.needsPaint();
    }
    // No event tells that a decoration has made a line higher.
    final linePlaces = [
      // Other lines can stand where some stood before.
      lines.startLineNumber,
      for (final (i, offset) in lines.relativeVerticalOffset.indexed) ...[
        offset,
        viewLayout.getLineHeightForLineNumber(lines.startLineNumber + i),
      ],
    ];
    final hasMoved = !listEquals(linePlaces, _linePlaces);
    // The lines may have scrolled while they were prepared, and the parts were
    // prepared for those that were in view before. On a line that has failed they
    // found no characters.
    if (hasMoved || hadFailed) {
      _linePlaces = linePlaces;
      for (final part in [
        ..._backgroundParts,
        ..._marginParts,
        _cursors,
        _glyphMargin,
        blockDecorations,
      ]) {
        part.forceShouldRender();
      }
    }
    final context = RenderingContext(viewLayout, viewport, _lines);
    // The lines may have scrolled, so that it concerns more parts now.
    for (final (parts, layer) in [
      (_backgroundParts, backgroundLayer),
      (_marginParts, marginLayer),
    ]) {
      if (_prepareParts(parts, context) || hasMoved) {
        layer.needsPaint();
      }
    }
    _prepareParts([_cursors], context);
    if (_failedParts.contains(_cursors)) {
      cursorLayer.needsPaint();
    }
    if (_prepareParts([overviewRuler], context)) {
      overviewRulerLayer.needsPaint();
    }
    if (_prepareParts([_glyphMargin, ..._scrollParts], context) ||
        hasMoved && _glyphMargin.hasSigns) {
      scrollLayer.needsPaint();
    }
  }

  /// Returns whether one of [parts] has to be painted. One that fails does not
  /// keep the others from it.
  bool _prepareParts(List<ViewPart> parts, RenderingContext context) {
    var needsPaint = false;
    for (final part in parts) {
      if (!part.shouldRender || _failedParts.contains(part)) {
        continue;
      }
      try {
        part.prepareRender(context);
        part.onDidRender();
        needsPaint = needsPaint || part.hasChanged;
      } catch (error, stackTrace) {
        needsPaint = true;
        _failedParts.add(part);
        onUnexpectedError(error, stackTrace);
      }
    }
    return needsPaint;
  }

  /// Paints [parts] one above the other. One that fails does not keep the others
  /// from it.
  void _paintParts(List<ViewPart> parts, Canvas canvas, Size size) {
    for (final part in parts) {
      if (_failedParts.contains(part)) {
        continue;
      }
      final count = canvas.getSaveCount();
      try {
        part.paint(canvas, size);
      } catch (error, stackTrace) {
        canvas.restoreToCount(count);
        onUnexpectedError(error, stackTrace);
      }
    }
  }

  void _paintBackground(Canvas canvas, Size size) {
    final background = _context.theme.getColor(kEditorBackground)?.toUi();
    void fill() {
      if (background != null) {
        canvas.drawRect(Offset.zero & size, Paint()..color = background);
      }
    }

    fill();
    if (background != null && background.a < 1) {
      // As in the margin, whose color lies on that of the editor
      final EditorLayoutInfo(:contentLeft) = _context.configuration.options.get(
        .layoutInfo,
      );
      _clip(
        canvas,
        size,
        Rect.fromLTRB(contentLeft.toDouble(), 0, size.width, size.height),
        fill,
      );
    }
    _clipToContent(
      canvas,
      size,
      () => _paintParts(_backgroundParts, canvas, size),
    );
  }

  void _paintMargin(Canvas canvas, Size size) => _clipToMargin(
    canvas,
    size,
    () => _paintParts(_marginParts, canvas, size),
  );

  /// Leaves out what [paint] paints beside the margin.
  void _clipToMargin(Canvas canvas, Size size, void Function() paint) {
    final EditorLayoutInfo(:contentLeft, :height) = _context
        .configuration
        .options
        .get(.layoutInfo);
    _clip(
      canvas,
      size,
      Rect.fromLTWH(0, 0, contentLeft.toDouble(), height.toDouble()),
      paint,
    );
  }

  /// Leaves out what [paint] paints beside the text.
  void _clipToContent(Canvas canvas, Size size, void Function() paint) =>
      _clip(canvas, size, contentArea, paint);

  /// Leaves out what [paint] paints outside of [box] or of the editor, which has [size].
  /// What is cut off ends at a whole pixel of the screen.
  ///
  /// Each layer is cut here alone, while VS Code has one more box around all of them
  /// (`overflow-guard`). The margin can be wider than the editor, which can be smaller
  /// than the smallest layout.
  void _clip(Canvas canvas, Size size, Rect box, void Function() paint) {
    final seen = box.intersect(Offset.zero & size);
    // It can end before it begins, and a clip would put its edges in order.
    if (seen.isEmpty) {
      return;
    }
    final FontInfo(:pixelRatio) = _context.configuration.options.get(.fontInfo);
    canvas
      ..save()
      ..clipRect(snapToPixels(seen, pixelRatio));
    paint();
    canvas.restore();
  }

  void _paintText(Canvas canvas, Size size, TextPicture picture) {
    final area = contentArea;
    _clip(canvas, size, area, () {
      canvas.translate(area.left, 0);
      _lines.paint(canvas, area.size, picture);
    });
  }

  // ---- For the editor

  late final MouseTargetFinder _targets = MouseTargetFinder(
    _context,
    _PaintedText(_lines, _cursors),
  );

  EditorLayoutInfo get layoutInfo =>
      _context.configuration.options.get(.layoutInfo);

  /// What is at a place of the editor, in lines and columns of the view.
  MouseTarget getTargetAt(Offset place) {
    _prepareAnswer();
    return _targets.find(
      place.dx,
      place.dy,
      widget: widgetAt(place),
      isOnScrollbar: isOnScrollbar(place),
      isOnLineDecoration: _lineDecorations.contains(
        place,
        isCovered: _glyphMargin.covers,
      ),
    );
  }

  /// Also on the ruler, which belongs to the scrollbar while that is not seen too.
  bool isOnScrollbar(Offset place) =>
      scrollbar.contains(place) || overviewRuler.contains(place);

  PointerPlace getPointerPlaceAt(Offset place) {
    if (mouse == null || isOnScrollbar(place) || widgetAt(place) != null) {
      return .elsewhere;
    }
    if (place.dx >= layoutInfo.contentLeft) {
      return _isOnPlaceholder(place) ? .onControl : .onText;
    }
    return switch (getTargetAt(place)) {
      EmptyTarget() => .besideText,
      MarginTarget(part: .lineDecorations)
          when _lineDecorations.hasArrowAt(place) =>
        .onControl,
      _ => .elsewhere,
    };
  }

  /// In the text as it was painted the last time.
  bool _isOnPlaceholder(Offset place) {
    final viewLayout = _context.viewLayout;
    final y = viewLayout.currentScrollTop + place.dy;
    final lineNumber = viewLayout.getLineNumberAtVerticalOffset(y);
    final top = viewLayout.getVerticalOffsetForLineNumber(lineNumber);
    return top <= y &&
        y < top + viewLayout.getLineHeightForLineNumber(lineNumber) &&
        _lines.hasPlaceholderAt(
          lineNumber,
          viewLayout.currentScrollLeft + place.dx - layoutInfo.contentLeft,
        );
  }

  /// The mouse is at a place of the editor, or with null not over it.
  void onMouseOver(Offset? place) => _lineDecorations.isMouseOverMargin =
      place != null &&
      place.dx < layoutInfo.contentLeft &&
      widgetAt(place) == null;

  /// Where a place of the text is from the left, or null if it is not in view.
  int? getOffsetForColumn(Position position) {
    final ViewModel(:model, :coordinatesConverter) = _viewModel;
    final viewPosition = coordinatesConverter
        .convertModelPositionToViewPosition(model.validatePosition(position));
    _prepareAnswer();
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
    _prepareAnswer();
    return _lines.getLineWidth(viewLineNumber);
  }
}
