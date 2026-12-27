import '../core/range.dart';
import '../core/selection.dart';
import '../view_model.dart';
import '../view_model/inline_decorations.dart';
import '../view_model/view_model_decoration.dart';
import '../view_model/view_model_impl.dart';
import 'lines_layout.dart';

/// Contains all data needed to render at a specific viewport.
class ViewportData({
  /// The cursors with their selections, in the view.
  required final List<Selection> selections,

  /// The lines, and where they are.
  required final PartialViewLinesViewportData lines,

  /// The whitespaces between the lines.
  required final List<ViewWhitespaceViewportData> whitespaces,
  required final ViewModel _viewModel,
}) {
  /// The first line to draw.
  int get startLineNumber => lines.startLineNumber;

  /// The last line to draw.
  int get endLineNumber => lines.endLineNumber;

  /// The lines to draw as a range, from the start of the first to the end of
  /// the last.
  final Range visibleRange = Range(
    lines.startLineNumber,
    _viewModel.getLineMinColumn(lines.startLineNumber),
    lines.endLineNumber,
    _viewModel.getLineMaxColumn(lines.endLineNumber),
  );

  ViewLineRenderingData getViewLineRenderingData(int lineNumber) =>
      _viewModel.getViewportViewLineRenderingData(visibleRange, lineNumber);

  /// What the decorations do to a line, without its text.
  ViewLineDecorations getLineDecorations(int lineNumber) =>
      _viewModel.getViewportLineDecorations(visibleRange, lineNumber);

  bool getViewLineContinuesWithWrappedLine(int lineNumber) =>
      _viewModel.getViewLineContinuesWithWrappedLine(lineNumber);

  List<ViewModelDecoration> getDecorationsInViewport() =>
      _viewModel.getDecorationsInViewport(visibleRange);
}
