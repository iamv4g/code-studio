import 'dart:async';
import 'dart:math' as math;

import '../../../../base/common/strings.dart' as strings;
import '../../../../nls.dart';
import '../../../../platform/quickinput/common/quick_input.dart';
import '../../../browser/editor_extensions.dart';
import '../../../common/config/editor_options.dart' show clampedInt;
import '../../../common/core/misc/text_model_defaults.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor/command_executor.dart' show SkipCommand;
import '../../../common/editor_common.dart';
import '../../../common/model.dart';
import '../../../common/view_model.dart';
import '../common/indentation.dart';

const _kNls = Nls('vs/editor/contrib/indentation/browser/indentation');

/// Writes the indentation of all lines with spaces or with tabs, as a step of its own to
/// undo, and what is typed afterwards too.
class const ConvertIndentationEditorCommand._(
  super.id, {
  required final bool _toSpaces,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final ICommandEditor(viewModel: ICursorViewModel(:model, :selections)) =
        editor;
    editor
      ..pushUndoStop()
      ..executeCommands(id, [
        ConvertIndentationCommand(
          selections.first,
          model.options.tabSize,
          toSpaces: _toSpaces,
        ),
        // One command does it for all of the cursors.
        for (final selection in selections.skip(1)) SkipCommand(selection),
      ])
      ..pushUndoStop();
    model.updateOptions(insertSpaces: _toSpaces);
  }
}

/// Indents lines by the rules of the language, as a step of its own to undo.
class const ReindentEditorCommand._(
  super.id, {
  required final bool _onlySelected,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final ICursorViewModel(:model, :selections, :cursorConfig) =
        editor.viewModel;
    final configurations = cursorConfig.languageConfigurationService;
    final edits = _onlySelected
        ? reindentSelectedLines(model, configurations, selections)
        : reindentLines(model, configurations);
    // Not even an end of the step before it.
    if (edits.isEmpty) return;
    editor
      ..pushUndoStop()
      ..executeEdits(id, edits)
      ..pushUndoStop();
  }
}

/// The size of a tab that the settings ask for, or the one of VS Code without a setting.
int _tabSizeOfSettings(ICommandEditor editor) => clampedInt(
  editor.getSetting('editor.tabSize'),
  kEditorModelDefaults.tabSize,
  minimum: 1,
  maximum: _kMaximumTabSize,
);

const _kMaximumTabSize = 100;

/// Sets the size of a tab, and what the indentation is written with from now on. The
/// lines stay as they are.
///
/// The argument is the size, from 1 to 100, in JSON as `{"tabSize": 4}`. Without it the
/// user picks one, and nothing happens if the user cancels or the application has no
/// [IQuickInputService].
class const ChangeIndentationSizeEditorCommand._(
  super.id, {

  /// Null to change only the size of a tab. The indentation changes with it if the text
  /// has the size of a tab for that too.
  required final bool? _insertSpaces,
}) extends EditorCommand<int?> {
  @override
  ({int? arguments})? parseArguments(Object? json) => switch (json) {
    null => (arguments: null),
    // JSON can have 4.0, which is no int on the VM.
    {'tabSize': final num size && >= 1 && <= _kMaximumTabSize}
        when size == size.truncate() =>
      (arguments: size.toInt()),
    Map() when !json.containsKey('tabSize') => (arguments: null),
    _ => null,
  };

  @override
  FutureOr<void> run(ICommandEditor editor, int? arguments, String source) {
    final ICursorViewModel(:model) = editor.viewModel;
    if (arguments != null) {
      RangeError.checkValueInInterval(arguments, 1, _kMaximumTabSize);
      _setSize(model, arguments);
    } else if (editor.quickInput case final quickInput?) {
      return _pickSize(model, quickInput, _tabSizeOfSettings(editor));
    }
  }

  Future<void> _pickSize(
    ITextModel model,
    IQuickInputService quickInput,
    int configured,
  ) async {
    final current = model.options.tabSize;
    final items = [
      for (var size = 1; size <= 8; size++)
        QuickPickItem(
          value: size,
          label: '$size',
          description: switch ((size == configured, size == current)) {
            (true, true) => _kNls.localize(
              'configuredTabSize',
              'Configured Tab Size',
            ),
            (true, false) => _kNls.localize(
              'defaultTabSize',
              'Default Tab Size',
            ),
            (false, true) => _kNls.localize(
              'currentTabSize',
              'Current Tab Size',
            ),
            (false, false) => null,
          },
        ),
    ];
    final size = await quickInput.pick(
      items,
      placeholder: _kNls.localize(
        'selectTabWidth',
        'Select Tab Size for Current File',
      ),
      active: items[math.min(current, items.length) - 1],
    );
    // The editor can show another text by now; the user picked for this one.
    if (size != null && !model.isDisposed) _setSize(model, size);
  }

  void _setSize(ITextModel model, int size) => _insertSpaces == null
      ? model.updateOptions(tabSize: size)
      : model.updateOptions(
          tabSize: size,
          indentSize: .new(size),
          insertSpaces: _insertSpaces,
        );
}

/// Finds out from the text how it is indented. What the text does not tell is as in the
/// settings `editor.tabSize` and `editor.insertSpaces`.
class const DetectIndentationEditorCommand._(super.id)
    extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) =>
      editor.viewModel.model.detectIndentation(
        defaultTabSize: _tabSizeOfSettings(editor),
        defaultInsertSpaces: switch (editor.getSetting('editor.insertSpaces')) {
          null => kEditorModelDefaults.insertSpaces,
          'false' => false,
          final value => isTruthy(value),
        },
      );
}

/// Writes the indentation of all lines with spaces only, or with as many tabs as there
/// are groups of [_tabSize] spaces.
class ConvertIndentationCommand(
  final Selection _selection,
  final int _tabSize, {
  required final bool _toSpaces,
}) implements ICommand {
  late final String _selectionId;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    _selectionId = builder.trackSelection(_selection);
    final spaces = ' ' * _tabSize;
    final (from, to) = _toSpaces ? ('\t', spaces) : (spaces, '\t');
    // A text has many lines and few indentations.
    final converted = <String, String>{};
    final lineCount = model.lineCount;
    for (var line = 1; line <= lineCount; line++) {
      final indentation = strings.getLeadingWhitespace(
        model.getLineContent(line),
      );
      if (indentation.isEmpty) continue;
      final result = converted[indentation] ??= indentation.replaceAll(
        from,
        to,
      );
      if (result == indentation) continue;
      builder.addEditOperation(
        Range(line, 1, line, indentation.length + 1),
        result,
      );
    }
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => helper.getTrackedSelection(_selectionId);
}

/// The commands for the indentation of a text. None has a key.
abstract final class IndentationCommands {
  static const convertToSpaces = ConvertIndentationEditorCommand._(
    'editor.action.indentationToSpaces',
    toSpaces: true,
  );
  static const convertToTabs = ConvertIndentationEditorCommand._(
    'editor.action.indentationToTabs',
    toSpaces: false,
  );
  static const indentUsingTabs = ChangeIndentationSizeEditorCommand._(
    'editor.action.indentUsingTabs',
    insertSpaces: false,
  );
  static const indentUsingSpaces = ChangeIndentationSizeEditorCommand._(
    'editor.action.indentUsingSpaces',
    insertSpaces: true,
  );
  static const changeTabDisplaySize = ChangeIndentationSizeEditorCommand._(
    'editor.action.changeTabDisplaySize',
    insertSpaces: null,
  );
  static const detectIndentation = DetectIndentationEditorCommand._(
    'editor.action.detectIndentation',
  );
  static const reindentLines = ReindentEditorCommand._(
    'editor.action.reindentlines',
    onlySelected: false,
  );
  static const reindentSelectedLines = ReindentEditorCommand._(
    'editor.action.reindentselectedlines',
    onlySelected: true,
  );

  static const all = <EditorCommand<Object?>>[
    convertToSpaces,
    convertToTabs,
    indentUsingTabs,
    indentUsingSpaces,
    changeTabDisplaySize,
    detectIndentation,
    reindentLines,
    reindentSelectedLines,
  ];
}
