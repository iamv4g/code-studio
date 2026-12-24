import '../../base/common/event.dart';

/// Whether typed text moves the text behind the cursor or replaces it.
enum InputMode { insert, overtype }

/// Keeps the [InputMode] and tells when it changes.
class InputModeController {
  InputMode _mode = .insert;
  final _onDidChange = Emitter<InputMode>();

  Event<InputMode> get onDidChange => _onDidChange.event;

  InputMode get mode => _mode;

  set mode(InputMode mode) {
    _mode = mode;
    _onDidChange.fire(mode);
  }
}

/// Controls the type mode, whether insert or overtype
final globalInputMode = InputModeController();
