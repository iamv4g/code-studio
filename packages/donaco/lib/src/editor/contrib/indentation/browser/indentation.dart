import '../../../../base/common/strings.dart' as strings;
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

/// Finds out from the text how it is indented. What the text does not tell is as in the
/// settings `editor.tabSize` and `editor.insertSpaces`.
class const DetectIndentationEditorCommand._(super.id)
    extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) =>
      editor.viewModel.model.detectIndentation(
        defaultTabSize: clampedInt(
          editor.getSetting('editor.tabSize'),
          kEditorModelDefaults.tabSize,
          minimum: 1,
          maximum: 100,
        ),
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
    detectIndentation,
    reindentLines,
    reindentSelectedLines,
  ];
}
