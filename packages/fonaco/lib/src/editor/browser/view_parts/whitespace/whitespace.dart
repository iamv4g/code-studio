import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart'
    show immutable, listEquals, mapEquals, protected, visibleForTesting;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';
import '../view_lines/line_text.dart';
import '../view_lines/view_line.dart';

/// Where the signs of a line begin, counted from the start of the line.
@immutable
class const WhitespacePlaces({
  required final List<int> spaces,
  required final List<int> tabs,
}) {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WhitespacePlaces &&
          listEquals(spaces, other.spaces) &&
          listEquals(tabs, other.tabs);

  @override
  int get hashCode => Object.hash(spaces.length, tabs.length);
}

/// How long a line may be that is looked through as a whole.
const _kShortLine = 200;

/// What was found for the text of a line: it holds as long as [selected] does and the
/// same characters are [inView].
typedef _Found = ({
  List<OffsetRange> selected,
  OffsetRange inView,
  WhitespacePlaces? places,
});

/// Paints a sign for each space and tab that is to be seen, behind the text.
///
/// With the option `experimentalWhitespaceRendering` off the lines have the signs
/// in their text, and this has none.
class WhitespaceOverlay(super.context) extends ViewOverlay {
  /// The lines in view that have a sign.
  @visibleForTesting
  Map<int, WhitespacePlaces> get places => _places;
  Map<int, WhitespacePlaces> _places = const {};

  /// What was found for the texts of the lines in view, also of those without a
  /// sign. A line that moves keeps its text, and one that changes gets another.
  Map<LineText, _Found> _found = const {};

  /// What is drawn with `experimentalWhitespaceRendering` as a font, each with its
  /// text.
  @visibleForTesting
  Map<LineLabel, String> get texts => {
    ?_spaceLabel: .fromCharCode(_spaceSign),
    ?_tabLabel: .fromCharCode(_tabSign),
  };

  @visibleForTesting
  int get keptLineCount => _found.length;

  /// How many lines were looked through. For tests.
  @visibleForTesting
  int readLineCount = 0;

  /// Whether a line has signs that were not looked for, as they are beside the view.
  @override
  bool get isCutAtSides => _isCutAtSides;
  bool _isCutAtSides = false;

  LineTypesetter? _typesetter;
  LineLabel? _spaceLabel;
  LineLabel? _tabLabel;
  late int _spaceSign;
  late int _tabSign;

  ComputedEditorOptions get _options => context.configuration.options;

  RenderWhitespace get _mode =>
      _options.get(.experimentalWhitespaceRendering) == .off
      ? .none
      : _options.get(.renderWhitespace);

  @override
  void dispose() {
    _forgetLabels();
    super.dispose();
  }

  void _forgetLabels() {
    _spaceLabel?.dispose();
    _tabLabel?.dispose();
    _spaceLabel = _tabLabel = null;
  }

  @override
  @protected
  bool concerns(ViewEvent event) {
    if (event is ViewConfigurationChangedEvent) {
      _found = const {};
    }
    return event is! ViewFocusChangedEvent &&
        (super.concerns(event) ||
            event is ViewDecorationsChangedEvent ||
            event is ViewLinesChangedEvent ||
            event is ViewTokensColorsChangedEvent ||
            event is ViewCursorStateChangedEvent && _mode == .selection ||
            // The characters may have other widths and places.
            event is ViewTokensChangedEvent &&
                _found.isNotEmpty &&
                isInView(event));
  }

  /// Without a sign there is nothing that could be seen at another place.
  @override
  bool get hasChanged => super.hasChanged && (_hadPlaces || _places.isNotEmpty);

  /// Whether it had a sign the last time that it was painted.
  bool _hadPlaces = false;

  @override
  bool prepareLines(RenderingContext context) {
    final before = _places;
    // Should this fail, nothing is left of what was there.
    _places = const {};
    final foundBefore = _found;
    _found = const {};
    final mode = _mode;
    final viewport = context.viewport;
    final selected = mode == .selection
        ? viewport.findSelectedParts()
        : const <int, List<OffsetRange>>{};
    _isCutAtSides = false;
    final places = <int, WhitespacePlaces>{};
    final found = Map<LineText, _Found>.identity();
    for (final i in switch (mode) {
      .none => const <int>[],
      .selection => selected.keys,
      _ => [
        for (var i = viewport.startLineNumber; i <= viewport.endLineNumber; i++)
          i,
      ],
    }) {
      if (context.getLine(i)
          case ViewLine(:final input?, :final text?, :final isRtl) &&
              final line) {
        final inView = _findOffsetsInView(line, input);
        final parts = selected[i] ?? const [];
        final known = foundBefore[text];
        // A line from right to left moves when the text gets wider.
        final ofLine =
            known != null &&
                !isRtl &&
                known.inView == inView &&
                listEquals(known.selected, parts)
            ? known
            : (
                selected: parts,
                inView: inView,
                places: _find(context, i, input, mode, parts, inView),
              );
        found[text] = ofLine;
        if (ofLine.places case final it?) {
          places[i] = it;
        }
      }
    }
    _found = found;
    _places = places;
    if (_typesetter != context.typesetter) {
      _typesetter = context.typesetter;
      _forgetLabels();
    }
    return !mapEquals(before, _places);
  }

  /// The characters of a line that can be in view. Only those of a long line are
  /// searched: a short one is laid out as a whole anyway, and in one with a text from
  /// right to left they do not stand in their order.
  OffsetRange _findOffsetsInView(ViewLine line, RenderLineInput input) {
    final length = input.lineContent.length;
    if (length <= _kShortLine || input.containsRtl) {
      return OffsetRange(0, length);
    }
    _isCutAtSides = true;
    final left = context.viewLayout.currentScrollLeft.toDouble();
    final EditorLayoutInfo(:contentWidth) = _options.get(.layoutInfo);
    // The first one can begin left of the view.
    final start = math.max(0, line.getColumnAt(left)! - 2);
    return OffsetRange(
      start,
      math.max(start, line.getColumnAt(left + contentWidth)!),
    );
  }

  WhitespacePlaces? _find(
    RenderingContext context,
    int lineNumber,
    RenderLineInput input,
    RenderWhitespace mode,
    List<OffsetRange> selected,
    OffsetRange inView,
  ) {
    readLineCount++;
    _spaceSign = input.renderSpaceCharCode;
    _tabSign = input.canUseHalfwidthRightwardsArrow ? 0xFFEB : 0x2192;
    final spaces = <int>[];
    final tabs = <int>[];
    for (final offset in input.findWhitespace(mode, selected: selected)) {
      if (!inView.contains(offset)) {
        continue;
      }
      final column = offset + 1;
      // Upstream always takes the place of a cursor in front of the character, which
      // is its right side in a text from right to left, and so has the sign on the
      // letter beside it.
      final left = input.containsRtl
          ? context
                .linesVisibleRangesForRange(
                  Range(lineNumber, column, lineNumber, column + 1),
                  includesNewLines: false,
                )
                .firstOrNull
                ?.ranges
                .firstOrNull
                ?.left
          : context.visibleRangeForPosition(Position(lineNumber, column))?.left;
      if (left != null) {
        (input.lineContent.codeUnitAt(offset) == CharCode.tab ? tabs : spaces)
            .add(left);
      }
    }
    return spaces.isEmpty && tabs.isEmpty
        ? null
        : WhitespacePlaces(spaces: spaces, tabs: tabs);
  }

  /// The middles of the dots of all lines, which are painted together, and how many
  /// numbers they have.
  late Float32List _dots;
  late int _dotsLength;

  late Paint _paint;
  late double _spaceWidth;
  late double _left;
  late double _right;

  @override
  void paint(Canvas canvas, Size size) {
    _hadPlaces = _places.isNotEmpty;
    final color = context.theme.getColor(kEditorWhitespaces)?.toUi();
    if (!_hadPlaces || color == null) {
      return;
    }
    _paint = Paint()..color = color;
    _spaceWidth = _options.get(.fontInfo).spaceWidth;
    final EditorLayoutInfo(:contentLeft, :contentWidth) = _options.get(
      .layoutInfo,
    );
    _left = contentLeft.toDouble();
    _right = _left + contentWidth;
    _dots = Float32List(
      _places.values.fold(0, (sum, it) => sum + 2 * it.spaces.length),
    );
    _dotsLength = 0;
    super.paint(canvas, size);
    if (_dotsLength != 0) {
      canvas.drawRawPoints(
        .points,
        Float32List.sublistView(_dots, 0, _dotsLength),
        Paint()
          ..color = color
          ..strokeCap = .round
          ..strokeWidth = 2 * _spaceWidth / 7,
      );
    }
  }

  @override
  void paintLine(Canvas canvas, int lineNumber, Rect box) {
    final places = _places[lineNumber];
    if (places == null) {
      return;
    }
    final WhitespacePlaces(:spaces, :tabs) = places;
    if (_options.get(.experimentalWhitespaceRendering) == .font) {
      _paintLabels(canvas, lineNumber, box.left, spaces, isTab: false);
      _paintLabels(canvas, lineNumber, box.left, tabs, isTab: true);
      return;
    }
    final middle = box.center.dy;
    for (final place in spaces) {
      final left = box.left + place;
      if (_isInView(left)) {
        _dots[_dotsLength++] = left + _spaceWidth / 2;
        _dots[_dotsLength++] = middle;
      }
    }
    for (final place in tabs) {
      final left = box.left + place;
      if (_isInView(left)) {
        canvas
          ..save()
          ..translate(left, middle)
          ..scale(_spaceWidth)
          ..drawPath(_arrow, _paint)
          ..restore();
      }
    }
  }

  bool _isInView(double left, [double? width]) =>
      left < _right && left + (width ?? _spaceWidth) > _left;

  void _paintLabels(
    Canvas canvas,
    int lineNumber,
    double start,
    List<int> places, {
    required bool isTab,
  }) {
    if (places.isEmpty) {
      return;
    }
    final label = isTab
        ? _tabLabel ??= _createLabel(_tabSign)
        : _spaceLabel ??= _createLabel(_spaceSign);
    final (:top, :height) = exactPlaceOf(lineNumber);
    for (final place in places) {
      final left = start + place;
      if (_isInView(left, label.width)) {
        label.paint(canvas, Offset(left, top), lineHeight: height);
      }
    }
  }

  LineLabel _createLabel(int charCode) => _typesetter!.createLabel(
    String.fromCharCode(charCode),
    classNames: 'mtkw',
  );
}

/// The arrow of a tab, as wide as a space of the width 1, from the middle of the
/// left side of its cell.
final Path _arrow = () {
  const thick = 1 / 14;
  const tip = 0.8;
  const upper = [
    Offset(0, thick),
    Offset(tip, thick),
    Offset(0.8 * tip, thick + 0.2 * tip),
    Offset(0.9 * tip, thick + 0.3 * tip),
    Offset(1.25 * tip, thick - 0.05 * tip),
  ];
  return Path()..addPolygon([
    ...upper,
    for (final Offset(:dx, :dy) in upper.reversed) Offset(dx, -dy),
  ], true);
}();
