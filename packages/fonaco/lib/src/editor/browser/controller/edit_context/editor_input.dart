import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../view.dart';
import 'key_press.dart';
import 'system_clipboard.dart';
import 'system_text_input.dart';

/// Gives the keyboard and the text input of the system to an editor while it has
/// the focus: it goes around the widget that shows the editor.
class const EditorInput({
  required final ICommandEditor editor,

  /// Nothing else may set its focus.
  required final ViewModel viewModel,

  /// Does what is typed. Another one opens a new connection to the system, so an
  /// application keeps the one that it has.
  required final ICommandDelegate commands,

  /// What shows the editor in [child], so that the list of an input method opens
  /// beside the text. Null if there is none.
  required final EditorView? view,

  /// The keys of the commands; see [findKeyBinding].
  required final List<KeyBinding> keyBindings,

  /// Where it copies to and pastes from, or null for [systemClipboard].
  final IEditorClipboard? clipboard,

  /// Gets each key of the text before the editor, which only sees those that it
  /// ignores. A key of a widget inside of the editor does not come here.
  final FocusOnKeyEventCallback? onKeyEvent,

  /// Its own [FocusNode.onKeyEvent] is not called; [onKeyEvent] is for that.
  final FocusNode? focusNode,
  final bool autofocus = false,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<EditorInput> createState() => _EditorInputState();
}

/// The focus of one editor, which a second widget can show before the first one
/// is gone.
class _Focus(final ViewModel _viewModel) {
  static final _all = Expando<_Focus>();

  factory of(ViewModel viewModel) => _all[viewModel] ??= _Focus(viewModel);

  /// The widget whose text has it.
  _EditorInputState? owner;

  /// The widget that has it for its text or for a widget inside.
  _EditorInputState? widgetOwner;
  bool _isTold = false;

  /// Notes what [editor] has, which can have it no more only if it had it.
  void setOwner(
    _EditorInputState editor, {
    required bool hasFocus,
    required bool hasWidgetFocus,
  }) {
    _EditorInputState? next(_EditorInputState? now, {required bool has}) =>
        has ? editor : (now == editor ? null : now);
    owner = next(owner, has: hasFocus);
    widgetOwner = next(widgetOwner, has: hasWidgetFocus);
  }

  /// The text never has it without the widget, for those who hear of it.
  void tellOfLoss() {
    if (owner == null) {
      _tellOfText(hasFocus: false);
    }
    if (widgetOwner == null) {
      _tellOfWidget(hasFocus: false);
    }
  }

  void tellOfGain() {
    if (widgetOwner != null) {
      _tellOfWidget(hasFocus: true);
    }
    if (owner != null) {
      _tellOfText(hasFocus: true);
    }
  }

  void _tellOfText({required bool hasFocus}) {
    // The widget around may have disposed of it in the same frame.
    if (hasFocus != _isTold && !_viewModel.isDisposed) {
      _isTold = hasFocus;
      _viewModel.hasFocus = hasFocus;
    }
  }

  /// Nobody hears of it when the view model is disposed of, so it need not ask.
  void _tellOfWidget({required bool hasFocus}) {
    final told = _FocusWatch.told;
    if (hasFocus ? told.add(this) : told.remove(this)) {
      _viewModel.hasWidgetFocus = hasFocus;
    }
  }
}

/// Watches the focus for all editors at once: Flutter calls its listeners in the
/// order in which they came, but the editor that loses the focus has to hear of it
/// before the one that gets it.
abstract final class _FocusWatch {
  static final _editors = <_EditorInputState>{};

  /// Those that were told that the widget has the focus. Nothing may show them any
  /// more.
  static final told = <_Focus>{};

  static void add(_EditorInputState editor) {
    if (_editors.isEmpty) {
      // The node of an editor does not hear that a widget inside is gone with the
      // focus.
      FocusManager.instance.addListener(_check);
    }
    _editors.add(editor);
    checkLater();
  }

  static void remove(_EditorInputState editor) {
    _editors.remove(editor);
    if (_editors.isEmpty) {
      FocusManager.instance.removeListener(_check);
    }
  }

  static void leave(_EditorInputState editor, ViewModel viewModel) {
    _Focus.of(viewModel)
        .setOwner(editor, hasFocus: false, hasWidgetFocus: false);
    checkLater();
  }

  /// Looks at the focus when Flutter has built all widgets. Those that hear of it
  /// may want to change, and a widget that has the focus can have come or gone,
  /// which Flutter tells nobody. What gets the focus of a widget that has gone is
  /// not decided yet then.
  static void checkLater() => scheduleMicrotask(() {
    FocusManager.instance.applyFocusChangesIfNeeded();
    _check();
  });

  static void _check() {
    final editors = _editors.toList();
    final all = {...told, for (final editor in editors) editor.readFocus()};
    for (final focus in all) {
      focus.tellOfLoss();
    }
    for (final focus in all) {
      focus.tellOfGain();
    }
    // First all that close: to open one can fail, when only the text is gone.
    for (final editor in editors) {
      editor.closeWithoutFocus();
    }
    for (final editor in editors) {
      editor.openWithFocus();
    }
  }
}

class _EditorInputState extends State<EditorInput> {
  /// The one of the application, or one of our own.
  late FocusNode _node;
  bool _hasFocus = false;

  /// While the editor has the focus.
  SystemTextInput? _textInput;

  @override
  void initState() {
    super.initState();
    _node = widget.focusNode ?? FocusNode();
    _FocusWatch.add(this);
  }

  @override
  void didUpdateWidget(EditorInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      _FocusWatch.leave(this, oldWidget.viewModel);
    }
    if (_hasFocus &&
        (oldWidget.viewModel != widget.viewModel ||
            oldWidget.commands != widget.commands ||
            oldWidget.view != widget.view)) {
      _closeTextInput();
      _openTextInput();
    }
    if (oldWidget.focusNode != widget.focusNode) {
      _leaveNode(oldWidget);
      _node = widget.focusNode ?? FocusNode();
    }
    if (oldWidget.view != widget.view &&
        _node.hasFocus &&
        !_node.hasPrimaryFocus) {
      // What had it in a zone goes with the view.
      _node.requestFocus();
    }
    _FocusWatch.checkLater();
  }

  @override
  void dispose() {
    _FocusWatch.remove(this);
    _leaveNode(widget);
    _closeTextInput();
    _FocusWatch.leave(this, widget.viewModel);
    super.dispose();
  }

  /// The text has the focus only while no widget inside of the editor has it.
  _Focus readFocus() {
    _hasFocus = _node.hasPrimaryFocus;
    return _Focus.of(widget.viewModel)
      ..setOwner(this, hasFocus: _hasFocus, hasWidgetFocus: _node.hasFocus);
  }

  void closeWithoutFocus() {
    if (!_hasFocus) {
      _closeTextInput();
    }
  }

  void openWithFocus() {
    // Who heard of the focus may have disposed of the editor.
    if (_hasFocus && _textInput == null && !widget.viewModel.isDisposed) {
      _openTextInput();
    }
  }

  void _openTextInput() => _textInput = SystemTextInput(
    widget.viewModel,
    widget.commands,
    view: widget.view,
    viewId: View.of(context).viewId,
    // The application can give another node meanwhile.
    onClosed: () => _node.unfocus(),
  );

  void _closeTextInput() {
    _textInput?.dispose();
    _textInput = null;
  }

  void _leaveNode(EditorInput widget) {
    if (widget.focusNode == null) {
      _node.dispose();
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (!node.hasPrimaryFocus) {
      return _onKeyOfWidget(event);
    }
    final textInput = _textInput;
    final isOwnKeyAgain = textInput != null && textInput.isOwnKeyAgain(event);
    if (widget.onKeyEvent?.call(node, event) case final result?
        when result != .ignored) {
      return result;
    }
    if (event is KeyUpEvent) {
      return .ignored;
    }
    if (isOwnKeyAgain) {
      return .handled;
    }
    textInput?.forgetKey();
    final isForInputMethod =
        textInput != null && textInput.isComposing && _isForInputMethodFirst;
    if (isForInputMethod) {
      final meaning = meaningOf(
        event,
        HardwareKeyboard.instance,
        isComposing: false,
      );
      if (meaning case CommandKey(:final press)) {
        if (_findBinding(press) case final binding?) {
          textInput.leaveKey(event, press.key, () => _run(binding));
        }
      }
    }
    switch (meaningOf(
      event,
      HardwareKeyboard.instance,
      isComposing: isForInputMethod,
    )) {
      case OtherKey():
        // The application may know it.
        return .ignored;
      case TextKey():
        // For the input method, and for no shortcut of the application: a space
        // would press a button or scroll.
        return .skipRemainingHandlers;
      case CommandKey(:final press, :final typesText):
        if (_findBinding(press) case final binding?) {
          _run(binding);
          return .handled;
        }
        if (ClipboardAction.of(press) case final action?) {
          _useClipboard(action).then<void>((_) {}, onError: onUnexpectedError);
          return .handled;
        }
        return typesText ? .skipRemainingHandlers : .ignored;
    }
  }

  /// A key that a widget inside of the editor has not taken. Nothing is typed, and
  /// only the commands that hold for widgets too are run.
  KeyEventResult _onKeyOfWidget(KeyEvent event) {
    if (event is KeyUpEvent || _isFieldComposing && _isForInputMethodFirst) {
      return .ignored;
    }
    final meaning = meaningOf(
      event,
      HardwareKeyboard.instance,
      isComposing: false,
    );
    if (meaning case CommandKey(:final press)) {
      if (_findBinding(press, textHasFocus: false) case final binding?) {
        _run(binding);
        return .handled;
      }
    }
    return .ignored;
  }

  /// Whether an input method composes a text in the field that has the focus. An
  /// empty one, as macOS can leave it behind, is none.
  static bool get _isFieldComposing => switch (FocusManager
      .instance
      .primaryFocus
      ?.context
      ?.findAncestorStateOfType<EditableTextState>()) {
    EditableTextState(:final textEditingValue) =>
      !textEditingValue.composing.isCollapsed,
    null => false,
  };

  /// Whether an input method that composes gets the key that is pressed before any
  /// command. On Windows it has had it already, and did not want it. On macOS a key
  /// with Cmd is for the application first.
  static bool get _isForInputMethodFirst => switch (operatingSystem) {
    .windows => false,
    .macintosh => !HardwareKeyboard.instance.isMetaPressed,
    .linux => true,
  };

  KeyBinding? _findBinding(KeyPress press, {bool textHasFocus = true}) =>
      findKeyBinding(
        widget.keyBindings,
        press,
        widget.editor,
        textHasFocus: textHasFocus,
        hasScreenReader:
            widget.viewModel.getEditorOption(.accessibilitySupport) == .enabled,
      );

  Future<void> _useClipboard(ClipboardAction action) async {
    // The editor can have another text for which Flutter has not built it yet.
    final EditorInput(:editor, :commands) = widget;
    final viewModel = editor.viewModel as ViewModel;
    final clipboard = widget.clipboard ?? systemClipboard;
    switch (action) {
      case .copy || .cut:
        final copied = textToCopy(viewModel);
        // Nothing to copy leaves what is in the clipboard.
        final written = copied == null
            ? null
            : clipboard.write(copied.text, copied.metadata);
        // Not after the clipboard has it, so that the next key finds it done.
        // Without a text it still ends the step for undo.
        if (action == .cut) {
          commands.cut();
        }
        await written;
      case .paste:
        final content = await clipboard.read();
        if (mounted &&
            widget.editor.viewModel == viewModel &&
            !viewModel.isDisposed) {
          pasteContent(content, viewModel, widget.commands);
        }
    }
  }

  void _run(KeyBinding binding) {
    try {
      final (status: _, :completion) = binding.command.executeJson(
        widget.editor,
        binding.arguments,
      );
      completion?.then<void>((_) {}, onError: onUnexpectedError);
    } catch (error, stackTrace) {
      // Otherwise Flutter takes the key for one that nobody wanted, and the
      // system types it.
      onUnexpectedError(error, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    autofocus: widget.autofocus,
    onKeyEvent: _onKeyEvent,
    child: widget.child,
  );
}
