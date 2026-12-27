import '../../../base/browser/ui/scrollbar/mouse_wheel.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/platform.dart';
import '../../common/config/editor_zoom.dart';
import '../../common/view_model/view_context.dart';

/// Turns that are at most so many milliseconds apart belong to one gesture.
const _kGesturePause = 50;

/// How many notches of a trackpad zoom by one level.
const _kNotchesPerLevel = 5;

/// The keys that are held while the wheel turns. A pinch counts as one with Ctrl.
typedef WheelKeys = ({bool alt, bool ctrl, bool meta, bool shift});

/// Makes the text of all editors larger and smaller with the wheel or a trackpad,
/// for a user who has switched on `mouseWheelZoom`.
///
/// It says what a movement does, so that the view keeps it from what is around the
/// editor. Several movements of a trackpad before a frame change
/// the text once.
class WheelZoom(
  final ViewContext _context, {
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start.
  required final int Function() _now,
}) {
  final MouseWheelClassifier _classifier = MouseWheelClassifier();

  /// What the next frame zooms to.
  double? _next;
  IDisposable? _animationFrame;

  int? _lastTurn;

  /// Where the zoom stood when the gesture began, and how far it has gone since. It
  /// is null if the gesture does not zoom.
  ({double startLevel, double notches})? _gesture;
  late double _scale;

  void dispose() => stop();

  /// Ends the gesture: what the fingers still do has no effect.
  void stop() {
    _gesture = null;
    _next = null;
    _animationFrame?.dispose();
    _animationFrame = null;
  }

  bool get _isOn => _context.configuration.options.get(.mouseWheelZoom);

  double get _level => _next ?? editorZoom.level;

  static bool _areForZoom(WheelKeys keys) =>
      !keys.shift &&
      !keys.alt &&
      (operatingSystem == .macintosh
          ? keys.meta || keys.ctrl
          : keys.ctrl && !keys.meta);

  /// A turn of the wheel by so many notches, to the right and up. Returns what it
  /// does, or null if it does not zoom.
  void Function()? turnWheel(double x, double y, WheelKeys keys) {
    if (!_isOn) {
      return null;
    }
    _classifier.accept(x, y);
    if (_classifier.isPhysicalMouseWheel) {
      return y != 0 && _areForZoom(keys)
          ? () {
              _zoomNow();
              editorZoom.level += y.sign;
            }
          : null;
    }
    // A trackpad that says it is a wheel does not tell where a gesture begins.
    final now = _now();
    if (now - (_lastTurn ?? double.negativeInfinity) > _kGesturePause) {
      begin(keys);
    }
    _lastTurn = now;
    final level = _levelAfter(y);
    return level == null ? null : () => _zoomSoon(level);
  }

  /// Two fingers begin to move on a trackpad. The [keys] of this moment say
  /// whether the whole gesture zooms, which is returned.
  bool begin(WheelKeys keys) {
    final zooms = _isOn && _areForZoom(keys);
    _scale = 1;
    _gesture = zooms ? (startLevel: _level, notches: 0) : null;
    return zooms;
  }

  /// Where the gesture zooms to after so many more notches, or null if it does not.
  double? _levelAfter(double more) {
    if (_gesture case (:final startLevel, :final notches)?) {
      final sum = notches + more;
      _gesture = (startLevel: startLevel, notches: sum);
      return startLevel + sum / _kNotchesPerLevel;
    }
    return null;
  }

  /// The two fingers have moved up by so many notches.
  void moveBy(double notches) {
    if (_levelAfter(notches) case final level?) {
      _zoomSoon(level);
    }
  }

  /// The two fingers are now [scale] times as far apart as at the start. Each
  /// movement zooms by one level, however far it goes.
  void pinchTo(double scale) {
    if (_gesture != null && scale != _scale) {
      _zoomSoon(_level + (scale - _scale).sign);
      _scale = scale;
    }
  }

  void _zoomSoon(double level) {
    if (_isOn) {
      _next = level;
      _animationFrame ??= _scheduleAtNextAnimationFrame(_zoomNow);
    }
  }

  void _zoomNow() {
    _animationFrame?.dispose();
    _animationFrame = null;
    if (_next case final next?) {
      _next = null;
      editorZoom.level = next;
    }
  }
}
