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

  /// Gets each key before the editor, which only sees those that it ignores.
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
  bool _isWidgetTold = false;

  /// The text never has it without the widget, for those who hear of it.
  void tell() {
    if (widgetOwner != null) {
      _tellOfWidget(hasFocus: true);
    }
    final hasFocus = owner != null;
    // The widget around may have disposed of it in the same frame.
    if (hasFocus != _isTold && !_viewModel.isDisposed) {
      _isTold = hasFocus;
      _viewModel.hasFocus = hasFocus;
    }
    if (widgetOwner == null) {
      _tellOfWidget(hasFocus: false);
    }
  }

  /// Nobody hears of it when the view model is disposed of, so it need not ask.
  void _tellOfWidget({required bool hasFocus}) {
    if (hasFocus != _isWidgetTold) {
      _isWidgetTold = hasFocus;
      _viewModel.hasWidgetFocus = hasFocus;
    }
  }
}

class _EditorInputState extends State<EditorInput> {
  /// The one of the application, or one of our own.
  late FocusNode _node;
  bool _hasFocus = false;

  /// Whether the text or a widget inside of the editor has the focus.
  bool _hasWidgetFocus = false;

  /// While the editor has the focus.
  SystemTextInput? _textInput;

  @override
  void initState() {
    super.initState();
    _node = widget.focusNode ?? FocusNode();
    _node.addListener(_onFocusChanged);
    // That of the application can have the focus from another widget.
    if (_node.hasFocus) {
      _readFocus();
      _tellLater(widget.viewModel);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The node had the focus when the widget was made.
    if (_hasFocus && _textInput == null) {
      _openTextInput();
    }
  }

  @override
  void didUpdateWidget(EditorInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hasWidgetFocus && oldWidget.viewModel != widget.viewModel) {
      _leaveLater(oldWidget.viewModel);
      _tellLater(widget.viewModel);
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
      _node.addListener(_onFocusChanged);
      final hadFocus = _hasFocus;
      if (_readFocus()) {
        _tellLater(widget.viewModel);
      }
      if (_hasFocus != hadFocus) {
        _openOrClose();
      }
    }
  }

  @override
  void dispose() {
    _leaveNode(widget);
    _closeTextInput();
    if (_hasWidgetFocus) {
      _leaveLater(widget.viewModel);
    }
    super.dispose();
  }

  /// Whether the focus is another one than before.
  bool _readFocus() {
    final FocusNode(hasPrimaryFocus: hasFocus, hasFocus: hasWidgetFocus) =
        _node;
    if (hasFocus == _hasFocus && hasWidgetFocus == _hasWidgetFocus) {
      return false;
    }
    _hasFocus = hasFocus;
    _hasWidgetFocus = hasWidgetFocus;
    return true;
  }

  _Focus _setFocus(
    ViewModel viewModel, {
    required bool hasFocus,
    required bool hasWidgetFocus,
  }) {
    _EditorInputState? owner(_EditorInputState? now, {required bool has}) =>
        has ? this : (now == this ? null : now);
    final focus = _Focus.of(viewModel);
    return focus
      ..owner = owner(focus.owner, has: hasFocus)
      ..widgetOwner = owner(focus.widgetOwner, has: hasWidgetFocus);
  }

  _Focus _takeFocus(ViewModel viewModel) => _setFocus(
    viewModel,
    hasFocus: _hasFocus,
    hasWidgetFocus: _hasWidgetFocus,
  );

  /// Tells [viewModel] of the focus when Flutter has built all widgets: those that
  /// hear of it may want to change.
  void _tellLater(ViewModel viewModel) =>
      scheduleMicrotask(_takeFocus(viewModel).tell);

  void _leaveLater(ViewModel viewModel) => scheduleMicrotask(
    _setFocus(viewModel, hasFocus: false, hasWidgetFocus: false).tell,
  );

  void _openOrClose() => _hasFocus ? _openTextInput() : _closeTextInput();

  void _openTextInput() => _textInput = SystemTextInput(
    widget.viewModel,
    widget.commands,
    view: widget.view,
    viewId: View.of(context).viewId,
    onClosed: _node.unfocus,
  );

  void _closeTextInput() {
    _textInput?.dispose();
    _textInput = null;
  }

  void _leaveNode(EditorInput widget) {
    _node.removeListener(_onFocusChanged);
    if (widget.focusNode == null) {
      _node.dispose();
    }
  }

  /// The text has the focus only while no widget inside of the editor has it.
  void _onFocusChanged() {
    final hadFocus = _hasFocus;
    if (_readFocus()) {
      _takeFocus(widget.viewModel).tell();
    }
    if (_hasFocus != hadFocus) {
      _openOrClose();
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (!node.hasPrimaryFocus) {
      return _onKeyOfWidget(event);
    }
    if (widget.onKeyEvent?.call(node, event) case final result?
        when result != .ignored) {
      return result;
    }
    if (event is KeyUpEvent) {
      return .ignored;
    }
    final textInput = _textInput?..forgetKey();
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
          textInput.leaveKey(press.key, () => _run(binding));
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

  /// Whether an input method composes a text in the field that has the focus.
  static bool get _isFieldComposing =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.textEditingValue
          .isComposingRangeValid ??
      false;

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
    final EditorInput(:viewModel, :commands) = widget;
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
        if (mounted && widget.viewModel == viewModel && !viewModel.isDisposed) {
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
