import 'dart:async';

import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/platform.dart';
import '../../../base/common/uri.dart';
import '../../../platform/configuration/common/configuration.dart';
import '../../../platform/dialogs/common/dialogs.dart';
import '../../../platform/notification/common/notification.dart';
import '../../../platform/notification/common/notification_message.dart';
import '../../../platform/quickinput/common/quick_input.dart';
import '../../../platform/theme/common/theme_service.dart';
import '../../../platform/undo_redo/common/undo_redo.dart';
import '../../../platform/undo_redo/common/undo_redo_service.dart';
import '../../common/core/misc/text_model_defaults.dart';
import '../../common/language_selector.dart';
import '../../common/languages/language.dart';
import '../../common/languages/language_configuration_registry.dart';
import '../../common/languages/modes_registry.dart';
import '../../common/model.dart';
import '../../common/model/text_model.dart';
import '../../common/services/language_features.dart';
import '../../common/services/language_service.dart';
import '../../contrib/anchor_select/browser/anchor_select.dart';
import '../../contrib/bracket_matching/browser/bracket_frames.dart';
import '../../contrib/bracket_matching/browser/bracket_matching.dart';
import '../../contrib/caret_operations/browser/caret_operations.dart';
import '../../contrib/clipboard/browser/clipboard.dart';
import '../../contrib/comment/browser/comment.dart';
import '../../contrib/cursor_undo/browser/cursor_undo.dart';
import '../../contrib/find/browser/expression_search.dart';
import '../../contrib/find/browser/find_controller.dart';
import '../../contrib/find/browser/find_services.dart';
import '../../contrib/folding/browser/folding.dart';
import '../../contrib/folding/browser/folding_commands.dart';
import '../../contrib/indentation/browser/auto_indent_on_paste.dart';
import '../../contrib/indentation/browser/indentation.dart';
import '../../contrib/insert_final_new_line/browser/insert_final_new_line.dart';
import '../../contrib/line_selection/browser/line_selection.dart';
import '../../contrib/lines_operations/browser/lines_operations.dart';
import '../../contrib/multicursor/browser/add_cursors.dart';
import '../../contrib/multicursor/browser/multicursor.dart';
import '../../contrib/multicursor/browser/selection_highlighter.dart';
import '../../contrib/smart_select/browser/smart_select.dart';
import '../../contrib/snippet/browser/snippet_controller.dart';
import '../../contrib/snippet/browser/snippet_environment.dart';
import '../../contrib/suggest/browser/suggest_commands.dart';
import '../../contrib/suggest/browser/suggest_controller.dart';
import '../../contrib/suggest/browser/suggest_memory.dart';
import '../../contrib/suggest/browser/word_suggestions.dart';
import '../../contrib/word_highlighter/browser/textual_highlight_provider.dart';
import '../../contrib/word_highlighter/browser/word_highlighter.dart';
import '../../contrib/word_operations/browser/word_operations.dart';
import '../../contrib/word_part_operations/browser/word_part_operations.dart';
import '../config/font_measurements.dart';
import '../controller/edit_context/clipboard_utils.dart';
import '../core_commands.dart';
import '../editor_extensions.dart';
import '../key_binding.dart';
import '../widget/code_editor/code_editor.dart';

/// What all editors of an application share.
///
/// The application makes it once, and disposes of it after its texts and
/// editors. What it hands in stays its own.
class EditorServices({
  required final FontMeasurements fontMeasurements,
  required final IThemeService themes,

  /// Calls a function before the next picture is drawn, unless the result is
  /// disposed of before.
  required final IDisposable Function(void Function() callback)
  scheduleAtNextAnimationFrame,

  /// Where all editors copy to and paste from. A view has the one of the system.
  required final IEditorClipboard clipboard,

  /// Without it nobody is asked: what needs an answer is not done.
  final IDialogService dialogs = const _NoDialogs(),
  final INotificationService notifications = const _NoNotifications(),

  /// Without it a command that needs the user to pick something does nothing.
  final IQuickInputService? quickInput,

  /// Without it the option `find.globalFindClipboard` has no effect.
  final IFindClipboard? findClipboard,

  /// Without it a search for an expression that takes long holds up the editor, as in
  /// VS Code.
  final IExpressionSearcher? expressionSearcher,

  /// Without it the choices of the find box are kept as long as this is there.
  IFindMemory? findMemory,

  /// What the variables of a snippet ask for, such as the folder that is open.
  SnippetEnvironment? snippetEnvironment,

  /// Without it what the user took from the lists of suggestions is kept as long as this
  /// is there.
  ISuggestMemoryStorage? suggestMemoryStorage,

  /// Has a screen reader say something when it is free. A view has a function for it.
  final void Function(String message) announce = _say,

  /// Runs a command of the application, by its name in VS Code. An editor asks
  /// for some that it does not have itself. One that takes longer can return a future.
  final FutureOr<void> Function(String id, [Object? arguments])?
  runApplicationCommand,

  /// The keys of the commands. [findKeyBinding] says which one counts.
  ///
  /// Those that copy, cut and paste are among them. So a list of the application
  /// begins with [defaultKeyBindings], or has [ClipboardCommands.keyBindings].
  final List<KeyBinding> keyBindings = defaultKeyBindings,

  /// The settings of the application, of which some are for a language, such as its
  /// brackets.
  final IConfigurationService configuration = const _NoConfiguration(),

  /// Who tells of the text of each language what the editor does not know itself.
  LanguageFeatures? languageFeatures,

  /// The parts that each editor gets when it is made, in this order. One that is there
  /// twice counts once.
  final List<EditorContribution<IDisposable>> contributions =
      defaultContributions,
}) extends Disposable {
  static void _say(String message) {}

  final LanguageFeatures languageFeatures =
      languageFeatures ?? LanguageFeatures();

  final IFindMemory findMemory = findMemory ?? FindMemory();

  final SnippetEnvironment snippetEnvironment =
      snippetEnvironment ?? SnippetEnvironment();

  final SuggestMemory suggestMemory = SuggestMemory(suggestMemoryStorage);

  final LanguageService _languages = LanguageService();
  ILanguageService get languages => _languages;
  late final LanguageConfigurationService _languageConfigurations;
  ILanguageConfigurationService get languageConfigurations =>
      _languageConfigurations;

  this {
    registerDisposable(_languages);
    registerDisposable(suggestMemory);
    registerDisposable(
      _languageConfigurations = LanguageConfigurationService(
        configurationService: configuration,
        languageService: _languages,
      ),
    );
    if (contributions.contains(WordHighlighter.contribution)) {
      const any = LanguageFilter(language: '*');
      const provider = TextualHighlightProvider();
      registerDisposable(
        this.languageFeatures.documentHighlight.register(any, provider),
      );
      registerDisposable(
        this.languageFeatures.multiDocumentHighlight.register(any, provider),
      );
    }
    if (contributions.contains(SuggestController.contribution)) {
      final words = registerDisposable(WordSuggestions(this));
      registerDisposable(
        this.languageFeatures.completion.register(
          const LanguageFilter(language: '*'),
          words,
        ),
      );
    }
  }

  late final IUndoRedoService undoRedo = UndoRedoService(
    dialogs,
    notifications,
  );

  /// The commands that an editor runs by their names.
  final EditorCommandRegistry commands = EditorCommandRegistry([
    ...CoreNavigationCommands.all,
    ...CoreEditingCommands.all,
    ...WordCommands.all,
    ...ClipboardCommands.all,
    ...BracketCommands.all,
    ...CaretCommands.all,
    ...CommentCommands.all,
    ...FinalNewLineCommands.all,
    ...FindCommands.all,
    ...FoldingCommands.all,
    ...IndentationCommands.all,
    ...LineSelectionCommands.all,
    ...LinesCommands.all,
    ...AddCursorCommands.all,
    ...MultiCursorCommands.all,
    ...CursorUndoCommands.all,
    ...SelectionAnchorCommands.all,
    ...SmartSelectCommands.all,
    ...SnippetCommands.all,
    ...SuggestCommands.all,
    ...WordHighlightCommands.all,
    ...WordPartCommands.all,
  ]);

  /// Those of VS Code.
  static const defaultKeyBindings = [
    ...CoreNavigationCommands.keyBindings,
    ...CoreEditingCommands.keyBindings,
    ...WordCommands.keyBindings,
    ...ClipboardCommands.keyBindings,
    ...BracketCommands.keyBindings,
    ...CaretCommands.keyBindings,
    ...CommentCommands.keyBindings,
    ...FindCommands.keyBindings,
    ...FoldingCommands.keyBindings,
    ...LineSelectionCommands.keyBindings,
    ...LinesCommands.keyBindings,
    ...AddCursorCommands.keyBindings,
    ...MultiCursorCommands.keyBindings,
    ...CursorUndoCommands.keyBindings,
    ...SelectionAnchorCommands.keyBindings,
    ...SmartSelectCommands.keyBindings,
    ...SnippetCommands.keyBindings,
    ...SuggestCommands.keyBindings,
    ...WordHighlightCommands.keyBindings,
    ...WordPartCommands.keyBindings,
  ];

  /// Those of VS Code that are ported.
  ///
  /// [SuggestController.contribution] is not among them as long as no view shows its
  /// list: Enter and Tab would take items that nobody sees.
  static const defaultContributions = <EditorContribution<IDisposable>>[
    BracketFrames.contribution,
    CursorUndo.contribution,
    SelectionAnchor.contribution,
    AutoIndentOnPaste.contribution,
    FindController.contribution,
    SnippetController.contribution,
    MultiCursorController.contribution,
    SelectionHighlighter.contribution,
    WordHighlighter.contribution,
    FoldingController.contribution,
  ];

  /// The options of a new text, as VS Code has them before a user changes a
  /// setting. The indentation is guessed from the text, and one step of it is as
  /// wide as a tab.
  ///
  /// The line ending is not among them: [createText] takes that of the system.
  static final defaultTextOptions = kDefaultTextModelCreationOptions.copyWith(
    indentSize: .tabSize,
    detectIndentation: kEditorModelDefaults.detectIndentation,
  );

  /// Makes a text, which the caller disposes of after it was shown.
  ///
  /// It takes the [language] as soon as somebody registers it. The [options] count
  /// as they are; to change some of them, begin with [defaultTextOptions].
  /// [defaultEol] is the line ending that the text gets if it has none yet: that of
  /// the system unless the caller or the [options] have another one.
  ITextModel createText(
    String text, {
    String language = kPlaintextLanguageId,
    ResourceUri? uri,
    DefaultEndOfLine? defaultEol,
    TextModelCreationOptions? options,
  }) {
    final selection = languages.createById(language);
    final model = TextModel(
      source: createTextBufferFactory(text),
      languageId: selection.languageId,
      creationOptions: (options ?? defaultTextOptions).copyWith(
        defaultEol:
            defaultEol ??
            options?.defaultEol ??
            (operatingSystem == .windows ? .crlf : .lf),
      ),
      uri: uri,
      undoRedoService: undoRedo,
      languageService: languages,
      languageConfigurationService: languageConfigurations,
    )..setLanguageSelection(selection);
    _texts.add(model);
    model.onWillDispose.listen((_) => _texts.remove(model));
    return model;
  }

  final Set<ITextModel> _texts = {};

  /// Those that [createText] has made and that are not disposed of, also if no editor
  /// shows them, and then others that an editor shows.
  Set<ITextModel> get texts => {
    ..._texts,
    for (final editor in _editors)
      if (editor.hasOpenText) editor.text,
  };

  // region Editors

  final List<CodeEditor> _editors = [];

  /// In the order in which they were made.
  List<CodeEditor> get editors => [..._editors];

  late final _onDidAddEditor = registerDisposable(Emitter<CodeEditor>());
  Event<CodeEditor> get onDidAddEditor => _onDidAddEditor.event;

  late final _onDidRemoveEditor = registerDisposable(Emitter<CodeEditor>());
  Event<CodeEditor> get onDidRemoveEditor => _onDidRemoveEditor.event;

  /// Only for the editor itself.
  void addEditor(CodeEditor editor) {
    _editors.add(editor);
    _onDidAddEditor.fire(editor);
  }

  /// Only for the editor itself.
  void removeEditor(CodeEditor editor) {
    if (_editors.remove(editor)) {
      if (_lastFocusedEditor == editor) {
        _lastFocusedEditor = null;
      }
      _onDidRemoveEditor.fire(editor);
    }
  }

  /// The editor in which the user types, or one whose widgets have the focus.
  CodeEditor? get focusedEditor {
    CodeEditor? result;
    for (final editor in _editors) {
      if (editor.hasTextFocus) {
        return editor;
      }
      if (editor.hasWidgetFocus) {
        result = editor;
      }
    }
    return result;
  }

  /// The one that has the focus or had it last, as long as it is there.
  CodeEditor? get activeEditor => focusedEditor ?? _lastFocusedEditor;
  CodeEditor? _lastFocusedEditor;

  /// Only for the editor itself.
  void onDidFocusEditor(CodeEditor editor) => _lastFocusedEditor = editor;

  // endregion
}

class const _NoDialogs() implements IDialogService {
  @override
  Future<bool> confirm({
    required String message,
    required String primaryButton,
    required String cancelButton,
  }) async => false;

  @override
  Future<T> prompt<T>({
    required String message,
    required List<({String label, T value})> buttons,
    required T cancelValue,
  }) async => cancelValue;
}

class const _NoNotifications() implements INotificationService {
  @override
  void warn(String message) {}

  @override
  void error(Object error) {}

  @override
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  ) {}
}

class const _NoConfiguration() implements IConfigurationService {
  @override
  Event<IConfigurationChangeEvent> get onDidChangeConfiguration => .none;

  @override
  Object? getValue(String section, [ConfigurationOverrides? overrides]) => null;
}
