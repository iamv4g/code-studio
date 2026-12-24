import 'package:donaco/donaco.dart';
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
