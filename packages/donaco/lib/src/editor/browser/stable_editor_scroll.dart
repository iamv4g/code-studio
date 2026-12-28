import '../common/core/position.dart';
import '../common/model.dart';
import 'widget/code_editor/code_editor.dart';

/// Remembers what an editor shows, so that it stays in its place on the screen
/// when something above it gets another height.
///
/// Make it before the change and call [restore] or [restoreCursor] after it. Both
/// do nothing when the start of the text was shown, when the editor was still
/// scrolling, or when it shows another text by now.
class StableEditorScroll(final CodeEditor _editor) {
  final ITextModel _text = _editor.text;

  final int _scrollTop = _editor.scrollTop;
  final int _contentHeight = _editor.viewModel.viewLayout.contentHeight;

  /// The first place in view, and how far the view started below it.
  ({Position position, int distance})? _first;
  Position? _cursor;

  this {
    if (_scrollTop == 0 ||
        _editor.viewModel.viewLayout.hasPendingScrollAnimation) {
      return;
    }
    _cursor = _editor.position;
    if (_editor.visibleRanges.firstOrNull?.startPosition case final position?) {
      _first = (
        position: position,
        distance: _scrollTop - _editor.getTopForPosition(position),
      );
    }
  }

  bool get _hasSameText =>
      _editor.hasOpenText && identical(_editor.text, _text);

  /// Scrolls until the same line is first again, after a change that left the
  /// text as it was, such as one of view zones or of folded lines.
  void restore() {
    if (_first case (:final position, :final distance)? when _hasSameText) {
      _editor.scrollTo(
        top: (_editor.getTopForPosition(position) + distance).toDouble(),
      );
    }
  }

  /// Scrolls as far as the line of the cursor has moved, after an edit that can
  /// have added lines above it.
  ///
  /// If the text is as high as before, the cursor has only gone to another line.
  void restoreCursor() {
    if (_cursor case final cursor?
        when _hasSameText &&
            (_editor.scrollTop != _scrollTop ||
                _editor.viewModel.viewLayout.contentHeight != _contentHeight)) {
      final moved =
          _editor.getTopForPosition(Position(_editor.position.lineNumber, 1)) -
          _editor.getTopForPosition(Position(cursor.lineNumber, 1));
      _editor.scrollTo(top: (_editor.scrollTop + moved).toDouble());
    }
  }
}
