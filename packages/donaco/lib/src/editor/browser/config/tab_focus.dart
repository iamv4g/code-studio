import '../../../base/common/event.dart';
import '../../common/config/editor_options.dart';

/// What the Tab key does in all editors.
final TabFocus tabFocus = TabFocus._();

/// Whether the Tab key moves the focus instead of being handled by the editor.
/// [EditorOption.tabFocusMode] sets it for one editor only.
class TabFocus._() {
  final Emitter<bool> _onDidChange = Emitter();
  bool _isEnabled = false;

  /// Fires with the new [isEnabled].
  Event<bool> get onDidChange => _onDidChange.event;

  bool get isEnabled => _isEnabled;
  set isEnabled(bool value) {
    if (value == _isEnabled) {
      return;
    }
    _isEnabled = value;
    _onDidChange.fire(value);
  }
}
