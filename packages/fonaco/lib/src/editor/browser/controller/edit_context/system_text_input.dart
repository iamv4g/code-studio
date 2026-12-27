import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../view.dart';

/// A key that was left to the system, and the command that it has.
typedef _LeftKey = ({KeyCode key, void Function() run});

/// The connection of an editor to the text input of the system, through which
/// come the letters, what an input method makes of them, and a text that is
/// dictated or chosen from a list.
class SystemTextInput(
  final ViewModel _viewModel,
  final ICommandDelegate _commands, {

  /// Shows the text, and so knows where the input method can put its list.
  required final EditorView? _view,
  required final int _viewId,

  /// Called when the system has closed the connection.
  required final void Function() _onClosed,
}) extends ViewEventHandler with TextInputClient, DeltaTextInputClient {
  late TextInputConnection _connection;
  late final EditContext _context = EditContext(
    _viewModel,
    _commands,
    send: _send,
    stopInputMethod: _reconnect,
    runLater: (callback) => Timer.run(() {
      if (_connection.attached) {
        callback();
      }
    }),
  );

  /// Whether the system will hear of a change when all of it is done.
  bool _willUpdate = false;
  bool _willTellPlace = false;
  bool _isDisposed = false;
  _LeftKey? _leftKey;

  this {
    _viewModel.addViewEventHandler(this);
    _connect();
  }

  /// Whether an input method composes a text, and so may want each key.
  bool get isComposing => _context.isComposing;

  void _connect() {
    _connection = TextInput.attach(
      this,
      TextInputConfiguration(
        viewId: _viewId,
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
    _tellPlace();
  }

  /// Not at once: Flutter hides the input only when there is no connection for a
  /// moment, and nothing else stops an input method on Linux.
  void _reconnect() {
    _connection.close();
    scheduleMicrotask(() {
      if (!_isDisposed) {
        _connect();
      }
    });
  }

  @override
  void dispose() {
    _isDisposed = true;
    _viewModel.removeViewEventHandler(this);
    if (isComposing) {
      // Who hears of the end may want to change a widget, while Flutter still
      // builds the frame in which this one goes.
      scheduleMicrotask(_context.reset);
    }
    _connection.close();
    super.dispose();
  }

  /// Tells the system the text around the cursor if it is another one.
  void update() {
    // The application can dispose of the text right after a change.
    if (_connection.attached && !_viewModel.isDisposed) {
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
    _tellPlaceLater();
    if (!_willUpdate && events.any(_changesText)) {
      // A program can make many changes one after the other.
      _willUpdate = true;
      scheduleMicrotask(() {
        _willUpdate = false;
        update();
      });
    }
  }

  // ---- The place for the list of the input method

  /// Tells it after the next picture, if there is one: nothing else moves it.
  void _tellPlaceLater() {
    if (!_willTellPlace && _view != null) {
      _willTellPlace = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _willTellPlace = false;
        _tellPlace();
      });
    }
  }

  /// Flutter sends only what is new. Without a connection, which it has not after
  /// [dispose] either, nothing is told.
  void _tellPlace() {
    if (!_connection.attached) {
      return;
    }
    final model = _viewModel.selection.position;
    final Position(:lineNumber, :column) = _viewModel.coordinatesConverter
        .convertModelPositionToViewPosition(model);
    // The list stands at the begin of what is composed, or of its last line.
    final start = switch (_context.compositionRange) {
      final range? =>
        _viewModel.coordinatesConverter.convertModelPositionToViewPosition(
          range.startPosition,
        ),
      null => null,
    };
    final startColumn = switch (start) {
      null => column,
      _ when start.lineNumber == lineNumber => start.column,
      _ => _viewModel.getLineMinColumn(lineNumber),
    };
    if (_view?.placeOf(Range(lineNumber, startColumn, lineNumber, column))
        case (:final size, :final transform, :final rect)?) {
      _connection
        ..setEditableSizeAndTransform(size, transform)
        ..setCaretRect(rect.topLeft & Size(0, rect.height))
        // The engine for Linux puts the list at the end of it.
        ..setComposingRect(
          operatingSystem == .linux
              ? rect.topLeft & Size(0, rect.height)
              : rect,
        );
    }
  }

  // ---- Keys

  /// Remembers a key that the system gets, and [run], which does what it does in
  /// the editor.
  ///
  /// An input method that does not want it can only tell so afterwards.
  void leaveKey(KeyCode key, void Function() run) =>
      _leftKey = (key: key, run: run);

  /// Forgets the last key: there is another one.
  void forgetKey() => _leftKey = null;

  void _runLeftKey() {
    final run = _leftKey?.run;
    _leftKey = null;
    run?.call();
  }

  /// macOS names a command of its own for a key that the input method did not
  /// want. The editor does what it does itself with this key.
  @override
  void performSelector(String selectorName) {
    if (selectorName != 'noop:') {
      _runLeftKey();
    }
  }

  static bool _moves(KeyCode key) => switch (key) {
    .leftArrow ||
    .rightArrow ||
    .upArrow ||
    .downArrow ||
    .pageUp ||
    .pageDown ||
    .home ||
    .end => true,
    _ => false,
  };

  // ---- What the system does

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
    final wasComposing = isComposing;
    final connection = _connection;
    for (final delta in deltas) {
      // A command can take the focus away, and the end of a composition makes a
      // new connection.
      if (!connection.attached) {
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
      final change = TextInputChange(
        oldText: delta.oldText,
        start: start,
        end: end,
        text: text,
        selectionStart: delta.selection.start,
        selectionEnd: delta.selection.end,
        composing: delta.composing.isValid
            ? OffsetRange(delta.composing.start, delta.composing.end)
            : null,
      );
      _context.apply(change);
    }
    // On Linux nobody tells of a key that the input method did not want. If a key
    // that moves the cursor has ended the composition, it was not for the list. If
    // the composition goes on, the input method has used it.
    if (operatingSystem == .linux && wasComposing) {
      if (_leftKey case (:final key, run: _)?
          when !isComposing && _moves(key)) {
        // The text can come after the end of the composition.
        Timer.run(() {
          if (isComposing) {
            // The key has begun the next one too.
            forgetKey();
          } else if (!_isDisposed) {
            _runLeftKey();
          }
        });
      } else {
        forgetKey();
      }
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
