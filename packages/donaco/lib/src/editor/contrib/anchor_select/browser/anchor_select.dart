import '../../../../base/common/html_content.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../nls.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';

const _kNls = Nls('vs/editor/contrib/anchorSelect/browser/anchorSelect');

/// A place in the text of one editor, from which the user can select later. It is a
/// decoration, so that it follows the text and is gone with it.
class SelectionAnchor(final CodeEditor _editor) implements IDisposable {
  static const contribution = EditorContribution(SelectionAnchor.new);

  static ModelDecorationOptions _options() => ModelDecorationOptions(
    description: 'selection-anchor',
    stickiness: .neverGrowsWhenTypingAtEdges,
    hoverMessage: [
      MarkdownString(_kNls.localize('selectionAnchor', 'Selection Anchor')),
    ],
    className: 'selection-anchor',
  );

  /// Another text can have a decoration with the same id.
  ({ITextModel text, String id})? _decoration;

  /// Where it is, or null if there is none in the text that the editor shows.
  Position? get position => switch (_decoration) {
    (:final text, :final id) when _editor.hasOpenText && text == _editor.text =>
      text.getDecorationRange(id)?.startPosition,
    _ => null,
  };

  /// Puts it at the first cursor.
  void set() {
    if (!_editor.hasOpenText) return;
    final position = _editor.selection.position;
    _replace([
      ModelDeltaDecoration(
        range: Range.fromPositions(position),
        options: _options(),
      ),
    ]);
    final Position(:lineNumber, :column) = position;
    _editor.announce(
      _kNls.localize('anchorSet', 'Anchor set at {0}:{1}', [
        lineNumber,
        column,
      ]),
    );
  }

  /// Moves the cursor to it and shows it.
  void goTo() {
    if (position case final position?) {
      _editor
        ..selection = .fromPositions(position)
        ..reveal(
          Range.fromPositions(position),
          place: .centerIfOutsideViewport,
        );
    }
  }

  /// Selects from it to the first cursor. It has done its work then.
  void select() {
    if (position case final position?) {
      _editor.selection = .fromPositions(position, _editor.selection.position);
      cancel();
    }
  }

  void cancel() => _replace(const []);

  void _replace(List<ModelDeltaDecoration> decorations) {
    final old = position == null ? null : _decoration?.id;
    _editor.changeDecorations((accessor) {
      // Before the listeners hear of it: one of them can replace the new one.
      _decoration = switch (accessor.deltaDecorations([?old], decorations)) {
        [final id] => (text: _editor.text, id: id),
        _ => null,
      };
    });
  }

  /// The decoration goes with the editor.
  @override
  void dispose() {}
}

class const _SelectionAnchorCommand(
  super.id,
  final void Function(SelectionAnchor anchor) _run, {
  final bool _needsAnchor = true,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      switch (editor.getContribution(SelectionAnchor.contribution)) {
        null => false,
        final anchor => !_needsAnchor || anchor.position != null,
      };

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    if (editor.getContribution(SelectionAnchor.contribution)
        case final anchor?) {
      _run(anchor);
    }
  }
}

/// The commands for selecting from a place that was marked before.
abstract final class SelectionAnchorCommands {
  static const EditorCommand<void> setSelectionAnchor = _SelectionAnchorCommand(
    'editor.action.setSelectionAnchor',
    _set,
    needsAnchor: false,
  );
  static const EditorCommand<void> goToSelectionAnchor =
      _SelectionAnchorCommand('editor.action.goToSelectionAnchor', _goTo);
  static const EditorCommand<void> selectFromAnchorToCursor =
      _SelectionAnchorCommand(
        'editor.action.selectFromAnchorToCursor',
        _select,
      );
  static const EditorCommand<void> cancelSelectionAnchor =
      _SelectionAnchorCommand('editor.action.cancelSelectionAnchor', _cancel);

  static void _set(SelectionAnchor anchor) => anchor.set();
  static void _goTo(SelectionAnchor anchor) => anchor.goTo();
  static void _select(SelectionAnchor anchor) => anchor.select();
  static void _cancel(SelectionAnchor anchor) => anchor.cancel();

  static const all = [
    setSelectionAnchor,
    goToSelectionAnchor,
    selectFromAnchorToCursor,
    cancelSelectionAnchor,
  ];

  static const keyBindings = [
    KeyBinding(setSelectionAnchor, [
      .new(.keyK, ctrlCmd: true),
      .new(.keyB, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(selectFromAnchorToCursor, [
      .new(.keyK, ctrlCmd: true),
      .new(.keyK, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(cancelSelectionAnchor, [
      .new(.escape),
    ], weight: KeyBindingWeight.editorContrib),
  ];
}
