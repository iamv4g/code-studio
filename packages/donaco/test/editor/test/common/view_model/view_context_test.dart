import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:test/test.dart';

import '../../../../platform/theme/test/common/test_theme_service.dart';
import '../../browser/view_model/test_view_model.dart';

class _Handler() extends ViewEventHandler {
  int count = 0;

  @override
  void handleEvents(List<ViewEvent> events) => count += events.length;
}

void main() {
  test('shares the view model, its layout and the theme', () {
    testViewModel([''], EditorOptions(), (viewModel, _, configuration) {
      final theme = TestColorTheme();
      final context = ViewContext(configuration, theme, viewModel);
      expect(context.configuration, same(configuration));
      expect(context.theme.value, same(theme));
      expect(context.viewLayout, same(viewModel.viewLayout));

      final handler = _Handler();
      context.addEventHandler(handler);
      viewModel.onCompositionStart();
      expect(handler.count, 1);
      context.removeEventHandler(handler);
      viewModel.onCompositionEnd();
      expect(handler.count, 1);
      handler.dispose();
    });
  });
}
