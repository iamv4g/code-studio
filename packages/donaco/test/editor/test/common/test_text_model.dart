import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/languages/modes_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import 'core/test_language_id_codec.dart';
import 'modes/test_language_configuration_service.dart';

/// Creates a text model with services of its own, which it disposes of.
TextModel createTextModel(
  String text, {
  ITextBufferFactory? source,
  String languageId = kPlaintextLanguageId,
  ResourceUri? uri,
  ILanguageConfigurationService? languageConfigurationService,
  ILanguageIdCodec? languageIdCodec,
  int? tabSize,
  IndentSize? indentSize,
  bool? insertSpaces,
  bool? detectIndentation,
  bool? trimAutoWhitespace,
  DefaultEndOfLine? defaultEol,
  bool? isForSimpleWidget,
  bool? largeFileOptimizations,
}) {
  final defaults = kDefaultTextModelCreationOptions;
  final services = DisposableStore();
  languageConfigurationService ??= services
      .add<TestLanguageConfigurationService>(
        TestLanguageConfigurationService(),
      );
  final model = TextModel(
    source: source ?? createTextBufferFactory(text),
    languageId: languageId,
    uri: uri,
    creationOptions: TextModelCreationOptions(
      tabSize: tabSize ?? defaults.tabSize,
      indentSize: indentSize ?? defaults.indentSize,
      insertSpaces: insertSpaces ?? defaults.insertSpaces,
      detectIndentation: detectIndentation ?? defaults.detectIndentation,
      trimAutoWhitespace: trimAutoWhitespace ?? defaults.trimAutoWhitespace,
      defaultEol: defaultEol ?? defaults.defaultEol,
      isForSimpleWidget: isForSimpleWidget ?? defaults.isForSimpleWidget,
      largeFileOptimizations:
          largeFileOptimizations ?? defaults.largeFileOptimizations,
      bracketPairColorizationOptions: defaults.bracketPairColorizationOptions,
    ),
    undoRedoService: createTestUndoRedoService(),
    languageService: TestLanguageService(languageIdCodec),
    languageConfigurationService: languageConfigurationService,
  );
  return model..registerDisposable(services);
}

IUndoRedoService createTestUndoRedoService() =>
    UndoRedoService(_NoDialogs(), _NoDialogs());

/// Fails if something asks the user.
class _NoDialogs implements IDialogService, INotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// What a text model needs of the languages.
class TestLanguageService([ILanguageIdCodec? languageIdCodec])
    implements ILanguageService {
  final List<String> requested = [];

  @override
  final ILanguageIdCodec languageIdCodec =
      languageIdCodec ?? TestLanguageIdCodec();

  @override
  void requestRichLanguageFeatures(String languageId) =>
      requested.add(languageId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
