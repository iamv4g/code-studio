import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:test/test.dart';

import 'test_code_editor.dart';

/// Runs the command that [createCommand] returns for [selection] in an editor
/// with [lines], and expects what is there afterwards. [configuration] is that
/// of the language.
void testCommand(
  List<String> lines,
  Selection selection,
  ICommand Function(
    ILanguageConfigurationService configurations,
    Selection selection,
  )
  createCommand,
  List<String> expectedLines,
  Selection expectedSelection, {
  LanguageConfiguration? configuration,
}) => withTestCodeEditor(configuration: configuration, lines.join('\n'), (
  editor,
) {
  editor
    ..selections = [selection]
    ..executeCommands('tests', [
      createCommand(editor.configurations, editor.selection),
    ]);
  expect(editor.model.getLinesContent(), expectedLines);
  expect(editor.selection, expectedSelection);
});

/// Runs the command that [createCommand] returns in an empty line, where it has
/// to insert [expected], and then types in another line. White space that the
/// editor has inserted by itself goes away with that, but not that of a command
/// for which the user has asked.
void testKeepsWhitespace(
  ICommand Function(
    ILanguageConfigurationService configurations,
    Selection selection,
  )
  createCommand,
  String expected,
) => withTestCodeEditor('one\n', (editor) {
  const selection = Selection(2, 1, 2, 1);
  editor
    ..selections = [selection]
    ..executeCommands('tests', [
      createCommand(editor.configurations, selection),
    ]);
  expect(editor.model.getLinesContent(), ['one', expected]);
  editor
    ..selections = const [Selection(1, 4, 1, 4)]
    ..executeCommands('tests', const [ReplaceCommand(Range(1, 4, 1, 4), '!')]);
  expect(editor.model.getLinesContent(), ['one!', expected]);
});

typedef TestEdit = ({Range range, String? text, bool forceMoveMarkers});

/// Extract edit operations if [command] were to execute on [model]
List<TestEdit> getEditOperations(ITextModel model, ICommand command) {
  final builder = _EditOperationBuilder();
  command.getEditOperations(model, builder);
  return builder.operations;
}

class _EditOperationBuilder implements IEditOperationBuilder {
  final List<TestEdit> operations = [];

  @override
  void addEditOperation(
    Range range,
    String? text, {
    bool forceMoveMarkers = false,
  }) => operations.add((
    range: range,
    text: text,
    forceMoveMarkers: forceMoveMarkers,
  ));

  @override
  void addTrackedEditOperation(
    Range range,
    String? text, {
    bool forceMoveMarkers = false,
  }) => addEditOperation(range, text, forceMoveMarkers: forceMoveMarkers);

  @override
  String trackSelection(Selection selection, {bool? trackPreviousOnEmpty}) =>
      '';
}
