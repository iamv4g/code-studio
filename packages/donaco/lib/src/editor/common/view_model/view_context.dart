import '../../../platform/theme/common/theme_service.dart';
import '../config/editor_configuration.dart';
import '../editor_theme.dart';
import '../view_event_handler.dart';
import '../view_layout/view_layout.dart';
import 'view_model_impl.dart';

/// What all parts of the view of an editor share.
class ViewContext(
  final IEditorConfiguration configuration,
  IColorTheme theme,
  final ViewModel viewModel,
) {
  final EditorTheme theme = EditorTheme(theme);

  ViewLayout get viewLayout => viewModel.viewLayout;

  void addEventHandler(ViewEventHandler eventHandler) =>
      viewModel.addViewEventHandler(eventHandler);

  void removeEventHandler(ViewEventHandler eventHandler) =>
      viewModel.removeViewEventHandler(eventHandler);
}
