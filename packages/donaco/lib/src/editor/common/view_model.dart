import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../base/common/color.dart';
import 'config/editor_options.dart';
import 'coordinates_converter.dart';
import 'core/position.dart';
import 'core/range.dart';
import 'core/selection.dart';
import 'cursor_common.dart';
import 'cursor_events.dart';
import 'model.dart';
import 'text_model_events.dart';
import 'tokens/line_tokens.dart';
import 'view_events.dart';
import 'view_layout/view_layout.dart';
import 'view_model/inline_decorations.dart';

/// The part of the text that a view shows, in pixels.
typedef Viewport = ({int top, int left, int width, int height});

/// A view of a text model.
///
/// Only what the text model calls. All others take the class `ViewModel`.
abstract interface class IViewModel {
  /// Follows [event], and tells nobody of it: other views have not yet.
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  );

  /// Tells what has changed in the view since the last call. The options hear of
  /// the number of lines only here, as they can change the layout.
  void emitFollowedChanges();

  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event);
}

/// What the commands of an editor need of its view model.
///
/// It has only what the ported commands use.
abstract interface class ICursorViewModel implements ICursorSimpleModel {
  ITextModel get model;
  CursorConfiguration get cursorConfig;

  /// Whether nothing shows it any more. The text can live on.
  bool get isDisposed;

  ICoordinatesConverter get coordinatesConverter;
  T getEditorOption<T>(EditorOption<T> option);

  /// The selections in the text, that of the primary cursor first.
  List<Selection> get selections;

  /// The states of the cursors, that of the primary cursor first.
  List<CursorState> get cursorStates;
  CursorState get primaryCursorState;

  /// The index in [cursorStates] of the cursor that was added or moved last.
  int get lastAddedCursorIndex;

  /// Where the last selection of columns goes from and to. After every other
  /// change of the cursors it stands for the primary cursor.
  abstract ColumnSelectData cursorColumnSelectData;

  /// [source] says who asks for it. Returns whether something changed.
  bool setCursorStates(
    String source,
    CursorChangeReason reason,
    List<PartialCursorState> states,
  );

  /// The lines of the view that can be seen as a whole.
  Range get completelyVisibleViewRange;

  /// Those that could be seen as a whole with the view at [scrollTop].
  Range getCompletelyVisibleViewRangeAtScrollTop(num scrollTop);

  /// The part of [viewRange] in which a cursor has the lines around it that the
  /// user wants to see.
  Range getViewRangeWithCursorPadding(Range viewRange);

  /// Where the lines are and where the view is scrolled to.
  ViewLayout get viewLayout;

  /// The lines of the text that are folded away, in their order and without
  /// overlaps.
  List<Range> get hiddenAreas;

  /// The direction of a line of the view.
  EditorTextDirection getTextDirection(int lineNumber);

  /// The closing characters that the editor has typed.
  List<Range> get cursorAutoClosedCharacters;

  /// What the last edit of the cursors was, which decides where a step to undo
  /// ends.
  abstract EditOperationType prevEditOperationType;

  /// Scrolls to a position of the text.
  void revealPosition(Position position, {bool smooth});

  /// Scrolls so that the cursors can be seen. With [minimally] it leaves out
  /// the lines around them that the user wants to see as well.
  void revealAllCursors(
    String source, {
    required bool horizontally,
    bool minimally,
  });
  void revealPrimaryCursor(String source, {required bool horizontally});
  void revealTopMostCursor(String source);
  void revealBottomMostCursor(String source);

  /// Scrolls smoothly to lines of the view.
  void revealRange(
    String source,
    Range viewRange, {
    required VerticalRevealType verticalType,
    required bool horizontally,
  });
}

/// What a line of the view shows, apart from the decorations of the text.
class const ViewLineData({
  required final String content,
  required final bool continuesWithWrappedLine,

  /// The first column that belongs to the text. Before it a wrapped line only
  /// has its indentation.
  required final int minColumn,

  /// The visible column at the start of the text, counted from the start of the
  /// line that is wrapped.
  required final double startVisibleColumn,
  required final IViewLineTokens tokens,

  /// Whether a decoration adds a text to the line of the model, which can have
  /// characters that the file has nowhere.
  required final bool hasInjectedText,

  /// The decorations of the injected texts.
  required final List<InlineDecoration> inlineDecorations,
}) {
  /// The last column of the line.
  int get maxColumn => content.length + 1;
}

/// What is drawn of a line of the view.
class const ViewLineRenderingData(
  final ViewLineData line, {

  /// Whether each character is one of the visible ones of ASCII, or a tab.
  required final bool isBasicAscii,

  /// Whether a character is written from right to left.
  required final bool containsRtl,

  /// The decorations of the text and of the injected texts.
  required final List<InlineDecoration> inlineDecorations,
  required final int tabSize,
  required final EditorTextDirection textDirection,

  /// Whether a decoration changes the font.
  required final bool hasVariableFonts,
});

/// All that goes into the look of a line and changes without an event that names
/// the line, or that says that all lines have changed.
///
/// A view draws a line anew only for such an event or for other conditions. So
/// what is added to [ViewLineRenderingData] and has no such event belongs here
/// too: else a line keeps an old look.
@immutable
class const ViewLineConditions({
  required final int _lineNumber,

  /// The decorations of the text, whose ranges have numbers of lines.
  required final List<InlineDecoration> _inlineDecorations,
  required final EditorTextDirection _textDirection,
  required final bool _hasVariableFonts,
  required final int _tabSize,

  /// Matters for texts that decorations add, which the text does not count.
  required final bool _mightContainRtl,
}) {
  @override
  bool operator ==(Object other) =>
      other is ViewLineConditions &&
      (_inlineDecorations.isEmpty || _lineNumber == other._lineNumber) &&
      _textDirection == other._textDirection &&
      _hasVariableFonts == other._hasVariableFonts &&
      _tabSize == other._tabSize &&
      _mightContainRtl == other._mightContainRtl &&
      const ListEquality<InlineDecoration>().equals(
        _inlineDecorations,
        other._inlineDecorations,
      );

  @override
  int get hashCode => Object.hash(
    _textDirection,
    _hasVariableFonts,
    _tabSize,
    _mightContainRtl,
    const ListEquality<InlineDecoration>().hash(_inlineDecorations),
  );
}

/// The decorations of one color in the overview ruler.
class OverviewRulerDecorationsGroup(
  /// Null if the theme does not have the color.
  final EditorColor? color,
  final int zIndex,
) implements Comparable<OverviewRulerDecorationsGroup> {
  final List<({OverviewRulerLane lane, int from, int to})> _lines = [];

  /// The lines from `from` to `to` in the lane `lane`.
  List<({OverviewRulerLane lane, int from, int to})> get lines => _lines;

  /// Adds the lines from [from] to [to]. Lines that touch those before them in
  /// the same lane become one part with them.
  void add(OverviewRulerLane lane, int from, int to) {
    if (_lines.lastOrNull case final last?
        when last.lane == lane && last.to + 1 >= from) {
      _lines.last = (lane: lane, from: last.from, to: math.max(last.to, to));
    } else {
      _lines.add((lane: lane, from: from, to: to));
    }
  }

  String get _colorText => color?.toString() ?? '';

  /// The order in which the groups are drawn over each other.
  @override
  int compareTo(OverviewRulerDecorationsGroup other) =>
      switch (zIndex.compareTo(other.zIndex)) {
        0 => _colorText.compareTo(other._colorText),
        final difference => difference,
      };

  /// Whether both look the same.
  bool looksLike(OverviewRulerDecorationsGroup other) =>
      color == other.color &&
      zIndex == other.zIndex &&
      const ListEquality<Object?>().equals(_lines, other._lines);
}
