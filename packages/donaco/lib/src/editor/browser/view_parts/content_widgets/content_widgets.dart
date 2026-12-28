import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/core/position.dart';
import '../../../common/model.dart';
import '../../../common/text_model_events.dart';
import '../../../common/view_model/view_model_impl.dart';
import '../editor_widgets.dart';
import '../text_anchor.dart';

/// Where a [ContentWidget] stands beside its place in the text.
enum ContentWidgetSide { above, below, exact }

/// Where a [ContentWidget] wants to stand.
enum ContentWidgetPreference(
  final ContentWidgetSide _first, [
  final ContentWidgetSide? _second,
]) {
  /// Above its line, also if there is not enough room.
  above(.above),

  /// Below its line, also if there is not enough room.
  below(.below),

  /// Above its line. Below if only there is enough room.
  aboveElseBelow(.above, .below),

  /// Below its line. Above if only there is enough room.
  belowElseAbove(.below, .above),

  /// Above its line. Over the text, as [exact], if there is not enough room.
  aboveElseExact(.above, .exact),

  /// Below its line. Over the text, as [exact], if there is not enough room.
  belowElseExact(.below, .exact),

  /// With its corner at the place, over the text.
  exact(.exact),
}

/// A place in the text for a [ContentWidget].
@immutable
class const ContentWidgetPosition(
  final Position position, {

  /// Another place in the same line, which the widget touches too if it can. Without
  /// it, or in another line, the widget begins at [position].
  final Position? secondaryPosition,
  required final ContentWidgetPreference preference,

  /// Which side of a text that is only shown is meant, when it stands at
  /// [position].
  final PositionAffinity? affinity,
}) {
  @override
  bool operator ==(Object other) =>
      other is ContentWidgetPosition &&
      position == other.position &&
      secondaryPosition == other.secondaryPosition &&
      preference == other.preference &&
      affinity == other.affinity;

  @override
  int get hashCode =>
      Object.hash(position, secondaryPosition, preference, affinity);
}

/// Something at a place in the text, such as a list of suggestions or a message.
///
/// It follows its text: behind a column it stays with what stands in front of it. In a
/// part of the text that is replaced it keeps the number of its line, but does not
/// leave what was put there.
class ContentWidget({
  /// Without one it is not shown.
  ContentWidgetPosition? position,
  super.overflowsEditor,

  /// Whether a click on it gives the text the focus. It moves no cursor.
  final bool focusesText = false,

  /// Whether it keeps its state while its place is out of view or folded away.
  /// Otherwise it is made anew when that comes back. One that has the focus is kept
  /// while it is only out of view.
  final bool keepsWidget = false,
  super.content,
}) extends EditorWidget {
  TextAnchor? _primary;
  TextAnchor? _secondary;
  late ContentWidgetPreference _preference;
  PositionAffinity? _affinity;

  this {
    _setPosition(position);
  }

  void _setPosition(ContentWidgetPosition? value) {
    _primary = _createAnchor(value?.position);
    _secondary = _createAnchor(value?.secondaryPosition);
    if (value != null) {
      _preference = value.preference;
      _affinity = value.affinity;
    }
  }

  static TextAnchor? _createAnchor(Position? position) => position == null
      ? null
      : TextAnchor(position.lineNumber, position.column);

  static Position _toPosition(TextAnchor anchor) =>
      Position(anchor.lineNumber, anchor.column!);

  /// Where it is in the text as that is now, or null if it is not shown.
  ContentWidgetPosition? get position => switch (_primary) {
    final primary? => ContentWidgetPosition(
      _toPosition(primary),
      secondaryPosition: switch (_secondary) {
        final secondary? => _toPosition(secondary),
        null => null,
      },
      preference: _preference,
      affinity: _affinity,
    ),
    null => null,
  };

  set position(ContentWidgetPosition? value) {
    if (value != position) {
      _setPosition(value);
      hasMoved();
    }
  }

  /// The side on which it is shown, or null while it is not. It is known when the size
  /// is: who paints something by it, such as an arrow, reads it while painting.
  ContentWidgetSide? get side => _side;
  ContentWidgetSide? _side;
  ContentWidgetSide? _toldSide;

  /// It is shown on another side, or not any more. This is told after the picture, but
  /// not when it has been taken out of the editor.
  Event<ContentWidgetSide?> get onDidChangeSide => _onDidChangeSide.event;
  late final Emitter<ContentWidgetSide?> _onDidChangeSide = Emitter();
}

/// The widgets at places in the text of an editor.
class ContentWidgets() extends EditorWidgets<ContentWidget> {
  final MutableDisposable<IDisposable> _listener = MutableDisposable();

  /// Those that have a side.
  Iterable<ContentWidget> _shown = const [];

  @override
  void dispose() {
    _listener.dispose();
    setSides(const {});
    super.dispose();
  }

  @override
  void remove(ContentWidget widget) {
    if (contains(widget)) {
      widget
        .._side = null
        .._toldSide = null;
      // Another editor can show it from now on.
      _shown = [
        for (final it in _shown)
          if (it != widget) it,
      ];
    }
    super.remove(widget);
  }

  /// Has to be called by the view with those that it shows, before it paints them.
  /// Returns whether [tellSides] has something to do.
  bool setSides(Map<ContentWidget, ContentWidgetSide> sides) {
    final before = _shown;
    for (final widget in before) {
      widget._side = null;
    }
    for (final MapEntry(key: widget, value: side) in sides.entries) {
      widget._side = side;
    }
    _shown = sides.keys;
    return before
        .followedBy(_shown)
        .any((widget) => widget._toldSide != widget._side);
  }

  /// Tells who listens of the sides that have changed since the last time.
  void tellSides() {
    for (final widget in all.toList()) {
      if (widget._toldSide != widget._side) {
        widget._toldSide = widget._side;
        widget._onDidChangeSide.fire(widget._side);
      }
    }
  }

  @override
  void attachTo(ViewModel? viewModel) {
    super.attachTo(viewModel);
    _listener.value = viewModel?.onDidFollowText.listen(_followText);
  }

  /// Each place is then one that is in the text.
  @override
  void update(Iterable<ContentWidget> widgets) {
    if (viewModel?.model case final text?) {
      for (final ContentWidget(:_primary, :_secondary) in widgets) {
        _primary?.validateIn(text);
        _secondary?.validateIn(text);
      }
    }
  }

  void _followText(ModelContentChangedEvent event) {
    if (event.isEolChange || isEmpty) {
      return;
    }
    if (event.isFlush) {
      update(all);
      return;
    }
    final text = viewModel!.model;
    final changes = TextAnchorChanges(event.changes);
    for (final ContentWidget(:_primary, :_secondary) in all) {
      for (final anchor in [?_primary, ?_secondary]) {
        if (changes.move(anchor)) {
          anchor.validateIn(text);
        }
      }
    }
  }

  /// Whether [widget] has no place that can be scrolled into view, as without a text.
  bool isFolded(ContentWidget widget) => switch ((viewModel, widget._primary)) {
    (final viewModel?, final primary?) =>
      !viewModel.coordinatesConverter.modelPositionIsVisible(
        ContentWidget._toPosition(primary),
      ),
    _ => true,
  };

  /// The first line of the view with the place of [widget], or null if it [isFolded].
  int? findLineOf(ContentWidget widget) => isFolded(widget)
      ? null
      : viewModel!.coordinatesConverter
            .convertModelPositionToViewPosition(
              ContentWidget._toPosition(widget._primary!),
              affinity: widget._affinity,
            )
            .lineNumber;

  /// Those whose place is in one of the lines of the view from [startLineNumber] to
  /// [endLineNumber]. [getLeftOf] says where a cursor would stand in one of these
  /// lines, from the start of the text, or null if nothing is shown there.
  List<ContentWidgetInView> findInView({
    required int startLineNumber,
    required int endLineNumber,
    required double? Function(Position position) getLeftOf,
  }) {
    final viewModel = this.viewModel;
    if (viewModel == null || isEmpty) {
      return const [];
    }
    final ViewModel(coordinatesConverter: converter, :viewLayout) = viewModel;
    int toModel(int lineNumber) => converter
        .convertViewPositionToModelPosition(Position(lineNumber, 1))
        .lineNumber;
    final first = toModel(startLineNumber);
    final last = toModel(endLineNumber);

    /// In the view, or null if it is out of these lines or folded away.
    Position? toView(TextAnchor? anchor, PositionAffinity? affinity) {
      if (anchor == null ||
          anchor.lineNumber < first ||
          anchor.lineNumber > last) {
        return null;
      }
      final position = ContentWidget._toPosition(anchor);
      if (!converter.modelPositionIsVisible(position)) {
        return null;
      }
      final inView = converter.convertModelPositionToViewPosition(
        position,
        affinity: affinity,
      );
      return inView.lineNumber < startLineNumber ||
              inView.lineNumber > endLineNumber
          ? null
          : inView;
    }

    final result = <ContentWidgetInView>[];
    for (final widget in all) {
      final ContentWidget(:_primary, :_secondary, :_affinity) = widget;
      final position = toView(_primary, _affinity);
      if (position == null) {
        continue;
      }
      double? leftOf(Position position) =>
          // In front of a text that is only shown at the start of the line.
          position.column == 1 && _affinity == .leftOfInjectedText
          ? 0
          : getLeftOf(position);

      final left = leftOf(position);
      if (left == null) {
        continue;
      }
      final secondary = toView(_secondary, _affinity);
      final lineNumber = position.lineNumber;
      final scrollLeft = viewLayout.currentScrollLeft;
      result.add(
        ContentWidgetInView(
          widget,
          left: left - scrollLeft,
          secondaryLeft: switch (secondary) {
            final secondary? when secondary.lineNumber == lineNumber =>
              switch (leftOf(secondary)) {
                final left? => left - scrollLeft,
                null => null,
              },
            _ => null,
          },
          top:
              (viewLayout.getVerticalOffsetForLineNumber(lineNumber) -
                      viewLayout.currentScrollTop)
                  .toDouble(),
          lineHeight: viewLayout
              .getLineHeightForLineNumber(lineNumber)
              .toDouble(),
        ),
      );
    }
    return result;
  }
}

/// Where the line of a [widget] is. It is counted in pixels from the corner of the
/// text that is in view, or of what a [WidgetRoom] is counted from.
class const ContentWidgetInView(
  final ContentWidget widget, {
  required final double left,
  required final double? secondaryLeft,
  required final double top,
  required final double lineHeight,
}) {
  /// The same counted from the corner of a window. There the corner of the text that is
  /// in view is at [left] and [top], and everything in it is [scale] times as large.
  ContentWidgetInView inWindow({
    required double left,
    required double top,
    double scale = 1,
  }) => ContentWidgetInView(
    widget,
    left: left + this.left * scale,
    secondaryLeft: switch (secondaryLeft) {
      final other? => left + other * scale,
      null => null,
    },
    top: top + this.top * scale,
    lineHeight: lineHeight * scale,
  );

  /// Where a widget with this size stands. It touches both places if it can, with at
  /// least [characterWidth] at the second one.
  WidgetPlace placeIn(
    WidgetRoom room, {
    required double width,
    required double height,
    required double characterWidth,
  }) {
    // Part of a pixel less would cut something off.
    width = width.ceilToDouble();
    height = height.ceilToDouble();
    final start = switch (secondaryLeft) {
      final other? when other < left => math.max(
        other,
        left - width + characterWidth,
      ),
      final other? => math.min(other, left + width - characterWidth),
      null => left,
    };
    final below = top + lineHeight;
    final ContentWidgetPreference(:_first, :_second) = widget._preference;
    bool hasRoom(ContentWidgetSide side) => switch (side) {
      .above => top - height >= room._top,
      .below => below + height <= room._bottom,
      .exact => true,
    };
    final side = _second != null && !hasRoom(_first) && hasRoom(_second)
        ? _second
        : _first;
    return WidgetPlace(
      side: side,
      left: side == .exact ? start : room._moveIn(start, width),
      top: switch (side) {
        .above when room._isWindow => math.max(top - height, room._top),
        .above => top - height,
        .below => below,
        .exact => top,
      },
    );
  }
}

/// The corner of a widget, counted as its [WidgetRoom], and its side of the line.
class const WidgetPlace({
  required final ContentWidgetSide side,
  required final double left,
  required final double top,
});

/// How much of a window stays free on the left and right side of a widget.
const _kPaddingBesideWidget = 15.0;

/// The same above and below it.
const _kPaddingAboveWidget = 22.0;

/// The room for a [ContentWidget].
class const WidgetRoom._({
  required final double _left,
  required final double _top,
  required final double _right,
  required final double _bottom,
  required final double _editorLeft,
  required final double _editorRight,
  required final bool _isWindow,
}) {
  /// The part of an editor in which the text is seen. The places are counted from its
  /// corner.
  const new inEditor({required double width, required double height})
    : this._(
        left: 0,
        top: 0,
        right: width,
        bottom: height,
        editorLeft: double.negativeInfinity,
        editorRight: double.infinity,
        isWindow: false,
      );

  /// A window, of which these are the edges of what nothing else covers. There is
  /// always some room left at them, and the widget touches the editor.
  const new inWindow({
    required double left,
    required double top,
    required double right,
    required double bottom,
    required double editorLeft,
    required double editorRight,
  }) : this._(
         left: left + _kPaddingBesideWidget,
         top: top + _kPaddingAboveWidget,
         right: right - _kPaddingBesideWidget,
         bottom: bottom - _kPaddingAboveWidget,
         editorLeft: editorLeft,
         editorRight: editorRight,
         isWindow: true,
       );

  /// The largest size with which a widget is seen as a whole.
  double get maxWidth => math.max(0, _right - _left);
  double get maxHeight => math.max(0, _bottom - _top);

  /// The left side of something with [width] that wants to begin at [left].
  double _moveIn(double left, double width) => math.max(
    math.min(left, math.min(_right, _editorRight + width) - width),
    math.max(_left, _editorLeft - width),
  );
}
