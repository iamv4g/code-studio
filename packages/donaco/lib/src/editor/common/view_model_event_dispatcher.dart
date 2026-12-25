import 'core/selection.dart';
import 'cursor_events.dart';
import 'view_events.dart';

/// Takes the events of one change, to send them when it is complete.
class ViewModelEventsCollector() {
  final List<ViewEvent> viewEvents = [];
  final List<OutgoingViewModelEvent> outgoingEvents = [];

  void emitViewEvent(ViewEvent event) => viewEvents.add(event);

  void emitOutgoingEvent(OutgoingViewModelEvent event) =>
      outgoingEvents.add(event);
}

/// Something that the editor tells others.
///
/// Only what the edits and moves of the cursors lead to, and the size of the
/// content. The rest comes with the view model.
sealed class const OutgoingViewModelEvent();

/// The text is wider, narrower, higher or lower than before.
class const ContentSizeChangedEvent({
  required final int _oldContentWidth,
  required final int _oldContentHeight,
  required final int contentWidth,
  required final int contentHeight,
}) extends OutgoingViewModelEvent {
  bool get contentWidthChanged => contentWidth != _oldContentWidth;
  bool get contentHeightChanged => contentHeight != _oldContentHeight;
}

class const CursorStateChangedEvent({
  /// Null if the text was replaced as a whole.
  required final List<Selection>? oldSelections,

  /// The selections, that of the primary cursor first.
  required final List<Selection> selections,

  /// The version of the text that [oldSelections] refer to.
  required final int oldModelVersionId,
  required final int modelVersionId,

  /// Source of the call that caused the event.
  required final String source,
  required final CursorChangeReason reason,

  /// Whether there would be more cursors than the option `multiCursorLimit`
  /// allows.
  required final bool reachedMaxCursorCount,
}) extends OutgoingViewModelEvent;

/// Somebody wanted to change the text of an editor that is read-only.
class const ReadOnlyEditAttemptEvent() extends OutgoingViewModelEvent;
