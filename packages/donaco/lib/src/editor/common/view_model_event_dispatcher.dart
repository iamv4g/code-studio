import '../../base/common/event.dart';
import '../../base/common/lifecycle.dart';
import '../../base/common/scrollable.dart';
import 'core/selection.dart';
import 'cursor_events.dart';
import 'text_model_events.dart';
import 'view_event_handler.dart';
import 'view_events.dart';

/// Sends the events of the view model, those for the parts of the view and
/// those for everybody else.
///
/// What a change leads to is collected first, so that nobody hears of it before
/// it is complete. The parts of the view hear of it before the others.
class ViewModelEventDispatcher() extends Disposable {
  final _onEvent = Emitter<OutgoingViewModelEvent>();
  Event<OutgoingViewModelEvent> get onEvent => _onEvent.event;

  /// Another list after each change, because handlers can remove themselves while they
  /// hear of something.
  List<ViewEventHandler> _eventHandlers = const [];
  List<ViewEvent> _viewEventQueue = [];
  bool _isConsumingViewEventQueue = false;
  ViewModelEventsCollector? _collector;
  int _collectorCount = 0;
  bool _isHeld = false;
  final List<OutgoingViewModelEvent> _outgoingEvents = [];

  this {
    registerDisposable(_onEvent);
  }

  void emitOutgoingEvent(OutgoingViewModelEvent event) {
    _addOutgoingEvent(event);
    _emitOutgoingEvents();
  }

  void _addOutgoingEvent(OutgoingViewModelEvent event) {
    for (var i = 0; i < _outgoingEvents.length; i++) {
      if (_outgoingEvents[i].mergeWith(event) case final merged?) {
        _outgoingEvents[i] = merged;
        return;
      }
    }
    _outgoingEvents.add(event);
  }

  void _emitOutgoingEvents() {
    if (_collector != null || _isConsumingViewEventQueue) {
      return; // They wait for the view events.
    }
    while (_outgoingEvents.isNotEmpty) {
      // Most often there is one, and the last one is taken faster on the web.
      final event = _outgoingEvents.length == 1
          ? _outgoingEvents.removeLast()
          : _outgoingEvents.removeAt(0);
      if (!event.isNoOp) {
        _onEvent.fire(event);
      }
    }
  }

  void addViewEventHandler(ViewEventHandler eventHandler) {
    assert(
      !_eventHandlers.contains(eventHandler),
      'A part of the view would hear of each event twice.',
    );
    _eventHandlers = [..._eventHandlers, eventHandler];
  }

  void removeViewEventHandler(ViewEventHandler eventHandler) =>
      _eventHandlers = [..._eventHandlers]..remove(eventHandler);

  /// Collects the events of [change] and sends them after it, also if it
  /// throws. A change inside of another one is a part of that.
  T collectViewEvents<T>(
    T Function(ViewModelEventsCollector collector) change,
  ) {
    final collector = _collector ??= ViewModelEventsCollector();
    _collectorCount++;
    try {
      return change(collector);
    } finally {
      _endCollecting();
    }
  }

  void _endCollecting() {
    _collectorCount--;
    if (_collectorCount == 0) {
      final ViewModelEventsCollector(:outgoingEvents, :viewEvents) =
          _collector!;
      _collector = null;
      for (var i = 0; i < outgoingEvents.length; i++) {
        _addOutgoingEvent(outgoingEvents[i]);
      }
      if (viewEvents.isNotEmpty) {
        _emitViewEvents(viewEvents);
      }
    }
    _emitOutgoingEvents();
  }

  /// Collects all events from now on, until [release].
  void hold() {
    if (!_isHeld) {
      _isHeld = true;
      _collector ??= ViewModelEventsCollector();
      _collectorCount++;
    }
  }

  /// Sends what has waited since [hold], unless a change is still going on.
  void release() {
    if (_isHeld) {
      _isHeld = false;
      _endCollecting();
    }
  }

  void emitSingleViewEvent(ViewEvent event) =>
      collectViewEvents((collector) => collector.emitViewEvent(event));

  void _emitViewEvents(List<ViewEvent> events) {
    if (_viewEventQueue.isEmpty) {
      _viewEventQueue = events;
    } else {
      _viewEventQueue.addAll(events);
    }
    if (_isConsumingViewEventQueue) {
      return;
    }
    _isConsumingViewEventQueue = true;
    try {
      while (_viewEventQueue.isNotEmpty) {
        // Events might come in while sending these off.
        final events = _viewEventQueue;
        _viewEventQueue = [];
        final eventHandlers = _eventHandlers;
        for (var i = 0; i < eventHandlers.length; i++) {
          eventHandlers[i].handleEvents(events);
        }
      }
    } finally {
      _isConsumingViewEventQueue = false;
    }
  }
}

/// Takes the events of one change, to send them when it is complete.
class ViewModelEventsCollector() {
  final List<ViewEvent> viewEvents = [];
  final List<OutgoingViewModelEvent> outgoingEvents = [];

  void emitViewEvent(ViewEvent event) => viewEvents.add(event);

  void emitOutgoingEvent(OutgoingViewModelEvent event) =>
      outgoingEvents.add(event);
}

/// Something that the editor tells others.
sealed class const OutgoingViewModelEvent() {
  /// Whether nothing has changed in the end.
  bool get isNoOp => false;

  /// This event and [later] in one, if both have waited to be sent. Null if they
  /// are sent one after the other.
  OutgoingViewModelEvent? mergeWith(OutgoingViewModelEvent later) => null;
}

/// The text is wider, narrower, higher or lower than before.
class const ContentSizeChangedEvent({
  required final int _oldContentWidth,
  required final int _oldContentHeight,
  required final int contentWidth,
  required final int contentHeight,
}) extends OutgoingViewModelEvent {
  bool get contentWidthChanged => contentWidth != _oldContentWidth;
  bool get contentHeightChanged => contentHeight != _oldContentHeight;

  @override
  bool get isNoOp => !contentWidthChanged && !contentHeightChanged;

  @override
  ContentSizeChangedEvent? mergeWith(OutgoingViewModelEvent later) =>
      later is! ContentSizeChangedEvent
      ? null
      : ContentSizeChangedEvent(
          oldContentWidth: _oldContentWidth,
          oldContentHeight: _oldContentHeight,
          contentWidth: later.contentWidth,
          contentHeight: later.contentHeight,
        );
}

/// The text got or lost the focus.
class const FocusChangedEvent({
  required final bool oldHasFocus,
  required final bool hasFocus,
}) extends OutgoingViewModelEvent {
  @override
  bool get isNoOp => oldHasFocus == hasFocus;

  @override
  FocusChangedEvent? mergeWith(OutgoingViewModelEvent later) =>
      later is! FocusChangedEvent
      ? null
      : FocusChangedEvent(oldHasFocus: oldHasFocus, hasFocus: later.hasFocus);
}

/// The editor with its widgets got or lost the focus.
class const WidgetFocusChangedEvent({
  required final bool oldHasFocus,
  required final bool hasFocus,
}) extends OutgoingViewModelEvent {
  @override
  bool get isNoOp => oldHasFocus == hasFocus;

  @override
  WidgetFocusChangedEvent? mergeWith(OutgoingViewModelEvent later) =>
      later is! WidgetFocusChangedEvent
      ? null
      : WidgetFocusChangedEvent(
          oldHasFocus: oldHasFocus,
          hasFocus: later.hasFocus,
        );
}

/// The place that is shown, or the size of what can be scrolled, has changed.
class const ScrollChangedEvent({
  required final ScrollState oldState,
  required final ScrollState state,
}) extends OutgoingViewModelEvent {
  bool get scrollWidthChanged => state.scrollWidth != oldState.scrollWidth;
  bool get scrollLeftChanged => state.scrollLeft != oldState.scrollLeft;
  bool get scrollHeightChanged => state.scrollHeight != oldState.scrollHeight;
  bool get scrollTopChanged => state.scrollTop != oldState.scrollTop;

  @override
  bool get isNoOp =>
      !scrollWidthChanged &&
      !scrollLeftChanged &&
      !scrollHeightChanged &&
      !scrollTopChanged;

  @override
  ScrollChangedEvent? mergeWith(OutgoingViewModelEvent later) =>
      later is! ScrollChangedEvent
      ? null
      : ScrollChangedEvent(oldState: oldState, state: later.state);
}

/// Something is shown between two lines, or no longer.
class const OutgoingViewZonesChangedEvent() extends OutgoingViewModelEvent {
  @override
  OutgoingViewZonesChangedEvent? mergeWith(OutgoingViewModelEvent later) =>
      later is OutgoingViewZonesChangedEvent ? this : null;
}

/// Lines were folded or unfolded.
class const HiddenAreasChangedEvent() extends OutgoingViewModelEvent {
  @override
  HiddenAreasChangedEvent? mergeWith(OutgoingViewModelEvent later) =>
      later is HiddenAreasChangedEvent ? this : null;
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
}) extends OutgoingViewModelEvent {
  @override
  bool get isNoOp =>
      oldModelVersionId == modelVersionId &&
      oldSelections != null &&
      _areEqual(oldSelections!, selections);

  static bool _areEqual(List<Selection> a, List<Selection> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  CursorStateChangedEvent? mergeWith(OutgoingViewModelEvent later) =>
      later is! CursorStateChangedEvent
      ? null
      : CursorStateChangedEvent(
          oldSelections: oldSelections,
          selections: later.selections,
          oldModelVersionId: oldModelVersionId,
          modelVersionId: later.modelVersionId,
          source: later.source,
          reason: later.reason,
          reachedMaxCursorCount:
              reachedMaxCursorCount || later.reachedMaxCursorCount,
        );
}

/// Somebody wanted to change the text of an editor that is read-only.
class const ReadOnlyEditAttemptEvent() extends OutgoingViewModelEvent {
  @override
  ReadOnlyEditAttemptEvent? mergeWith(OutgoingViewModelEvent later) =>
      later is ReadOnlyEditAttemptEvent ? this : null;
}

// What the text model tells. None of these is merged.

class const OutgoingModelDecorationsChangedEvent(
  final ModelDecorationsChangedEvent event,
) extends OutgoingViewModelEvent;

class const OutgoingModelLanguageChangedEvent(
  final ModelLanguageChangedEvent event,
) extends OutgoingViewModelEvent;

class const OutgoingModelLanguageConfigurationChangedEvent(
  final ModelLanguageConfigurationChangedEvent event,
) extends OutgoingViewModelEvent;

class const OutgoingModelContentChangedEvent(
  final ModelContentChangedEvent event,
) extends OutgoingViewModelEvent;

class const OutgoingModelOptionsChangedEvent(
  final ModelOptionsChangedEvent event,
) extends OutgoingViewModelEvent;

class const OutgoingModelTokensChangedEvent(final ModelTokensChangedEvent event)
    extends OutgoingViewModelEvent;

class const OutgoingModelLineHeightChangedEvent(
  final ModelLineHeightChangedEvent event,
) extends OutgoingViewModelEvent;

class const OutgoingModelFontChangedEvent(final ModelFontChangedEvent event)
    extends OutgoingViewModelEvent;
