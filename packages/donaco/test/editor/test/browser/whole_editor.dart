import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:test/test.dart';

import '../../../platform/theme/test/common/test_theme_service.dart';
import '../common/test_font_info.dart';
import 'test_clipboard.dart';

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createTestFontInfo();
}

class _Settings(final Map<String, Object?> _values)
    implements IConfigurationService {
  @override
  Event<IConfigurationChangeEvent> get onDidChangeConfiguration => .none;

  @override
  Object? getValue(String section, [ConfigurationOverrides? overrides]) =>
      _values['$section ${overrides?.overrideIdentifier}'] ?? _values[section];
}

/// Services as an application has them, for the rest of the test.
EditorServices createTestServices({
  void Function(String message) announce = _say,
  List<EditorContribution<IDisposable>> contributions =
      EditorServices.defaultContributions,
  TestThemeService? themes,
  IFindClipboard? findClipboard,
  IFindMemory? findMemory,
  IExpressionSearcher? expressionSearcher,
  IQuickInputService? quickInput,
  INotificationService? notifications,
  LanguageFeatures? languageFeatures,
  SnippetEnvironment? snippetEnvironment,
  IEditorClipboard? clipboard,
  Map<String, Object?> settings = const {},
  FutureOr<void> Function(String id, [Object? arguments])?
  runApplicationCommand,
}) {
  final font = _Font();
  themes ??= TestThemeService();
  final services = EditorServices(
    fontMeasurements: font,
    themes: themes,
    scheduleAtNextAnimationFrame: (_) => Disposable.none,
    clipboard: clipboard ?? TestClipboard(),
    announce: announce,
    contributions: contributions,
    findClipboard: findClipboard,
    findMemory: findMemory,
    expressionSearcher: expressionSearcher,
    quickInput: quickInput,
    languageFeatures: languageFeatures,
    notifications: notifications ?? const _Notifications(),
    snippetEnvironment: snippetEnvironment,
    configuration: _Settings(settings),
    runApplicationCommand: runApplicationCommand,
  );
  addTearDown(() {
    services.dispose();
    themes!.dispose();
    font.dispose();
  });
  return services;
}

void _say(String message) {}

/// A test that expects a message has to bring its own.
class const _Notifications() implements INotificationService {
  @override
  void warn(String message) => fail('Nobody expects "$message"');

  @override
  void error(Object error) => fail('Nobody expects "$error"');

  @override
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  ) => fail('Nobody expects a warning with choices');
}

/// A real editor on [text], or on [model], with its contributions, for the rest of the
/// test. In view are [linesInView] lines.
CodeEditor createWholeEditor(
  String text, {
  EditorServices? services,
  EditorOptions? options,
  int linesInView = 10,
  String language = kPlaintextLanguageId,
  ITextModel? model,
}) {
  services ??= createTestServices();
  model ??= services.createText(text, language: language);
  final editor = CodeEditor(services, text: model, options: options);
  editor.configuration.environment = EditorEnvironment(
    width: 500,
    height: linesInView * createTestFontInfo().lineHeight.toDouble(),
  );
  addTearDown(() {
    editor.dispose();
    model!.dispose();
  });
  return editor;
}

/// Notes what a view would be asked to show.
class RevealedRanges(CodeEditor editor) extends ViewEventHandler {
  this {
    editor.viewModel.addViewEventHandler(this);
    addTearDown(dispose);
  }

  final List<(Range, VerticalRevealType, ScrollType, {bool horizontally})>
  ranges = [];

  @override
  void handleEvents(List<ViewEvent> events) => ranges.addAll([
    for (final event in events.whereType<ViewRevealRangeRequestEvent>())
      (
        event.range,
        event.verticalType,
        event.scrollType,
        horizontally: event.revealsHorizontally,
      ),
  ]);
}
