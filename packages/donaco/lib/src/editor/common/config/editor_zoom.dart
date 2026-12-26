import '../../../base/common/event.dart';

/// How much larger the text of all editors is than their settings say.
final EditorZoom editorZoom = EditorZoom._();

/// The zoom of all editors. Each level makes the text a tenth larger, and one
/// below 0 smaller.
class EditorZoom._() {
  final Emitter<double> _onDidChange = Emitter();
  double _level = 0;

  /// Fires with the new [level].
  Event<double> get onDidChange => _onDidChange.event;

  /// From -5 to 20. A level beyond that becomes the nearest one.
  double get level => _level;
  set level(double value) {
    final level = value.clamp(-5, 20).toDouble();
    if (level == _level) {
      return;
    }
    _level = level;
    _onDidChange.fire(level);
  }

  /// What the sizes are multiplied by.
  double get factor => 1 + _level * 0.1;
}
