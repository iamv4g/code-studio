import 'dart:math' as math;

import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';
import '../../../common/text_model_events.dart';
import '../../../common/view_layout/view_lines_viewport_data.dart';
import '../../../common/view_model/view_model_decoration.dart';
import '../../../common/view_model/view_model_impl.dart';
import '../editor_widgets.dart';
import '../text_anchor.dart';

/// Something in the margin at the left of the numbers, such as a button that takes a
/// change back.
///
/// It belongs to the lines from [lineNumber] to [endLineNumber], which it follows when
/// the text changes, and stands beside the first one of them that is in view. It has
/// its lane also where no builder shows it.
class GlyphMarginWidget({
  required int lineNumber,

  /// Only [lineNumber] without one, also after that line has been split.
  int? endLineNumber,
  GlyphMarginLane lane = .center,
  int zIndex = 0,
  super.content,
}) extends EditorWidget {
  final TextAnchor _start = .forLine(lineNumber);
  TextAnchor? _end = endLineNumber == null
      ? null
      : TextAnchor(endLineNumber, null);
  GlyphMarginLane _lane = lane;
  int _zIndex = zIndex;

  int get lineNumber => _start.lineNumber;
  int get endLineNumber => switch (_end) {
    final end? => math.max(lineNumber, end.lineNumber),
    null => lineNumber,
  };

  /// Only [lineNumber] without an [endLineNumber], also after that line has been split.
  void moveTo(int lineNumber, {int? endLineNumber}) {
    if (lineNumber != this.lineNumber || endLineNumber != _end?.lineNumber) {
      _start.moveTo(lineNumber, 1);
      _end = endLineNumber == null ? null : TextAnchor(endLineNumber, null);
      hasMoved();
    }
  }

  GlyphMarginLane get lane => _lane;
  set lane(GlyphMarginLane value) {
    if (value != _lane) {
      _lane = value;
      hasMoved();
    }
  }

  /// Of several widgets and signs in one lane only the one with the highest is seen,
  /// with the same one the widget that was added first.
  int get zIndex => _zIndex;
  set zIndex(int value) {
    if (value != _zIndex) {
      _zIndex = value;
      hasMoved();
    }
  }
}

/// The widgets in the glyph margin of an editor.
class GlyphMarginWidgets() extends WidgetsInText<GlyphMarginWidget> {
  int _version = 0;

  @override
  Iterable<TextAnchor> anchorsOf(GlyphMarginWidget widget) => [
    widget._start,
    ?widget._end,
  ];

  @override
  void update(Iterable<GlyphMarginWidget> widgets) {
    super.update(widgets);
    _version++;
  }

  @override
  void followText(ModelContentChangedEvent event) {
    final before = [for (final it in all) (it.lineNumber, it.endLineNumber)];
    super.followText(event);
    // Most letters move none.
    if (all.indexed.any(
      (it) => (it.$2.lineNumber, it.$2.endLineNumber) != before[it.$1],
    )) {
      _version++;
    }
  }

  /// The first line of the view that belongs to [widget] and is not above
  /// [startLineNumber]. Null if all are above it or folded away, or without a text.
  ///
  /// The last line of the text that belongs to it counts only where it begins, as for a
  /// decoration.
  int? findLineOf(GlyphMarginWidget widget, {int startLineNumber = 1}) {
    final viewModel = this.viewModel;
    if (viewModel == null) {
      return null;
    }
    final converter = viewModel.coordinatesConverter;
    int toModel(int lineNumber) => converter
        .convertViewPositionToModelPosition(Position(lineNumber, 1))
        .lineNumber;

    /// Where the first line of the text from [lineNumber] on begins that is not folded
    /// away, if it belongs to the widget.
    ({int line, int inView})? findFrom(int lineNumber) {
      if (lineNumber > widget.endLineNumber) {
        return null;
      }
      final position = Position(lineNumber, 1);
      // For one that is folded away it is the line above, if there is one.
      final near = converter
          .convertModelPositionToViewPosition(
            position,
            // An injected text at the start can fill whole rows. Several lines begin
            // behind it, as a sign on them does, and a single one with it, as upstream.
            affinity:
                lineNumber == widget.lineNumber &&
                    lineNumber < widget.endLineNumber
                ? .right
                : .left,
          )
          .lineNumber;
      if (converter.modelPositionIsVisible(position)) {
        return (line: lineNumber, inView: near);
      }
      final inView = toModel(near) > lineNumber ? near : near + 1;
      if (inView > viewModel.lineCount) {
        return null;
      }
      final line = toModel(inView);
      return line > widget.endLineNumber ? null : (line: line, inView: inView);
    }

    final first = findFrom(
      math.max(widget.lineNumber, toModel(startLineNumber)),
    );
    if (first == null || first.inView >= startLineNumber) {
      return first?.inView;
    }
    // The start is in one of its lines, but not in the first row of that.
    return first.line < widget.endLineNumber ? startLineNumber : null;
  }
}

/// Keeps the lanes of [_viewModel] for the signs that decorations have in the
/// glyph margin, and for [_widgets].
class GlyphLanes(
  final ViewModel _viewModel,
  final GlyphMarginWidgets _widgets,
) {
  (int, int)? _version;

  /// Finds the lanes again if a sign or a widget has come, gone or moved to another
  /// line. Has to be called before each picture. Returns how many lanes the margin
  /// needs.
  ///
  /// Upstream finds them again after each letter.
  int update() {
    final ViewModel(:model, glyphLanes: lanes) = _viewModel;
    final version = (model.marginDecorationsVersion, _widgets._version);
    if (version != _version) {
      final signs = model.getAllMarginDecorations();
      lanes.reset(
        [
          for (final it in signs) it.range.endLineNumber,
          for (final it in _widgets.all) it.endLineNumber,
        ].fold(0, math.max),
      );
      // First the lanes that all lines have, so that they count in each. Upstream
      // counts them only from the line of their sign on, until the next letter.
      for (final isPersistent in const [true, false]) {
        for (final ModelDecoration(:range, :options) in signs) {
          // It is there wherever a decoration has a sign.
          final ModelDecorationGlyphMarginOptions(:position, :persistLane) =
              options.glyphMargin!;
          if (persistLane == isPersistent) {
            lanes.push(position, range, persist: isPersistent);
          }
        }
      }
      for (final GlyphMarginWidget(:lane, :lineNumber, :endLineNumber)
          in _widgets.all) {
        lanes.push(lane, Range(lineNumber, 1, endLineNumber, 1));
      }
      _version = version;
    }
    return lanes.requiredLanes;
  }
}

/// What decorations have in one lane of a line in view.
class const Glyph({
  /// The place of the lane among those of the line.
  required final int laneIndex,

  /// The classes of all decorations that are seen here, with spaces between them.
  required final String className,
});

/// A widget in one lane of a line in view.
class const GlyphWidgetInView(
  final GlyphMarginWidget widget, {

  /// Of the view.
  required final int lineNumber,

  /// The place of the lane among those of the line.
  required final int laneIndex,
});

extension GlyphsInView on ViewportData {
  /// What is seen in the lanes: the signs of each line that has some, from the left,
  /// and the widgets.
  ///
  /// Of several in one lane those with the highest `zIndex` are seen: a widget, or all
  /// signs together.
  ({Map<int, List<Glyph>> signs, List<GlyphWidgetInView> widgets}) findGlyphs(
    ViewModel viewModel,
    GlyphMarginWidgets widgets,
  ) {
    final hasSigns = viewModel.model.hasMarginDecorations;
    if (!hasSigns && widgets.isEmpty) {
      // Many others can be in view, such as what a search has found.
      return const (signs: {}, widgets: []);
    }
    int findLane(int lineNumber, GlyphMarginLane lane) => viewModel.glyphLanes
        .getLanesAtLine(
          viewModel.coordinatesConverter
              .convertViewPositionToModelPosition(Position(lineNumber, 0))
              .lineNumber,
        )
        .indexOf(lane);
    // The widget that is seen in a lane of a line, if no sign is above it
    final ofWidgets = <(int lineNumber, int laneIndex), GlyphMarginWidget>{};
    for (final widget in widgets.all) {
      final line = widgets.findLineOf(widget, startLineNumber: startLineNumber);
      if (line != null && line <= endLineNumber) {
        ofWidgets.update(
          (line, findLane(line, widget.lane)),
          (it) => widget.zIndex > it.zIndex ? widget : it,
          ifAbsent: () => widget,
        );
      }
    }
    // The classes in a lane of a line, with their zIndex
    final found = <int, Map<int, (int zIndex, Set<String> classNames)>>{};
    for (final decoration
        in hasSigns
            ? getDecorationsInViewport()
            : const <ViewModelDecoration>[]) {
      final ModelDecorationOptions(
        :glyphMarginClassName,
        :glyphMargin,
        :zIndex,
      ) = decoration.options;
      if (glyphMarginClassName == null) {
        continue;
      }
      final Range(startLineNumber: first, endLineNumber: last) =
          decoration.range;
      for (
        var line = math.max(first, startLineNumber);
        line <= math.min(last, endLineNumber);
        line++
      ) {
        final lane = findLane(line, glyphMargin!.position);
        if (ofWidgets[(line, lane)] case final widget?) {
          if (widget.zIndex >= zIndex) {
            continue;
          }
          ofWidgets.remove((line, lane));
        }
        final ofLine = found[line] ??= {};
        final before = ofLine[lane];
        if (before == null || zIndex > before.$1) {
          ofLine[lane] = (zIndex, {glyphMarginClassName});
        } else if (zIndex == before.$1) {
          before.$2.add(glyphMarginClassName);
        }
      }
    }
    return (
      signs: {
        for (final MapEntry(key: line, value: ofLine) in found.entries)
          line: [
            for (final lane in ofLine.keys.toList()..sort())
              Glyph(
                laneIndex: lane,
                className: (ofLine[lane]!.$2.toList()..sort()).join(' '),
              ),
          ],
      },
      widgets: [
        for (final MapEntry(key: (lineNumber, laneIndex), value: widget)
            in ofWidgets.entries)
          GlyphWidgetInView(
            widget,
            lineNumber: lineNumber,
            laneIndex: laneIndex,
          ),
      ],
    );
  }
}
