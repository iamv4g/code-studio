import 'package:code_studio_parity/cursor_setup.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/editor/common/config/editor_configuration.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/view_layout/view_layout.dart';

import 'measure.dart';

class _Configuration(@override final ComputedEditorOptions options)
    implements IEditorConfiguration {
  @override
  Event<ConfigurationChangedEvent> get onDidChange => .none;

  @override
  Event<ConfigurationChangedEvent> get onDidChangeFast => .none;

  @override
  set modelLineCount(int value) {}

  @override
  set viewLineCount(int value) {}
  @override
  set glyphMarginDecorationLaneCount(int value) {}

  @override
  void dispose() {}
}

/// The same work as in `view_layout.ts`: what the view asks for each step of the
/// mouse wheel, each new line and each line that is measured.
void main() {
  for (final lineCount in const [100, 100000]) {
    _measure(lineCount);
  }
}

void _measure(int lineCount) {
  final layout = ViewLayout(
    _Configuration(computeOptions(const {}, height: 1000)),
    lineCount,
    const [],
    scheduleAtNextAnimationFrame: (_) => toDisposable(() {}),
  );
  var sum = 0;
  layout.onDidScroll.listen((event) => sum += event.state.scrollTop.toInt());
  layout.onDidContentSizeChange.listen((event) => sum += event.contentHeight);
  final range = layout.contentHeight - 1000;
  check('$lineCount lines', '${layout.contentHeight} ${layout.contentWidth}');

  measure('$lineCount lines: scroll', 1, (i) {
    layout.setScrollPosition(
      .immediate,
      scrollTop: (i * 57 % range).toDouble(),
    );
    sum += layout.getLinesViewportData().endLineNumber;
  });
  measure('$lineCount lines: a line comes and goes', 2, (_) {
    layout
      ..onLinesInserted(50, 50)
      ..onHeightMaybeChanged();
    sum += layout.getLinesViewportData().endLineNumber;
    layout
      ..onLinesDeleted(50, 50)
      ..onHeightMaybeChanged();
    sum += layout.getLinesViewportData().endLineNumber;
  });
  measure('$lineCount lines: a longer line', 1, (i) {
    layout.maxLineWidth = 1000.0 + i % 1000;
    sum += layout.contentWidth;
  });
  keep(sum);
  layout.dispose();
}
