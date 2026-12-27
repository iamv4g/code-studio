import '../core/clamped_substring.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../model.dart';
import '../model/text_model.dart';
import '../model_line_projection_data.dart';
import '../tokens/line_tokens.dart';
import '../view_model.dart';
import 'inline_decorations.dart';

/// The lines of the view that a line of the text becomes.
sealed class const ModelLineProjection(
  /// How the line is wrapped and what is injected into it. Null for a line that
  /// is shown as it is, or would be if it is hidden.
  final ModelLineProjectionData? projectionData,
) {
  factory create(
    ModelLineProjectionData? projectionData, {
    bool isVisible = true,
  }) => switch (projectionData) {
    null when isVisible => VisibleLineProjection.identity,
    null => const HiddenLineProjection._(null),
    final data when isVisible => _WrappedLineProjection(data),
    final data => HiddenLineProjection._(data),
  };

  bool get isVisible;
  int get viewLineCount;

  /// The same line, shown or hidden.
  ModelLineProjection copyWith({required bool isVisible}) =>
      isVisible == this.isVisible
      ? this
      : .create(projectionData, isVisible: isVisible);
}

/// A line that is folded away. It has no line in the view, so that there is
/// nothing to ask for.
class const HiddenLineProjection._(super.projectionData)
    extends ModelLineProjection {
  @override
  bool get isVisible => false;

  @override
  int get viewLineCount => 0;
}

/// A line that can be seen.
///
/// An `outputLineIndex` counts its lines in the view from 0.
sealed class const VisibleLineProjection(super.projectionData)
    extends ModelLineProjection {
  /// A line that is shown as it is.
  static const VisibleLineProjection identity = _IdentityLineProjection();

  @override
  bool get isVisible => true;

  String getViewLineContent(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
  });

  int getViewLineLength(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
  });

  int getViewLineMinColumn(int outputLineIndex);

  int getViewLineMaxColumn(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
  }) =>
      getViewLineLength(
        model,
        modelLineNumber,
        outputLineIndex: outputLineIndex,
      ) +
      1;

  bool getViewLineContinuesWithWrappedLine(int outputLineIndex) =>
      outputLineIndex + 1 < viewLineCount;

  /// What the view draws of the line [outputLineIndex]. [baseViewLineNumber] is
  /// the number of the first line in the view.
  ViewLineData getViewLineData(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
    required int baseViewLineNumber,
  });

  /// What the view draws of [count] lines from [outputLineIndex] on.
  /// [baseViewLineNumber] is the number of the first line in the view.
  List<ViewLineData> getViewLinesData(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
    required int count,
    required int baseViewLineNumber,
  }) {
    final result = List<ViewLineData?>.filled(count, null);
    getViewLinesDataInto(
      result,
      0,
      model,
      modelLineNumber,
      outputLineIndex: outputLineIndex,
      count: count,
      baseViewLineNumber: baseViewLineNumber,
    );
    return result.cast();
  }

  /// Like [getViewLinesData], but puts the lines into [result] from [index] on.
  void getViewLinesDataInto(
    List<ViewLineData?> result,
    int index,
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
    required int count,
    required int baseViewLineNumber,
  });

  int getModelColumnOfViewPosition(int outputLineIndex, int outputColumn);

  /// Where a column of the text is, in a view in which this line begins at
  /// [baseViewLineNumber].
  Position getViewPositionOfModelPosition(
    int baseViewLineNumber,
    int inputColumn, [
    PositionAffinity affinity = .none,
  ]);

  int getViewLineNumberOfModelPosition(int baseViewLineNumber, int inputColumn);

  Position normalizePosition(
    int outputLineIndex,
    Position outputPosition,
    PositionAffinity affinity,
  );

  /// The options of the injected text at a place, or null if there is none.
  InjectedTextOptions? getInjectedTextAt(int outputLineIndex, int outputColumn);
}

/// A line that is wrapped or has injected text.
class const _WrappedLineProjection(ModelLineProjectionData super.projectionData)
    extends VisibleLineProjection {
  ModelLineProjectionData get _data => projectionData!;

  @override
  int get viewLineCount => _data.outputLineCount;

  int _getStartOffset(int outputLineIndex) =>
      outputLineIndex > 0 ? _data.breakOffsets[outputLineIndex - 1] : 0;

  /// The usual indentations by their lengths.
  static final _indents = [for (var i = 0; i <= 64; i++) ' ' * i];

  /// [text] behind the indentation of a line that goes on.
  String _indent(int outputLineIndex, String text) {
    final length = _data.getMinOutputOffset(outputLineIndex);
    if (length == 0) {
      return text;
    }
    // On the VM a sum takes less than half of the time of an interpolation.
    return (length < _indents.length ? _indents[length] : ' ' * length) + text;
  }

  String _withInjectedText(String text) {
    final result = StringBuffer();
    var end = 0;
    for (final LineInjection(:offset, :options) in _data.injections) {
      // An edit can leave the end of a decoration between `\r` and `\n`, which
      // is behind the end of the line.
      result
        ..write(text.clampedSubstring(end, offset))
        ..write(options.content);
      end = offset;
    }
    result.write(text.clampedSubstring(end, text.length));
    return result.toString();
  }

  @override
  String getViewLineContent(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
  }) {
    final start = _getStartOffset(outputLineIndex);
    final end = _data.breakOffsets[outputLineIndex];
    final content = _data.injections.isEmpty
        ? model.getValueInRange(
            Range(modelLineNumber, start + 1, modelLineNumber, end + 1),
          )
        : _withInjectedText(model.getLineContent(modelLineNumber))
              .substring(start, end);
    return _indent(outputLineIndex, content);
  }

  @override
  int getViewLineLength(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
  }) => _data.getLineLength(outputLineIndex);

  @override
  int getViewLineMinColumn(int outputLineIndex) =>
      _data.getMinOutputOffset(outputLineIndex) + 1;

  @override
  void getViewLinesDataInto(
    List<ViewLineData?> result,
    int index,
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
    required int count,
    required int baseViewLineNumber,
  }) {
    final lineTokens = _getLineTokens(model, modelLineNumber);
    final inlineDecorations = _data.getInlineDecorations(baseViewLineNumber);
    for (var i = 0; i < count; i++) {
      final line = outputLineIndex + i;
      result[index + i] = _getViewLineData(
        lineTokens,
        inlineDecorations.isEmpty ? const [] : inlineDecorations[line],
        outputLineIndex: line,
      );
    }
  }

  @override
  ViewLineData getViewLineData(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
    required int baseViewLineNumber,
  }) {
    final inlineDecorations = _data.getInlineDecorations(baseViewLineNumber);
    return _getViewLineData(
      _getLineTokens(model, modelLineNumber),
      inlineDecorations.isEmpty ? const [] : inlineDecorations[outputLineIndex],
      outputLineIndex: outputLineIndex,
    );
  }

  /// The tokens of the whole line, with those of the injected texts.
  LineTokens _getLineTokens(ITextModel model, int modelLineNumber) {
    final injections = _data.injections;
    final lineTokens = model.tokenization.getLineTokens(modelLineNumber);
    return injections.isEmpty
        ? lineTokens
        : getLineTokensWithInjections(
            lineTokens,
            [for (final injection in injections) injection.options],
            [for (final injection in injections) injection.offset],
          );
  }

  ViewLineData _getViewLineData(
    LineTokens lineTokens,
    List<InlineDecoration> inlineDecorations, {
    required int outputLineIndex,
  }) {
    final indentLength = _data.getMinOutputOffset(outputLineIndex);
    final tokens = lineTokens.sliceAndInflate(
      _getStartOffset(outputLineIndex),
      _data.breakOffsets[outputLineIndex],
      indentLength,
    );
    return ViewLineData(
      content: _indent(outputLineIndex, tokens.lineContent),
      continuesWithWrappedLine: getViewLineContinuesWithWrappedLine(
        outputLineIndex,
      ),
      minColumn: indentLength + 1,
      startVisibleColumn: outputLineIndex == 0
          ? 0
          : _data.breakOffsetsVisibleColumn[outputLineIndex - 1],
      tokens: tokens,
      hasInjectedText: _data.injections.isNotEmpty,
      inlineDecorations: inlineDecorations,
    );
  }

  @override
  int getModelColumnOfViewPosition(int outputLineIndex, int outputColumn) =>
      _data.translateToInputOffset(outputLineIndex, outputColumn - 1) + 1;

  @override
  Position getViewPositionOfModelPosition(
    int baseViewLineNumber,
    int inputColumn, [
    PositionAffinity affinity = .none,
  ]) => _data
      .translateToOutputPosition(inputColumn - 1, affinity)
      .toPosition(baseViewLineNumber);

  @override
  int getViewLineNumberOfModelPosition(
    int baseViewLineNumber,
    int inputColumn,
  ) =>
      baseViewLineNumber +
      _data.translateToOutputPosition(inputColumn - 1).outputLineIndex;

  @override
  Position normalizePosition(
    int outputLineIndex,
    Position outputPosition,
    PositionAffinity affinity,
  ) => _data
      .normalizeOutputPosition(
        outputLineIndex,
        outputPosition.column - 1,
        affinity,
      )
      .toPosition(outputPosition.lineNumber - outputLineIndex);

  @override
  InjectedTextOptions? getInjectedTextAt(
    int outputLineIndex,
    int outputColumn,
  ) => _data.getInjectedText(outputLineIndex, outputColumn - 1);
}

/// A line that is shown as it is.
class const _IdentityLineProjection() extends VisibleLineProjection {
  this : super(null);

  @override
  int get viewLineCount => 1;

  @override
  String getViewLineContent(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
  }) => model.getLineContent(modelLineNumber);

  @override
  int getViewLineLength(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
  }) => model.getLineLength(modelLineNumber);

  @override
  int getViewLineMinColumn(int outputLineIndex) => 1;

  @override
  void getViewLinesDataInto(
    List<ViewLineData?> result,
    int index,
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
    required int count,
    required int baseViewLineNumber,
  }) => result[index] = getViewLineData(
    model,
    modelLineNumber,
    outputLineIndex: outputLineIndex,
    baseViewLineNumber: baseViewLineNumber,
  );

  @override
  ViewLineData getViewLineData(
    ITextModel model,
    int modelLineNumber, {
    required int outputLineIndex,
    required int baseViewLineNumber,
  }) {
    final tokens = model.tokenization.getLineTokens(modelLineNumber);
    return ViewLineData(
      content: tokens.lineContent,
      continuesWithWrappedLine: false,
      minColumn: 1,
      startVisibleColumn: 0,
      tokens: tokens.inflate(),
      hasInjectedText: false,
      inlineDecorations: const [],
    );
  }

  @override
  int getModelColumnOfViewPosition(int outputLineIndex, int outputColumn) =>
      outputColumn;

  @override
  Position getViewPositionOfModelPosition(
    int baseViewLineNumber,
    int inputColumn, [
    PositionAffinity affinity = .none,
  ]) => Position(baseViewLineNumber, inputColumn);

  @override
  int getViewLineNumberOfModelPosition(
    int baseViewLineNumber,
    int inputColumn,
  ) => baseViewLineNumber;

  @override
  Position normalizePosition(
    int outputLineIndex,
    Position outputPosition,
    PositionAffinity affinity,
  ) => outputPosition;

  @override
  InjectedTextOptions? getInjectedTextAt(
    int outputLineIndex,
    int outputColumn,
  ) => null;
}
