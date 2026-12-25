// Upstream: src/vs/editor/test/browser/viewModel/testViewModel.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import '../../../../platform/theme/test/common/test_theme_service.dart';
import '../../common/modes/test_language_configuration_service.dart';
import '../../common/test_text_model.dart';
import '../config/test_configuration.dart';

/// Runs [callback] with a view model on [text], which it disposes of.
void testViewModel(
  List<String> text,
  EditorOptions options,
  void Function(
    ViewModel viewModel,
    TextModel model,
    TestConfiguration configuration,
  )
  callback,
) {
  final model = createTextModel(text.join('\n'));
  try {
    testViewModelOfModel(model, options, callback);
  } finally {
    model.dispose();
  }
}

/// Like [testViewModel], for a model that the caller creates and disposes of.
void testViewModelOfModel(
  TextModel model,
  EditorOptions options,
  void Function(
    ViewModel viewModel,
    TextModel model,
    TestConfiguration configuration,
  )
  callback,
) {
  final configuration = TestConfiguration(options);
  final languageConfigurations = TestLanguageConfigurationService();
  final themeService = TestThemeService();
  final viewModel = createTestViewModel(
    model,
    configuration,
    languageConfigurationService: languageConfigurations,
    themeService: themeService,
  );
  try {
    callback(viewModel, model, configuration);
  } finally {
    viewModel.dispose();
    configuration.dispose();
    languageConfigurations.dispose();
    themeService.dispose();
  }
}

/// A view model whose frames do not come by themselves.
ViewModel createTestViewModel(
  TextModel model,
  TestConfiguration configuration, {
  required ILanguageConfigurationService languageConfigurationService,
  required IThemeService themeService,
  int editorId = 1,
  IAttachedView attachedView = const NoAttachedView(),
  List<void Function()>? frames,
  ILineBreaksComputerFactory? advancedLineBreaks,
  ILineBreaksComputerFactory? simpleLineBreaks,
  BatchChanges? batchChanges,
}) {
  final lineBreaks = MonospaceLineBreaksComputerFactory.fromOptions(
    configuration.options,
  );
  return ViewModel(
    editorId: editorId,
    configuration: configuration,
    model: model,
    advancedLineBreaksComputerFactory: advancedLineBreaks ?? lineBreaks,
    simpleLineBreaksComputerFactory: simpleLineBreaks ?? lineBreaks,
    scheduleAtNextAnimationFrame: (callback) {
      frames!.add(callback);
      return toDisposable(() => frames.remove(callback));
    },
    languageConfigurationService: languageConfigurationService,
    themeService: themeService,
    attachedView: attachedView,
    batchChanges: batchChanges ?? <T>(change) => change(),
  );
}

class const NoAttachedView() implements IAttachedView {
  @override
  void setVisibleLines(
    List<({int startLineNumber, int endLineNumber})> visibleLines, {
    required bool stabilized,
  }) {}
}
