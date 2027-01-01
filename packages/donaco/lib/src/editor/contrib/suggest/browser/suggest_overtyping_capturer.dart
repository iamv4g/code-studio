import '../../../../base/common/lifecycle.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../snippet/browser/snippet_variables.dart';
import 'suggest_model.dart';

/// Keeps what was selected when the user typed over it, for the snippet that they take
/// from the list which that letter has brought.
class OvertypingCapturer(CodeEditor editor, SuggestModel model)
    extends Disposable {
  List<OvertypedText> _overtyped = const [];

  /// So much of a text is kept at most.
  static const _maxLength = 51200;

  this {
    registerDisposable(
      editor.onWillType.listen((_) {
        // The letters after the first one belong to the same word.
        if (model.activeTrigger != null) return;
        _overtyped = _selectedIn(editor);
      }),
    );
  }

  static List<OvertypedText> _selectedIn(CodeEditor editor) {
    final selections = editor.selections;
    if (selections.every((it) => it.isEmpty)) return const [];
    final text = editor.text;
    return [
      for (final selection in selections)
        if (text.getValueLengthInRange(selection) > _maxLength)
          (text: '', isMultiline: false)
        else
          (
            text: text.getValueInRange(selection),
            isMultiline: selection.startLineNumber != selection.endLineNumber,
          ),
    ];
  }

  OvertypedText? operator [](int selectionIndex) =>
      _overtyped.elementAtOrNull(selectionIndex);
}
