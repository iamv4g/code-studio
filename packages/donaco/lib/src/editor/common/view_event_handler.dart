import '../../base/common/lifecycle.dart';
import 'view_events.dart';

/// A part of the view, which hears what changes and is drawn when that concerns
/// it.
class ViewEventHandler() extends Disposable {
  bool _shouldRender = true;

  /// Whether this part has to be drawn before the next picture.
  bool get shouldRender => _shouldRender;

  void forceShouldRender() => _shouldRender = true;

  void onDidRender() => _shouldRender = false;

  /// Returns whether this part has to be drawn because of [event].
  ///
  /// A part switches over the events that concern it, and returns false for all
  /// others.
  bool handleEvent(ViewEvent event) => false;

  /// Hands over [events] one after the other, also when one has already said that
  /// this part has to be drawn.
  void handleEvents(List<ViewEvent> events) {
    var shouldRender = false;
    for (final event in events) {
      if (handleEvent(event)) {
        shouldRender = true;
      }
    }
    if (shouldRender) {
      _shouldRender = true;
    }
  }
}
