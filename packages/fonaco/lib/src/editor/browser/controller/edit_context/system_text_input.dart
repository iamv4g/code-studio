import 'dart:async';

import 'package:donaco/view.dart';
import 'package:flutter/services.dart';

/// The connection of an editor to the text input of the system, through which
/// come the letters, what an input method makes of them, and a text that is
/// dictated or chosen from a list.
class SystemTextInput(
  final ViewModel _viewModel,
  final ICommandDelegate _commands, {
  required int viewId,

  /// Called when the system has closed the connection.
  required final void Function() _onClosed,
}) extends ViewEventHandler with TextInputClient, DeltaTextInputClient {
  late final TextInputConnection _connection;
  late final EditContext _context = EditContext(
    _viewModel,
    _commands,
    send: _send,
  );

  /// Whether the system will hear of a change when all of it is done.
  bool _willUpdate = false;
  bool _isDisposed = false;

  this {
    _viewModel.addViewEventHandler(this);
    _connection = TextInput.attach(
      this,
      TextInputConfiguration(
        viewId: viewId,
        inputType: .multiline,
        inputAction: .newline,
        enableDeltaModel: true,
        // Nothing may change a text that is code.
        autocorrect: false,
        enableSuggestions: false,
        smartDashesType: .disabled,
        smartQuotesType: .disabled,
      ),
    );
    _context.update();
    _connection.show();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _viewModel.removeViewEventHandler(this);
    if (_connection.attached) {
      _connection.close();
    }
    super.dispose();
  }

  /// Tells the system the text around the cursor if it is another one.
  void update() {
    if (_connection.attached) {
      _context.update();
    }
  }

  void _send(TextInputState state) => _connection.setEditingState(
    TextEditingValue(
      text: state.text,
      selection: TextSelection(
        baseOffset: state.selectionStart,
        extentOffset: state.selectionEnd,
      ),
    ),
  );

  @override
  void handleEvents(List<ViewEvent> events) {
    if (!_willUpdate && events.any(_changesText)) {
      // A program can make many changes one after the other.
      _willUpdate = true;
      scheduleMicrotask(() {
        _willUpdate = false;
        if (!_isDisposed) {
          update();
        }
      });
    }
  }

  static bool _changesText(ViewEvent event) => switch (event) {
    ViewCursorStateChangedEvent() ||
    ViewFlushedEvent() ||
    ViewLinesChangedEvent() ||
    ViewLinesInsertedEvent() ||
    ViewLinesDeletedEvent() => true,
    _ => false,
  };

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> deltas) {
    for (final delta in deltas) {
      // A command can take the focus away.
      if (!_connection.attached) {
        return;
      }
      final (start, end, text) = switch (delta) {
        TextEditingDeltaInsertion(
          :final insertionOffset,
          :final textInserted,
        ) =>
          (insertionOffset, insertionOffset, textInserted),
        TextEditingDeltaDeletion(:final deletedRange) => (
          deletedRange.start,
          deletedRange.end,
          '',
        ),
        TextEditingDeltaReplacement(
          :final replacedRange,
          :final replacementText,
        ) =>
          (replacedRange.start, replacedRange.end, replacementText),
        _ => (0, 0, ''),
      };
      _context.apply(
        TextInputChange(
          oldText: delta.oldText,
          start: start,
          end: end,
          text: text,
          selectionStart: delta.selection.start,
          selectionEnd: delta.selection.end,
        ),
      );
    }
  }

  @override
  void connectionClosed() {
    if (_connection.attached) {
      _connection.connectionClosedReceived();
      _onClosed();
    }
  }

  /// The system does not need it: it gets the text with [_send].
  @override
  TextEditingValue? get currentTextEditingValue => null;

  @override
  AutofillScope? get currentAutofillScope => null;

  /// Enter comes as a text, and only then as an action.
  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  /// Only for a client without deltas.
  @override
  void updateEditingValue(TextEditingValue value) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}
}
