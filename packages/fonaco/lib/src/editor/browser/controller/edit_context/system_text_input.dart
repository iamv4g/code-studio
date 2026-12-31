import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../../platform/immediate_frames.dart';
import '../../../../platform/keep_field_focus.dart';
import '../../../../platform/listen_to_input_native.dart'
    if (dart.library.js_interop) '../../../../platform/listen_to_input_web.dart';
import '../../../../platform/page.dart';
import '../../view.dart';
import 'screen_reader_page_size.dart';

/// A key that was left to the system, and the command that it has.
typedef _LeftKey = ({
  PhysicalKeyboardKey place,
  bool isNotForList,
  void Function() run,
});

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

  /// Hears of what is typed and composed in a browser, or null elsewhere.
  @visibleForTesting
  final IDisposable Function({
        required void Function({required bool isCancelled}) onInput,
        required void Function(String text) onUpdate,
        required void Function() onEnd,
      })?
      _listenToInput =
      kListenToInput,

  /// The page of a browser, or null elsewhere.
  @visibleForTesting final IPage? _page = kPage,
}) extends ViewEventHandler with TextInputClient, DeltaTextInputClient {
  /// How many connections with a whole text there were.
  static int _wholeTextCount = 0;

  late TextInputConnection _connection;

  /// Finds the changes in the whole text, or null where the system names them.
  ///
  /// The changes that Flutter's engine (3.50.3) names in a browser lose text in some
  /// compositions, and with the semantics on it does not even hear what is typed. The
  /// whole text is right with both.
  late final WholeTextInput? _wholeText;
  late final IDisposable? _listener;

  /// Keeps the focus with the field of [_connection] in a browser.
  IDisposable? _focusKeeper;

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
    linesPerPage: () => screenReaderPageSizeOf(_viewModel.options),
    isInBrowser: _listenToInput != null,
  );

  /// Whether the system will hear of a change when all of it is done.
  bool _willUpdate = false;
  bool _willTellPlace = false;
  bool _isDisposed = false;
  final _immediateFrames = ImmediateFrames.addText();
  _LeftKey? _leftKey;

  /// A key whose command the editor has run without being asked again.
  PhysicalKeyboardKey? _ownKey;

  this {
    _viewModel.addViewEventHandler(this);
    if (_listenToInput case final listen?) {
      final wholeText = _wholeText = WholeTextInput();
      _listener = listen(
        onInput: ({required isCancelled}) {
          if (!isCancelled) {
            wholeText.startInput();
          }
        },
        onUpdate: wholeText.compose,
        onEnd: () {
          if (wholeText.endComposition() case final change?) {
            _apply([change]);
          }
        },
      );
    } else {
      _wholeText = null;
      _listener = null;
    }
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
        enableDeltaModel: _wholeText == null,
        // Nothing may change a text that is code.
        autocorrect: false,
        enableSuggestions: false,
        smartDashesType: .disabled,
        smartQuotesType: .disabled,
      ),
    );
    _context.update();
    _connection.show();
    final connection = _connection;
    if (_page case final page?) {
      _focusKeeper?.dispose();
      _focusKeeper = keepFieldFocus(page, isWanted: () => connection.attached);
    }
    if (_wholeText != null) {
      // With the semantics on the page gives the field to the new connection only
      // when it changes. The engine takes the focus from the field of the
      // connection before in a timer, and that ends the new one too if it has the
      // field already.
      Timer.run(() {
        if (connection.attached) {
          _view?.screenReaderContent.inputId = ++_wholeTextCount;
        }
      });
    }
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
    // Who hears of the end of a composition may want to change a widget, while
    // Flutter still builds the frame in which this one goes. And typing can have
    // taken the focus away, which is not over yet.
    scheduleMicrotask(_context.reset);
    _listener?.dispose();
    _focusKeeper?.dispose();
    _immediateFrames.dispose();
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

  void _send(TextInputState state) {
    if (!_connection.attached) {
      return; // Typing has taken the focus away.
    }
    _wholeText?.replace(state);
    final (:text, :selectionStart, :selectionEnd) = state;
    // An input method that changes the word before the cursor would take the
    // selected text for that word. The engine for Linux has the cursor at the
    // second offset, and there is nothing else that it says about the direction.
    final isBackward = operatingSystem == .linux;
    _connection.setEditingState(
      TextEditingValue(
        text: text,
        selection: TextSelection(
          baseOffset: isBackward ? selectionEnd : selectionStart,
          extentOffset: isBackward ? selectionStart : selectionEnd,
        ),
      ),
    );
  }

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
  /// [dispose] either, nothing is told. The application can dispose of the text
  /// before the picture is there.
  void _tellPlace() {
    if (!_connection.attached || _viewModel.isDisposed) {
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

  /// Remembers the key of [event], which the system gets, and [run], which does
  /// what [key] does in the editor. A key that [isForClipboard] counts as one
  /// that no list of an input method takes, as nobody chooses with such keys.
  ///
  /// An input method that does not want it can only tell so afterwards.
  void leaveKey(
    KeyEvent event,
    KeyCode key,
    void Function() run, {
    required bool isForClipboard,
  }) => _leftKey = (
    place: event.physicalKey,
    isNotForList: isForClipboard || _moves(key),
    run: run,
  );

  /// Forgets the last key: there is another one.
  void forgetKey() => _leftKey = null;

  /// Whether [event] is only a key again whose command the editor has run already.
  /// To be asked once for each event.
  ///
  /// Of the modules for Linux some send a key a second time that the input method
  /// did not want, and others never do. So the editor does not wait for it. A key
  /// that is held down looks the same, and is lost once. Other keys can come
  /// between. If it was let go meanwhile, it is a new one.
  bool isOwnKeyAgain(KeyEvent event) {
    if (event.physicalKey != _ownKey) {
      return false;
    }
    _ownKey = null;
    return event is KeyRepeatEvent;
  }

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
    // A screen reader has come or gone.
    ViewConfigurationChangedEvent() =>
      event.hasChanged(.accessibilitySupport) ||
          event.hasChanged(.accessibilityPageSize),
    _ => false,
  };

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> deltas) =>
      _apply([for (final delta in deltas) _changeOf(delta)]);

  /// In a browser.
  @override
  void updateEditingValue(TextEditingValue value) {
    if (_wholeText case final wholeText?) {
      final TextEditingValue(:text, :selection) = value;
      _apply([
        wholeText.changeTo((
          text: text,
          selectionStart: selection.start,
          selectionEnd: selection.end,
        )),
      ]);
    }
  }

  static TextInputChange _changeOf(TextEditingDelta delta) {
    final (start, end, text) = switch (delta) {
      TextEditingDeltaInsertion(:final insertionOffset, :final textInserted) =>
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
    return TextInputChange(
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
  }

  void _apply(List<TextInputChange> changes) {
    final wasComposing = isComposing;
    if (_viewModel.isDisposed &&
        (wasComposing ||
            changes.any((it) => !(it.composing?.isEmpty ?? true)))) {
      // The editor has another text already, and the next frame ends this
      // connection. What was composed was for the old one, and what begins now
      // would have no end.
      return;
    }
    final connection = _connection;
    for (final change in changes) {
      // A command can take the focus away, and the end of a composition makes a
      // new connection.
      if (!connection.attached) {
        return;
      }
      _context.apply(change);
    }
    // What an input method composes comes with the next frame, as its list does.
    if (!wasComposing &&
        !isComposing &&
        changes.any((it) => it.text.isNotEmpty)) {
      ImmediateFrames.ask();
    }
    // On Linux it can be that nobody tells of a key that the input method did not
    // want. If one that is not for its list has ended the composition, it was not
    // wanted. If the composition goes on, the input method has used it.
    if (operatingSystem == .linux && wasComposing) {
      if (_leftKey case (place: _, isNotForList: true, run: _)?
          when !isComposing) {
        // The text can come after the end of the composition.
        Timer.run(() {
          if (isComposing) {
            // The key has begun the next one too.
            forgetKey();
          } else if (!_isDisposed) {
            _ownKey = _leftKey?.place;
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

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}
}
