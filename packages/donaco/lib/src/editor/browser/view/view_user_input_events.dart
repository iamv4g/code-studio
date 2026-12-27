import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../controller/mouse_handler.dart';
import '../controller/mouse_target.dart';

/// Something that the mouse does on an editor.
class const EditorMouseEvent({
  required final MouseInput input,

  /// What is under the mouse, in lines and columns of the text.
  required final MouseTarget target,
});

/// Tells what the mouse does on an editor.
///
/// What is under the mouse is only looked for when somebody listens.
class EditorMouseEvents() implements IDisposable {
  final Emitter<EditorMouseEvent> _onDown = Emitter();
  final Emitter<EditorMouseEvent> _onUp = Emitter();
  final Emitter<EditorMouseEvent> _onMove = Emitter();
  final Emitter<EditorMouseEvent> _onContextMenu = Emitter();
  final Emitter<MouseInput> _onLeave = Emitter();

  @override
  void dispose() {
    _onDown.dispose();
    _onUp.dispose();
    _onMove.dispose();
    _onContextMenu.dispose();
    _onLeave.dispose();
  }

  /// A button is pressed, also one that does nothing to the text. The selection
  /// has changed already.
  Event<EditorMouseEvent> get onDown => _onDown.event;

  /// A button is let go that was pressed on the editor, wherever the mouse is now.
  Event<EditorMouseEvent> get onUp => _onUp.event;

  /// The mouse moves over the editor, and selects nothing meanwhile.
  Event<EditorMouseEvent> get onMove => _onMove.event;

  /// The user asks for the menu.
  Event<EditorMouseEvent> get onContextMenu => _onContextMenu.event;

  /// The mouse has gone away from the editor.
  Event<MouseInput> get onLeave => _onLeave.event;

  void tellDown(MouseInput input, MouseTarget Function() find) =>
      _tell(_onDown, input, find);

  void tellUp(MouseInput input, MouseTarget Function() find) =>
      _tell(_onUp, input, find);

  void tellMove(MouseInput input, MouseTarget Function() find) =>
      _tell(_onMove, input, find);

  void tellContextMenu(MouseInput input, MouseTarget Function() find) =>
      _tell(_onContextMenu, input, find);

  void tellLeave(MouseInput input) => _onLeave.fire(input);

  void _tell(
    Emitter<EditorMouseEvent> emitter,
    MouseInput input,
    MouseTarget Function() find,
  ) {
    if (emitter.hasListeners) {
      emitter.fire(EditorMouseEvent(input: input, target: find()));
    }
  }
}
