import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../base/common/lifecycle.dart';
import '../config/editor_options.dart';
import '../config/font_info.dart';
import '../coordinates_converter.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../model.dart';
import '../model/text_model.dart';
import '../model_line_projection_data.dart';
import '../text_model_events.dart';
import '../text_model_guides.dart';
import '../view_events.dart';
import '../view_model.dart';
import 'line_projections.dart';
import 'model_line_projection.dart';

/// What decides where lines are wrapped, but for the size of a tab.
@immutable
class const WrappingSettings({
  required final FontInfo fontInfo,
  required final WrappingStrategy wrappingStrategy,

  /// The column after which lines are wrapped, or -1 to wrap none.
  required final int wrappingColumn,
  required final WrappingIndent wrappingIndent,
  required final WordBreak wordBreak,
  required final bool wrapOnEscapedLineFeeds,
  required final bool useTwoCellFullwidthCharacters,
}) {
  @override
  bool operator ==(Object other) =>
      other is WrappingSettings &&
      fontInfo == other.fontInfo &&
      wrappingStrategy == other.wrappingStrategy &&
      wrappingColumn == other.wrappingColumn &&
      wrappingIndent == other.wrappingIndent &&
      wordBreak == other.wordBreak &&
      wrapOnEscapedLineFeeds == other.wrapOnEscapedLineFeeds &&
      useTwoCellFullwidthCharacters == other.useTwoCellFullwidthCharacters;

  @override
  int get hashCode => Object.hash(fontInfo, wrappingColumn, wrappingIndent);
}

/// What a change of one line does to the lines of the view.
class const ViewLineChange({
  /// Whether the line has more or fewer lines in the view than before.
  final bool lineMappingChanged = false,
  final ViewLinesChangedEvent? changed,
  final ViewLinesInsertedEvent? inserted,
  final ViewLinesDeletedEvent? deleted,
});

/// The lines of the view, which come from those of the text.
abstract interface class IViewModelLines implements IDisposable {
  ICoordinatesConverter get coordinatesConverter;

  /// Returns whether anything has changed, as the other setters do.
  bool setWrappingSettings(WrappingSettings settings);
  bool setTabSize(int tabSize);
  List<Range> getHiddenAreas();
  bool setHiddenAreas(List<Range> ranges);

  /// Without a [context] it takes the lines of the text model.
  ILineBreaksComputer createLineBreaksComputer([
    ILineBreaksComputerContext? context,
  ]);

  // Each of these gets the version of the text after the change, or null if it
  // is not known. What the lines have already seen gives null.

  void onModelFlushed();
  ViewLinesDeletedEvent? onModelLinesDeleted(
    int? versionId,
    int fromLineNumber,
    int toLineNumber,
  );
  ViewLinesInsertedEvent? onModelLinesInserted(
    int? versionId,
    int fromLineNumber,
    int toLineNumber,
    List<ModelLineProjectionData?> lineBreaks,
  );
  ViewLineChange onModelLineChanged(
    int? versionId,
    int lineNumber,
    ModelLineProjectionData? lineBreakData,
  );

  /// Has to be called after all changes of a version. Returns whether the first
  /// line has been made visible, because all lines of the view were gone.
  bool acceptVersionId(int versionId);

  int get viewLineCount;
  ActiveIndentGuideInfo getActiveIndentGuide(
    int viewLineNumber,
    int minLineNumber,
    int maxLineNumber,
  );
  List<int> getViewLinesIndentGuides(int startLineNumber, int endLineNumber);
  List<List<IndentGuide>> getViewLinesBracketGuides(
    int startLineNumber,
    int endLineNumber,
    Position? activePosition,
    BracketGuideOptions options,
  );
  String getViewLineContent(int viewLineNumber);
  int getViewLineLength(int viewLineNumber);
  int getViewLineMinColumn(int viewLineNumber);
  int getViewLineMaxColumn(int viewLineNumber);
  bool getViewLineContinuesWithWrappedLine(int viewLineNumber);
  ViewLineData getViewLineData(int viewLineNumber);

  /// The lines from [startLineNumber] to [endLineNumber], with null for those
  /// that are not [needed].
  List<ViewLineData?> getViewLinesData(
    int startLineNumber,
    int endLineNumber,
    List<bool> needed,
  );

  /// [ITextModel.getDecorationsInRange] explains the parameters.
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    required int ownerId,
    required bool filterOutValidation,
    required bool filterFontDecorations,
    required bool onlyMinimapDecorations,
    required bool onlyMarginDecorations,
  });

  /// The range of the text from which [getDecorationsInRange] reads the
  /// decorations of [range], or null if it reads them from several, because
  /// there are hidden lines inside.
  Range? getDecorationsModelRange(Range range);

  InjectedTextOptions? getInjectedTextAt(Position viewPosition);
  Position normalizePosition(Position position, PositionAffinity affinity);

  /// Gets the column at which indentation stops at a given line.
  int getLineIndentColumn(int lineNumber);

  /// The groups of lines without a hidden one between them, from the line
  /// [from] of the text to the line [to].
  List<({int from, int to})> getVisibleLines(int from, int to);
}

/// Lines that can be wrapped and hidden.
class ViewModelLinesFromProjectedModel({
  required final int _editorId,
  required final ITextModel _model,

  /// Lets the view measure the lines.
  required final ILineBreaksComputerFactory _advancedLineBreaksComputerFactory,

  /// For characters of one width.
  required final ILineBreaksComputerFactory _simpleLineBreaksComputerFactory,
  required var int _tabSize,
  required var WrappingSettings _wrapping,
}) implements IViewModelLines, ICoordinatesConverter {
  late int _validModelVersionId;
  late LineProjections _lines;
  List<String> _hiddenAreasDecorationIds = const [];

  this {
    _constructLines();
  }

  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    _removeHiddenAreas();
  }

  void _removeHiddenAreas() => _hiddenAreasDecorationIds = _model
      .deltaDecorations(_hiddenAreasDecorationIds, const []);

  @override
  ICoordinatesConverter get coordinatesConverter => this;

  /// Makes all lines anew, with those hidden that [hidden] has.
  void _constructLines([List<({int from, int to})> hidden = const []]) {
    final lineBreaks = _computeLineBreaks();
    _lines = LineProjections(
      _model.lineCount,
      (lineNumber) => .create(lineBreaks?[lineNumber - 1]),
    );
    if (hidden.isNotEmpty) {
      _lines.setHidden(hidden);
    }
    acceptVersionId(_model.versionId);
  }

  /// The lines that stay hidden when all are made anew.
  ///
  /// The lines know it best: an edit can move a region to a line that it does
  /// not hide. Only when they have not seen the last change of the text yet, the
  /// regions have to tell.
  List<({int from, int to})> get _hiddenLines =>
      _validModelVersionId == _model.versionId
      ? _lines.hiddenLines
      : _toLines(_joinLines(_sorted(getHiddenAreas())));

  /// The breaks of all lines, or null if each is shown as it is.
  List<ModelLineProjectionData?>? _computeLineBreaks() {
    if (_wrapping.wrappingColumn == -1 &&
        _model.getInjectedTextDecorations(ownerId: _editorId).isEmpty) {
      return null;
    }
    final computer = createLineBreaksComputer();
    final lineCount = _model.lineCount;
    for (var line = 1; line <= lineCount; line++) {
      computer.addRequest(line, null);
    }
    return computer.finalize();
  }

  @override
  List<Range> getHiddenAreas() => [
    for (final id in _hiddenAreasDecorationIds) _model.getDecorationRange(id)!,
  ];

  /// An edit can bring them out of order, but they nearly always are in order,
  /// which [List.sort] does not notice.
  static List<Range> _sorted(List<Range> ranges) =>
      ranges.isSorted(Range.compareRangesUsingStarts)
      ? ranges
      : (ranges..sort(Range.compareRangesUsingStarts));

  static List<({int from, int to})> _toLines(List<Range> ranges) => [
    for (final Range(:startLineNumber, :endLineNumber) in ranges)
      (from: startLineNumber, to: endLineNumber),
  ];

  @override
  bool setHiddenAreas(List<Range> ranges) {
    final newRanges = _joinLines(
      _sorted([for (final range in ranges) _model.validateRange(range)]),
    );
    if (newRanges case [Range(startLineNumber: 1, :final endLineNumber)]
        when endLineNumber == _model.lineCount) {
      // Cannot have everything be hidden => reveal everything!
      return setHiddenAreas(const []);
    }
    final hidden = _toLines(newRanges);
    // An edit and its undo can bring back the regions, but not the lines. Lines
    // that have not seen the last edit yet cannot be compared with them.
    if (const ListEquality<Range>().equals(
          newRanges,
          _sorted(getHiddenAreas()),
        ) &&
        (_validModelVersionId != _model.versionId ||
            _lines.areHidden(hidden))) {
      return false;
    }
    _hiddenAreasDecorationIds = _model.deltaDecorations(
      _hiddenAreasDecorationIds,
      [
        for (final range in newRanges)
          ModelDeltaDecoration(
            range: range,
            options: ModelDecorationOptions.empty,
          ),
      ],
    );
    if (_isDisposed) {
      // By who heard of the decorations.
      if (!_model.isDisposed) {
        _removeHiddenAreas();
      }
      return false;
    }
    _lines.setHidden(hidden);
    // The text can have lines that this view has not been told of yet.
    return viewLineCount > 0 || setHiddenAreas(const []);
  }

  @override
  bool setTabSize(int tabSize) {
    if (_tabSize == tabSize) {
      return false;
    }
    _tabSize = tabSize;
    _constructLines(_hiddenLines);
    return true;
  }

  @override
  bool setWrappingSettings(WrappingSettings settings) {
    if (_wrapping == settings) {
      return false;
    }
    _wrapping = settings;
    _constructLines(_hiddenLines);
    return true;
  }

  @override
  ILineBreaksComputer createLineBreaksComputer([
    ILineBreaksComputerContext? context,
  ]) =>
      switch (_wrapping.wrappingStrategy) {
        .advanced => _advancedLineBreaksComputerFactory,
        .simple => _simpleLineBreaksComputerFactory,
      }.createLineBreaksComputer(
        context ?? _ModelLines(_model, _editorId),
        fontInfo: _wrapping.fontInfo,
        tabSize: _tabSize,
        wrappingColumn: _wrapping.wrappingColumn,
        wrappingIndent: _wrapping.wrappingIndent,
        wordBreak: _wrapping.wordBreak,
        wrapOnEscapedLineFeeds: _wrapping.wrapOnEscapedLineFeeds,
        useTwoCellFullwidthCharacters: _wrapping.useTwoCellFullwidthCharacters,
      );

  @override
  void onModelFlushed() {
    _removeHiddenAreas();
    _constructLines();
  }

  /// Whether the lines were made anew in the meantime, from a text that has the
  /// change already.
  bool _hasSeen(int versionId) => versionId <= _validModelVersionId;

  @override
  ViewLinesDeletedEvent? onModelLinesDeleted(
    int? versionId,
    int fromLineNumber,
    int toLineNumber,
  ) {
    if (versionId == null || _hasSeen(versionId)) {
      return null;
    }
    final event = ViewLinesDeletedEvent(
      fromLineNumber: _lines.getViewLineCountBefore(fromLineNumber) + 1,
      toLineNumber: _getViewLineCountUpTo(toLineNumber),
    );
    _lines.removeRange(fromLineNumber, toLineNumber);
    return event;
  }

  int _getViewLineCountUpTo(int lineNumber) =>
      _lines.getViewLineCountBefore(lineNumber) +
      _lines[lineNumber].viewLineCount;

  @override
  ViewLinesInsertedEvent? onModelLinesInserted(
    int? versionId,
    int fromLineNumber,
    int toLineNumber,
    List<ModelLineProjectionData?> lineBreaks,
  ) {
    if (versionId == null || _hasSeen(versionId)) {
      return null;
    }
    // cannot use this.getHiddenAreas() because those decorations have already seen the effect of this model change
    final isVisible =
        fromLineNumber <= 2 || _lines[fromLineNumber - 1].isVisible;
    final viewLinesBefore = fromLineNumber == 1
        ? 0
        : _getViewLineCountUpTo(fromLineNumber - 1);
    final countBefore = _lines.viewLineCount;
    _lines.insertAll(fromLineNumber, [
      for (final data in lineBreaks) .create(data, isVisible: isVisible),
    ]);
    return ViewLinesInsertedEvent(
      fromLineNumber: viewLinesBefore + 1,
      toLineNumber: viewLinesBefore + _lines.viewLineCount - countBefore,
    );
  }

  @override
  ViewLineChange onModelLineChanged(
    int? versionId,
    int lineNumber,
    ModelLineProjectionData? lineBreakData,
  ) {
    if (versionId != null && _hasSeen(versionId)) {
      return const ViewLineChange();
    }
    final oldLine = _lines[lineNumber];
    final line = ModelLineProjection.create(
      lineBreakData,
      isVisible: oldLine.isVisible,
    );
    _lines[lineNumber] = line;

    final oldCount = oldLine.viewLineCount;
    final newCount = line.viewLineCount;
    final kept = math.min(oldCount, newCount);
    final from = _lines.getViewLineCountBefore(lineNumber) + 1;
    return ViewLineChange(
      lineMappingChanged: oldCount != newCount,
      changed: kept > 0
          ? ViewLinesChangedEvent(fromLineNumber: from, count: kept)
          : null,
      inserted: newCount > oldCount
          ? ViewLinesInsertedEvent(
              fromLineNumber: from + kept,
              toLineNumber: from + newCount - 1,
            )
          : null,
      deleted: oldCount > newCount
          ? ViewLinesDeletedEvent(
              fromLineNumber: from + kept,
              toLineNumber: from + oldCount - 1,
            )
          : null,
    );
  }

  @override
  bool acceptVersionId(int versionId) {
    _validModelVersionId = versionId;
    if (viewLineCount > 0) {
      return false;
    }
    // There is always a visible line.
    _lines[1] = _lines[1].copyWith(isVisible: true);
    return true;
  }

  @override
  int get viewLineCount => _lines.viewLineCount;

  int _toValidViewLineNumber(int viewLineNumber) =>
      math.max(1, math.min(viewLineNumber, viewLineCount));

  ViewLineInfo _getViewLineInfo(int viewLineNumber) =>
      _lines.getViewLineInfo(_toValidViewLineNumber(viewLineNumber));

  /// A line that has a line in the view.
  VisibleLineProjection _getVisible(int lineNumber) {
    final line = _lines[lineNumber];
    // `as` takes longer on the web, and this is asked for each place.
    return line is VisibleLineProjection
        ? line
        : throw StateError('Line $lineNumber is hidden.');
  }

  @override
  ActiveIndentGuideInfo getActiveIndentGuide(
    int viewLineNumber,
    int minLineNumber,
    int maxLineNumber,
  ) {
    final (:startLineNumber, :endLineNumber, :indent) = _model.guides
        .getActiveIndentGuide(
          _getViewLineInfo(viewLineNumber).lineNumber,
          _getViewLineInfo(minLineNumber).lineNumber,
          _getViewLineInfo(maxLineNumber).lineNumber,
        );
    return (
      startLineNumber: convertModelPositionToViewPosition(
        Position(startLineNumber, 1),
      ).lineNumber,
      endLineNumber: convertModelPositionToViewPosition(
        Position(endLineNumber, _model.getLineMaxColumn(endLineNumber)),
      ).lineNumber,
      indent: indent,
    );
  }

  @override
  List<({int from, int to})> getVisibleLines(int from, int to) {
    // A list and not `sync*`: this is asked for each time that the view scrolls,
    // and nearly always gives one group.
    final result = <({int from, int to})>[];
    var start = _lines.findDownwards(from, isVisible: true, to: to);
    while (start != null) {
      final hidden = _lines.findDownwards(start, isVisible: false, to: to);
      if (hidden == null) {
        result.add((from: start, to: to));
        break;
      }
      result.add((from: start, to: hidden - 1));
      start = _lines.findDownwards(hidden, isVisible: true, to: to);
    }
    return result;
  }

  @override
  List<List<IndentGuide>> getViewLinesBracketGuides(
    int startLineNumber,
    int endLineNumber,
    Position? activePosition,
    BracketGuideOptions options,
  ) {
    final start = _getViewLineInfo(startLineNumber);
    final end = _getViewLineInfo(endLineNumber);
    final modelActivePosition = activePosition == null
        ? null
        : convertViewPositionToModelPosition(activePosition);
    final result = <List<IndentGuide>>[];
    for (final (:from, :to) in getVisibleLines(
      start.lineNumber,
      end.lineNumber,
    )) {
      final guides = _model.guides.getLinesBracketGuides(
        from,
        to,
        modelActivePosition,
        options,
      );
      for (var lineNumber = from; lineNumber <= to; lineNumber++) {
        final line = _getVisible(lineNumber);
        final first = lineNumber == start.lineNumber
            ? start.outputLineIndex
            : 0;
        final last = lineNumber == end.lineNumber
            ? end.outputLineIndex
            : line.viewLineCount - 1;
        for (var i = first; i <= last; i++) {
          result.add([
            for (final guide in guides[lineNumber - from])
              ?_toViewGuide(guide, line, lineNumber, i),
          ]);
        }
      }
    }
    return result;
  }

  /// The part of [guide] in one line of the view. Null if it has none.
  ///
  /// visibleColumns stay as they are (this is a bug and needs to be fixed, but it is not a regression)
  /// model-columns must be converted to view-model columns.
  IndentGuide? _toViewGuide(
    IndentGuide guide,
    VisibleLineProjection line,
    int lineNumber,
    int outputLineIndex,
  ) {
    // With 0 for the first line in the view
    Position toView(int column) =>
        line.getViewPositionOfModelPosition(0, column);

    if (guide.forWrappedLinesAfterColumn case final column?
        when toView(column).lineNumber >= outputLineIndex) {
      return null;
    }
    if (guide.forWrappedLinesBeforeOrAtColumn case final column?
        when toView(column).lineNumber < outputLineIndex) {
      return null;
    }
    final horizontalLine = guide.horizontalLine;
    if (horizontalLine == null) {
      return guide;
    }
    int? column;
    if (guide.column case final guideColumn?) {
      final start = toView(guideColumn);
      if (start.lineNumber > outputLineIndex) {
        return null;
      }
      column = start.lineNumber == outputLineIndex
          ? start.column
          : line.getViewLineMinColumn(outputLineIndex);
    }
    final end = toView(horizontalLine.endColumn);
    if (end.lineNumber < outputLineIndex) {
      return null;
    }
    final endsHere = end.lineNumber == outputLineIndex;
    if (!endsHere && guide.visibleColumn != null) {
      // Don't repeat horizontal lines that use visibleColumn for unrelated lines.
      return null;
    }
    return IndentGuide(
      visibleColumn: guide.visibleColumn,
      column: column,
      level: guide.level,
      isActive: guide.isActive,
      horizontalLine: IndentGuideHorizontalLine(
        top: horizontalLine.top,
        endColumn: endsHere
            ? end.column
            : line.getViewLineMaxColumn(
                _model,
                lineNumber,
                outputLineIndex: outputLineIndex,
              ),
      ),
      forWrappedLinesAfterColumn: null,
      forWrappedLinesBeforeOrAtColumn: null,
    );
  }

  @override
  List<int> getViewLinesIndentGuides(int startLineNumber, int endLineNumber) {
    final start = _getViewLineInfo(startLineNumber);
    final end = _getViewLineInfo(endLineNumber);
    final result = <int>[];
    for (final (:from, :to) in getVisibleLines(
      start.lineNumber,
      end.lineNumber,
    )) {
      final guides = _model.guides.getLinesIndentGuides(from, to);
      for (var lineNumber = from; lineNumber <= to; lineNumber++) {
        final line = _getVisible(lineNumber);
        final first = lineNumber == start.lineNumber
            ? start.outputLineIndex
            : 0;
        final last = lineNumber == end.lineNumber
            ? end.outputLineIndex
            : line.viewLineCount - 1;
        for (var i = first; i <= last; i++) {
          // A line that goes on without an indentation has no room for guides.
          result.add(
            i > 0 && line.getViewLineMinColumn(i) == 1
                ? 0
                : guides[lineNumber - from],
          );
        }
      }
    }
    return result;
  }

  @override
  String getViewLineContent(int viewLineNumber) {
    final (:lineNumber, :outputLineIndex) = _getViewLineInfo(viewLineNumber);
    return _getVisible(
      lineNumber,
    ).getViewLineContent(_model, lineNumber, outputLineIndex: outputLineIndex);
  }

  @override
  int getViewLineLength(int viewLineNumber) {
    final (:lineNumber, :outputLineIndex) = _getViewLineInfo(viewLineNumber);
    return _getVisible(
      lineNumber,
    ).getViewLineLength(_model, lineNumber, outputLineIndex: outputLineIndex);
  }

  @override
  int getViewLineMinColumn(int viewLineNumber) {
    final (:lineNumber, :outputLineIndex) = _getViewLineInfo(viewLineNumber);
    return _getVisible(lineNumber).getViewLineMinColumn(outputLineIndex);
  }

  @override
  int getViewLineMaxColumn(int viewLineNumber) {
    final (:lineNumber, :outputLineIndex) = _getViewLineInfo(viewLineNumber);
    return _getVisible(lineNumber).getViewLineMaxColumn(
      _model,
      lineNumber,
      outputLineIndex: outputLineIndex,
    );
  }

  @override
  bool getViewLineContinuesWithWrappedLine(int viewLineNumber) {
    final (:lineNumber, :outputLineIndex) = _getViewLineInfo(viewLineNumber);
    return _getVisible(lineNumber)
        .getViewLineContinuesWithWrappedLine(outputLineIndex);
  }

  @override
  ViewLineData getViewLineData(int viewLineNumber) {
    final validLineNumber = _toValidViewLineNumber(viewLineNumber);
    final (:lineNumber, :outputLineIndex) = _lines.getViewLineInfo(
      validLineNumber,
    );
    return _getVisible(lineNumber).getViewLineData(
      _model,
      lineNumber,
      outputLineIndex: outputLineIndex,
      baseViewLineNumber: validLineNumber - outputLineIndex,
    );
  }

  @override
  List<ViewLineData?> getViewLinesData(
    int startLineNumber,
    int endLineNumber,
    List<bool> needed,
  ) {
    startLineNumber = _toValidViewLineNumber(startLineNumber);
    endLineNumber = _toValidViewLineNumber(endLineNumber);
    final result = List<ViewLineData?>.filled(
      math.max(0, endLineNumber - startLineNumber + 1),
      null,
    );
    if (result.isEmpty) {
      return result;
    }
    var (:lineNumber, :outputLineIndex) = _lines.getViewLineInfo(
      startLineNumber,
    );
    var next = 0;
    while (true) {
      final line = _getVisible(lineNumber);
      final baseViewLineNumber = startLineNumber + next - outputLineIndex;
      final limit = math.min(
        result.length,
        next + line.viewLineCount - outputLineIndex,
      );
      while (next < limit) {
        if (!needed[next]) {
          next++;
          outputLineIndex++;
          continue;
        }
        // Together with the needed lines behind it that come from the same line
        var end = next + 1;
        while (end < limit && needed[end]) {
          end++;
        }
        line.getViewLinesDataInto(
          result,
          next,
          _model,
          lineNumber,
          outputLineIndex: outputLineIndex,
          count: end - next,
          baseViewLineNumber: baseViewLineNumber,
        );
        outputLineIndex += end - next;
        next = end;
      }
      if (next == result.length) {
        break;
      }
      lineNumber = _lines.findDownwards(lineNumber + 1, isVisible: true)!;
      outputLineIndex = 0;
    }
    return result;
  }

  @override
  Range? getDecorationsModelRange(Range range) {
    final start = convertViewPositionToModelPosition(range.startPosition);
    final end = convertViewPositionToModelPosition(range.endPosition);
    return end.lineNumber - start.lineNumber <=
            range.endLineNumber - range.startLineNumber
        // most likely there are no hidden lines => fast path
        // fetch decorations from column 1 to cover the case of wrapped lines that have whole line decorations at column 1
        ? Range(start.lineNumber, 1, end.lineNumber, end.column)
        : null;
  }

  @override
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    required int ownerId,
    required bool filterOutValidation,
    required bool filterFontDecorations,
    required bool onlyMinimapDecorations,
    required bool onlyMarginDecorations,
  }) {
    List<ModelDecoration> get(Range range) => _model.getDecorationsInRange(
      range,
      ownerId: ownerId,
      filterOutValidation: filterOutValidation,
      filterFontDecorations: filterFontDecorations,
      onlyMinimapDecorations: onlyMinimapDecorations,
      onlyMarginDecorations: onlyMarginDecorations,
    );

    if (getDecorationsModelRange(range) case final modelRange?) {
      return get(modelRange);
    }
    final start = convertViewPositionToModelPosition(range.startPosition);
    final end = convertViewPositionToModelPosition(range.endPosition);
    // One that goes over hidden lines is in several groups.
    final result = {
      for (final (:from, :to) in getVisibleLines(
        start.lineNumber,
        end.lineNumber,
      ))
        for (final decoration in get(
          Range(
            from,
            from == start.lineNumber ? start.column : 1,
            to,
            to == end.lineNumber ? end.column : _model.getLineMaxColumn(to),
          ),
        ))
          decoration.id: decoration,
    };
    return result.values.toList()..sort(
      (a, b) => switch (Range.compareRangesUsingStarts(a.range, b.range)) {
        // By the numbers at the end of the ids, so that their order does not change when one
        // gets another digit.
        0 => switch (a.id.length - b.id.length) {
          0 => a.id.compareTo(b.id),
          final difference => difference,
        },
        final difference => difference,
      },
    );
  }

  @override
  InjectedTextOptions? getInjectedTextAt(Position viewPosition) {
    final (:lineNumber, :outputLineIndex) = _getViewLineInfo(
      viewPosition.lineNumber,
    );
    return _getVisible(lineNumber)
        .getInjectedTextAt(outputLineIndex, viewPosition.column);
  }

  @override
  Position normalizePosition(Position position, PositionAffinity affinity) {
    final (:lineNumber, :outputLineIndex) = _getViewLineInfo(
      position.lineNumber,
    );
    return _getVisible(lineNumber)
        .normalizePosition(outputLineIndex, position, affinity);
  }

  @override
  int getLineIndentColumn(int lineNumber) {
    final info = _getViewLineInfo(lineNumber);
    // wrapped lines have no indentation.
    // We deliberately don't handle the case that indentation is wrapped
    // to avoid two view lines reporting indentation for the very same model line.
    return info.outputLineIndex == 0
        ? _model.getLineIndentColumn(info.lineNumber)
        : 0;
  }

  // View -> Model conversion and related methods

  @override
  Position convertViewPositionToModelPosition(Position viewPosition) {
    final (:lineNumber, :outputLineIndex) = _getViewLineInfo(
      viewPosition.lineNumber,
    );
    final column = _getVisible(lineNumber)
        .getModelColumnOfViewPosition(outputLineIndex, viewPosition.column);
    return _model.validatePosition(Position(lineNumber, column));
  }

  @override
  Range convertViewRangeToModelRange(Range viewRange) => .fromPositions(
    convertViewPositionToModelPosition(viewRange.startPosition),
    convertViewPositionToModelPosition(viewRange.endPosition),
  );

  @override
  Position validateViewPosition(
    Position viewPosition,
    Position expectedModelPosition,
  ) {
    final viewLineNumber = _toValidViewLineNumber(viewPosition.lineNumber);
    final (:lineNumber, :outputLineIndex) = _lines.getViewLineInfo(
      viewLineNumber,
    );
    final line = _getVisible(lineNumber);
    final validPosition = Position(
      viewLineNumber,
      viewPosition.column.clamp(
        line.getViewLineMinColumn(outputLineIndex),
        line.getViewLineMaxColumn(
          _model,
          lineNumber,
          outputLineIndex: outputLineIndex,
        ),
      ),
    );
    return convertViewPositionToModelPosition(validPosition) ==
            expectedModelPosition
        ? validPosition
        : convertModelPositionToViewPosition(expectedModelPosition);
  }

  @override
  Range validateViewRange(Range viewRange, Range expectedModelRange) =>
      .fromPositions(
        validateViewPosition(
          viewRange.startPosition,
          expectedModelRange.startPosition,
        ),
        validateViewPosition(
          viewRange.endPosition,
          expectedModelRange.endPosition,
        ),
      );

  // Model -> View conversion and related methods

  @override
  Position convertModelPositionToViewPosition(
    Position modelPosition, {
    PositionAffinity? affinity,
    bool allowZeroLineNumber = false,
    bool belowHiddenRanges = false,
  }) {
    final position = _model.validatePosition(modelPosition);
    final (:line, :viewLinesBefore) = _lines.find(position.lineNumber);
    if (line is VisibleLineProjection) {
      return line.getViewPositionOfModelPosition(
        viewLinesBefore + 1,
        position.column,
        affinity ?? .none,
      );
    }
    if (belowHiddenRanges) {
      final below = _lines.findDownwards(position.lineNumber, isVisible: true);
      if (below != null) {
        return _toViewPosition(below, 1, affinity);
      }
    }
    final above = _lines.findVisibleUpwards(position.lineNumber);
    return above == null
        ? Position(allowZeroLineNumber ? 0 : 1, 1)
        : _toViewPosition(above, _model.getLineMaxColumn(above), affinity);
  }

  /// The place of a column in the view, for a line that can be seen.
  Position _toViewPosition(
    int lineNumber,
    int column,
    PositionAffinity? affinity,
  ) => _getVisible(lineNumber).getViewPositionOfModelPosition(
    _lines.getViewLineCountBefore(lineNumber) + 1,
    column,
    affinity ?? .none,
  );

  @override
  Range convertModelRangeToViewRange(
    Range modelRange, {
    PositionAffinity? affinity,
  }) {
    if (modelRange.isEmpty) {
      return .fromPositions(
        convertModelPositionToViewPosition(
          modelRange.startPosition,
          affinity: affinity ?? .left,
        ),
      );
    }
    if (modelRange.startLineNumber == modelRange.endLineNumber) {
      // As most decorations are
      final start = _model.validatePosition(modelRange.startPosition);
      final end = _model.validatePosition(modelRange.endPosition);
      final (:line, :viewLinesBefore) = _lines.find(start.lineNumber);
      if (line is VisibleLineProjection) {
        return .fromPositions(
          line.getViewPositionOfModelPosition(
            viewLinesBefore + 1,
            start.column,
            .right,
          ),
          line.getViewPositionOfModelPosition(
            viewLinesBefore + 1,
            end.column,
            .left,
          ),
        );
      }
    }
    return .fromPositions(
      convertModelPositionToViewPosition(
        modelRange.startPosition,
        affinity: .right,
      ),
      convertModelPositionToViewPosition(
        modelRange.endPosition,
        affinity: .left,
      ),
    );
  }

  bool _hasLine(int lineNumber) =>
      lineNumber >= 1 && lineNumber <= _lines.length;

  @override
  bool modelPositionIsVisible(Position modelPosition) =>
      _hasLine(modelPosition.lineNumber) &&
      _lines[modelPosition.lineNumber].isVisible;

  @override
  int getModelLineViewLineCount(int modelLineNumber) =>
      _hasLine(modelLineNumber) ? _lines[modelLineNumber].viewLineCount : 1;

  @override
  int getViewLineNumberOfModelPosition(int modelLineNumber, int modelColumn) {
    final (:line, :viewLinesBefore) = _lines.find(modelLineNumber);
    if (line is VisibleLineProjection) {
      return line.getViewLineNumberOfModelPosition(
        viewLinesBefore + 1,
        modelColumn,
      );
    }
    final above = _lines.findVisibleUpwards(modelLineNumber);
    return above == null
        ? 1
        : _getVisible(above).getViewLineNumberOfModelPosition(
            _lines.getViewLineCountBefore(above) + 1,
            _model.getLineMaxColumn(above),
          );
  }
}

/// Joins [ranges], which are in order, to whole lines that neither overlap nor
/// follow each other.
///
/// Note: This function only considers line information! Columns are ignored.
List<Range> _joinLines(List<Range> ranges) {
  final result = <Range>[];
  for (final Range(:startLineNumber, :endLineNumber) in ranges) {
    if (result.lastOrNull case final last?
        when startLineNumber <= last.endLineNumber + 1) {
      result.last = Range(
        last.startLineNumber,
        1,
        math.max(last.endLineNumber, endLineNumber),
        1,
      );
    } else {
      result.add(Range(startLineNumber, 1, endLineNumber, 1));
    }
  }
  return result;
}

/// The lines of a text model with the texts that one editor sees in them.
class const _ModelLines(final ITextModel _model, final int _editorId)
    implements ILineBreaksComputerContext {
  @override
  String getLineContent(int lineNumber) => _model.getLineContent(lineNumber);

  /// Asks the model once for lines that follow each other, in either direction,
  /// as the lines of an edit do. The lines between two edits are not looked at.
  @override
  Map<int, List<LineInjectedText>> getInjectedTexts(List<int> lineNumbers) {
    if (lineNumbers.isEmpty) {
      return const {};
    }
    Map<int, List<LineInjectedText>>? result;
    void ask(int from, int to) {
      final texts = _model.getLinesInjectedText(from, to, ownerId: _editorId);
      if (texts.isNotEmpty) {
        // Two edits of one line ask for it twice.
        (result ??= {}).addAll(groupBy(texts, (text) => text.lineNumber));
      }
    }

    var from = lineNumbers.first;
    var to = from;
    for (final lineNumber in lineNumbers) {
      if (lineNumber < from - 1 || lineNumber > to + 1) {
        ask(from, to);
        from = to = lineNumber;
      } else {
        from = math.min(from, lineNumber);
        to = math.max(to, lineNumber);
      }
    }
    ask(from, to);
    return result ?? const {};
  }
}

/// The lines of the text as they are, for one that is too large for more.
class ViewModelLinesFromModelAsIs(final ITextModel _model)
    implements IViewModelLines {
  @override
  void dispose() {}

  @override
  late final ICoordinatesConverter coordinatesConverter =
      IdentityCoordinatesConverter(_model);

  @override
  bool setWrappingSettings(WrappingSettings settings) => false;

  @override
  bool setTabSize(int tabSize) => false;

  @override
  List<Range> getHiddenAreas() => const [];

  @override
  bool setHiddenAreas(List<Range> ranges) => false;

  @override
  ILineBreaksComputer createLineBreaksComputer([
    ILineBreaksComputerContext? context,
  ]) => _NoLineBreaksComputer();

  @override
  void onModelFlushed() {}

  @override
  ViewLinesDeletedEvent onModelLinesDeleted(
    int? versionId,
    int fromLineNumber,
    int toLineNumber,
  ) => ViewLinesDeletedEvent(
    fromLineNumber: fromLineNumber,
    toLineNumber: toLineNumber,
  );

  @override
  ViewLinesInsertedEvent onModelLinesInserted(
    int? versionId,
    int fromLineNumber,
    int toLineNumber,
    List<ModelLineProjectionData?> lineBreaks,
  ) => ViewLinesInsertedEvent(
    fromLineNumber: fromLineNumber,
    toLineNumber: toLineNumber,
  );

  @override
  ViewLineChange onModelLineChanged(
    int? versionId,
    int lineNumber,
    ModelLineProjectionData? lineBreakData,
  ) => ViewLineChange(
    changed: ViewLinesChangedEvent(fromLineNumber: lineNumber, count: 1),
  );

  @override
  bool acceptVersionId(int versionId) => false;

  @override
  int get viewLineCount => _model.lineCount;

  @override
  ActiveIndentGuideInfo getActiveIndentGuide(
    int viewLineNumber,
    int minLineNumber,
    int maxLineNumber,
  ) => (
    startLineNumber: viewLineNumber,
    endLineNumber: viewLineNumber,
    indent: 0,
  );

  @override
  List<int> getViewLinesIndentGuides(int startLineNumber, int endLineNumber) =>
      List.filled(endLineNumber - startLineNumber + 1, 0);

  @override
  List<List<IndentGuide>> getViewLinesBracketGuides(
    int startLineNumber,
    int endLineNumber,
    Position? activePosition,
    BracketGuideOptions options,
  ) => List.filled(endLineNumber - startLineNumber + 1, const []);

  @override
  String getViewLineContent(int viewLineNumber) =>
      _model.getLineContent(viewLineNumber);

  @override
  int getViewLineLength(int viewLineNumber) =>
      _model.getLineLength(viewLineNumber);

  @override
  int getViewLineMinColumn(int viewLineNumber) =>
      _model.getLineMinColumn(viewLineNumber);

  @override
  int getViewLineMaxColumn(int viewLineNumber) =>
      _model.getLineMaxColumn(viewLineNumber);

  @override
  bool getViewLineContinuesWithWrappedLine(int viewLineNumber) => false;

  @override
  ViewLineData getViewLineData(int viewLineNumber) =>
      VisibleLineProjection.identity.getViewLineData(
        _model,
        viewLineNumber,
        outputLineIndex: 0,
        baseViewLineNumber: viewLineNumber,
      );

  @override
  List<ViewLineData?> getViewLinesData(
    int startLineNumber,
    int endLineNumber,
    List<bool> needed,
  ) {
    startLineNumber = startLineNumber.clamp(1, viewLineCount);
    endLineNumber = endLineNumber.clamp(1, viewLineCount);
    return [
      for (var line = startLineNumber; line <= endLineNumber; line++)
        needed[line - startLineNumber] ? getViewLineData(line) : null,
    ];
  }

  @override
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    required int ownerId,
    required bool filterOutValidation,
    required bool filterFontDecorations,
    required bool onlyMinimapDecorations,
    required bool onlyMarginDecorations,
  }) => _model.getDecorationsInRange(
    range,
    ownerId: ownerId,
    filterOutValidation: filterOutValidation,
    filterFontDecorations: filterFontDecorations,
    onlyMinimapDecorations: onlyMinimapDecorations,
    onlyMarginDecorations: onlyMarginDecorations,
  );

  @override
  Range getDecorationsModelRange(Range range) => range;

  @override
  InjectedTextOptions? getInjectedTextAt(Position viewPosition) => null;

  @override
  Position normalizePosition(Position position, PositionAffinity affinity) =>
      _model.normalizePosition(position, affinity);

  @override
  int getLineIndentColumn(int lineNumber) =>
      _model.getLineIndentColumn(lineNumber);

  @override
  List<({int from, int to})> getVisibleLines(int from, int to) => [
    (from: from, to: to),
  ];
}

class _NoLineBreaksComputer() implements ILineBreaksComputer {
  int _count = 0;

  @override
  void addRequest(
    int lineNumber,
    ModelLineProjectionData? previousLineBreakData,
  ) => _count++;

  @override
  List<ModelLineProjectionData?> finalize() => List.filled(_count, null);
}
