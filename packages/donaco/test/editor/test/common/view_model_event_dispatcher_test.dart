// Upstream has no tests for this file.
import 'package:donaco/src/base/common/scrollable.dart';
import 'package:donaco/src/editor/common/core/selection.dart';
import 'package:donaco/src/editor/common/cursor_events.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';
import 'package:test/test.dart';

class _Handler([final void Function()? _then]) extends ViewEventHandler {
  final List<List<ViewEvent>> heard = [];

  @override
  void handleEvents(List<ViewEvent> events) {
    heard.add(events);
    _then?.call();
  }
}

const _kStart = ViewCompositionStartEvent();
const _kEnd = ViewCompositionEndEvent();
const _kZonesOfView = ViewZonesChangedEvent();
const _kZones = OutgoingViewZonesChangedEvent();
const _kHidden = HiddenAreasChangedEvent();

ScrollState _scrollState({
  double scrollWidth = 10,
  double scrollLeft = 0,
  double scrollHeight = 10,
  double scrollTop = 0,
}) => ScrollState(
  forceIntegerValues: false,
  scrollWidth: scrollWidth,
  scrollLeft: scrollLeft,
  scrollHeight: scrollHeight,
  scrollTop: scrollTop,
);

CursorStateChangedEvent _cursor(
  List<Selection>? from,
  List<Selection> to, {
  int oldModelVersionId = 1,
  int modelVersionId = 1,
  String source = 'keyboard',
  CursorChangeReason reason = .notSet,
  bool reachedMaxCursorCount = false,
}) => CursorStateChangedEvent(
  oldSelections: from,
  selections: to,
  oldModelVersionId: oldModelVersionId,
  modelVersionId: modelVersionId,
  source: source,
  reason: reason,
  reachedMaxCursorCount: reachedMaxCursorCount,
);

void main() {
  late ViewModelEventDispatcher dispatcher;
  late List<OutgoingViewModelEvent> sent;
  setUp(() {
    dispatcher = ViewModelEventDispatcher();
    sent = [];
    dispatcher.onEvent.listen(sent.add);
  });
  tearDown(() => dispatcher.dispose());

  group('the parts of the view', () {
    test('hear of all events of a change at once, when it is complete', () {
      final handler = _Handler();
      dispatcher.addViewEventHandler(handler);
      final result = dispatcher.collectViewEvents((outer) {
        outer.emitViewEvent(_kStart);
        dispatcher
          ..collectViewEvents((inner) => inner.emitViewEvent(_kEnd))
          ..emitSingleViewEvent(_kStart);
        expect(handler.heard, isEmpty);
        return 7;
      });
      expect(result, 7);
      expect(handler.heard, [
        [_kStart, _kEnd, _kStart],
      ]);
      handler.dispose();
    });

    test('hear nothing of a change without events', () {
      final handler = _Handler();
      dispatcher
        ..addViewEventHandler(handler)
        ..collectViewEvents((_) {});
      expect(handler.heard, isEmpty);
      handler.dispose();
    });

    test('hear of a change that throws', () {
      final handler = _Handler();
      dispatcher.addViewEventHandler(handler);
      expect(
        () => dispatcher.collectViewEvents((collector) {
          collector
            ..emitViewEvent(_kStart)
            ..emitOutgoingEvent(_kZones);
          throw StateError('of the test');
        }),
        throwsStateError,
      );
      expect(handler.heard, hasLength(1));
      expect(sent, [_kZones]);
      dispatcher.emitSingleViewEvent(_kEnd);
      expect(handler.heard.last, [_kEnd]);
      handler.dispose();
    });

    test('all hear of one change before the next', () {
      final order = <String>[];
      var isFirst = true;
      final a = _Handler(() {
        order.add('a');
        if (isFirst) {
          isFirst = false;
          dispatcher.emitSingleViewEvent(_kEnd);
          order.add('a goes on');
        }
      });
      final b = _Handler(() => order.add('b'));
      dispatcher
        ..addViewEventHandler(a)
        ..addViewEventHandler(b)
        ..emitSingleViewEvent(_kStart);
      expect(order, ['a', 'a goes on', 'b', 'a', 'b']);
      a.dispose();
      b.dispose();
    });

    test('can leave while they hear of a change', () {
      late final _Handler a;
      a = _Handler(() => dispatcher.removeViewEventHandler(a));
      final b = _Handler();
      dispatcher
        ..addViewEventHandler(a)
        ..addViewEventHandler(b)
        ..emitSingleViewEvent(_kStart)
        ..emitSingleViewEvent(_kEnd);
      expect(a.heard, hasLength(1));
      expect(b.heard, hasLength(2));
      a.dispose();
      b.dispose();
    });

    test('are not added twice', () {
      final handler = _Handler();
      dispatcher.addViewEventHandler(handler);
      expect(
        () => dispatcher.addViewEventHandler(handler),
        throwsA(isA<AssertionError>()),
      );
      handler.dispose();
    });

    test('an error of one lets the rest of the change wait for the next', () {
      var throws = true;
      final handler = _Handler(() {
        if (throws) {
          throws = false;
          dispatcher.emitSingleViewEvent(_kZonesOfView);
          throw StateError('of the test');
        }
      });
      dispatcher.addViewEventHandler(handler);
      expect(
        () => dispatcher.collectViewEvents(
          (collector) => collector
            ..emitViewEvent(_kStart)
            ..emitOutgoingEvent(_kZones),
        ),
        throwsStateError,
      );
      expect(sent, isEmpty);
      dispatcher.emitSingleViewEvent(_kEnd);
      expect(handler.heard, [
        [_kStart],
        [_kZonesOfView, _kEnd],
      ]);
      expect(sent, [_kZones]);
      handler.dispose();
    });
  });

  test('nobody hears of anything after dispose', () {
    final unused = ViewModelEventDispatcher()..dispose();
    unused.onEvent.listen(sent.add);
    unused.emitOutgoingEvent(_kZones);
    expect(sent, isEmpty);
  });

  group('the others', () {
    test('hear of a change after the parts of the view', () {
      final order = <Object>[];
      final handler = _Handler(() {
        dispatcher.emitOutgoingEvent(_kHidden);
        order.add('view');
      });
      dispatcher.onEvent.listen(order.add);
      dispatcher
        ..addViewEventHandler(handler)
        ..collectViewEvents((collector) {
          dispatcher.emitOutgoingEvent(_kZones);
          collector.emitViewEvent(_kStart);
          expect(order, isEmpty);
        });
      expect(order, ['view', _kZones, _kHidden]);
      handler.dispose();
    });

    test('hear of nothing that did not change in the end', () {
      dispatcher.collectViewEvents((collector) {
        collector
          ..emitOutgoingEvent(
            const FocusChangedEvent(oldHasFocus: false, hasFocus: true),
          )
          ..emitOutgoingEvent(
            const FocusChangedEvent(oldHasFocus: true, hasFocus: false),
          )
          ..emitOutgoingEvent(_kZones);
      });
      expect(sent, [_kZones]);
    });

    test('hear of two events in a row if nothing holds the first back', () {
      dispatcher
        ..emitOutgoingEvent(_kZones)
        ..emitOutgoingEvent(_kZones);
      expect(sent, hasLength(2));
    });
  });

  /// What becomes of [events] when all of them wait.
  List<OutgoingViewModelEvent> merge(List<OutgoingViewModelEvent> events) {
    dispatcher.collectViewEvents(
      (collector) => events.forEach(collector.emitOutgoingEvent),
    );
    return sent;
  }

  group('events in one', () {
    test('the size of the content', () {
      final event =
          merge(const [
                ContentSizeChangedEvent(
                  oldContentWidth: 1,
                  oldContentHeight: 2,
                  contentWidth: 3,
                  contentHeight: 4,
                ),
                _kHidden,
                ContentSizeChangedEvent(
                  oldContentWidth: 3,
                  oldContentHeight: 4,
                  contentWidth: 3,
                  contentHeight: 2,
                ),
              ]).first
              as ContentSizeChangedEvent;
      expect(sent.last, _kHidden);
      expect(sent, hasLength(2));
      expect((event.contentWidth, event.contentHeight), (3, 2));
      expect(event.contentWidthChanged, isTrue);
      expect(event.contentHeightChanged, isFalse);
    });

    test('a width or a height alone is a change', () {
      ContentSizeChangedEvent size(int width, int height) =>
          ContentSizeChangedEvent(
            oldContentWidth: 1,
            oldContentHeight: 1,
            contentWidth: width,
            contentHeight: height,
          );
      expect(size(1, 1).isNoOp, isTrue);
      expect(size(2, 1).isNoOp, isFalse);
      expect(size(1, 2).isNoOp, isFalse);
    });

    // Upstream makes an event of the focus of the text of two.
    test('the focus of the widgets stays that', () {
      WidgetFocusChangedEvent widgetFocus(bool from, bool to) =>
          WidgetFocusChangedEvent(oldHasFocus: from, hasFocus: to);
      for (final (first, second) in [
        (widgetFocus(false, false), widgetFocus(false, true)),
        (widgetFocus(false, true), widgetFocus(true, true)),
      ]) {
        sent.clear();
        final event = merge([first, second]).single as WidgetFocusChangedEvent;
        expect((event.oldHasFocus, event.hasFocus), (false, true));
      }
      expect(
        const WidgetFocusChangedEvent(oldHasFocus: true, hasFocus: true).isNoOp,
        isTrue,
      );
    });

    test('the focus of the text and that of the widgets are two', () {
      merge(const [
        FocusChangedEvent(oldHasFocus: false, hasFocus: true),
        WidgetFocusChangedEvent(oldHasFocus: false, hasFocus: true),
      ]);
      expect(sent, [isA<FocusChangedEvent>(), isA<WidgetFocusChangedEvent>()]);
    });

    test('scrolling', () {
      final event =
          merge([
                ScrollChangedEvent(
                  oldState: _scrollState(),
                  state: _scrollState(scrollTop: 3, scrollLeft: 1),
                ),
                ScrollChangedEvent(
                  oldState: _scrollState(scrollTop: 3, scrollLeft: 1),
                  state: _scrollState(scrollTop: 5),
                ),
              ]).single
              as ScrollChangedEvent;
      expect(event.state.scrollTop, 5);
      expect(event.scrollTopChanged, isTrue);
      expect(event.scrollLeftChanged, isFalse);
      expect(event.scrollWidthChanged, isFalse);
      expect(event.scrollHeightChanged, isFalse);
    });

    test('each part of a scroll alone is a change', () {
      bool isNoOp(ScrollState state) =>
          ScrollChangedEvent(oldState: _scrollState(), state: state).isNoOp;
      expect(isNoOp(_scrollState()), isTrue);
      expect(isNoOp(_scrollState(scrollWidth: 11)), isFalse);
      expect(isNoOp(_scrollState(scrollLeft: 1)), isFalse);
      expect(isNoOp(_scrollState(scrollHeight: 11)), isFalse);
      expect(isNoOp(_scrollState(scrollTop: 1)), isFalse);
    });

    test('events that only say that something happened', () {
      merge(const [
        _kZones,
        _kHidden,
        ReadOnlyEditAttemptEvent(),
        ReadOnlyEditAttemptEvent(),
        _kHidden,
        _kZones,
      ]);
      expect(sent, const [_kZones, _kHidden, ReadOnlyEditAttemptEvent()]);
    });

    test('the cursors', () {
      const a = [Selection(1, 1, 1, 1)];
      const b = [Selection(1, 2, 1, 2)];
      const c = [Selection(1, 3, 1, 3)];
      final event =
          merge([
                _cursor(a, b, modelVersionId: 2),
                _cursor(
                  b,
                  c,
                  oldModelVersionId: 2,
                  modelVersionId: 3,
                  source: 'mouse',
                  reason: .explicit,
                ),
              ]).single
              as CursorStateChangedEvent;
      expect((event.oldSelections, event.selections), (a, c));
      expect((event.oldModelVersionId, event.modelVersionId), (1, 3));
      expect(
        (event.source, event.reason),
        ('mouse', CursorChangeReason.explicit),
      );
      expect(event.reachedMaxCursorCount, isFalse);
    });

    test('one of the changes had too many cursors', () {
      const a = [Selection(1, 1, 1, 1)];
      const b = [Selection(1, 2, 1, 2)];
      for (final (first, second) in [(true, false), (false, true)]) {
        sent.clear();
        final event = merge([
          _cursor(a, b, reachedMaxCursorCount: first),
          _cursor(b, const [
            Selection(1, 3, 1, 3),
          ], reachedMaxCursorCount: second),
        ]).single;
        expect(
          (event as CursorStateChangedEvent).reachedMaxCursorCount,
          isTrue,
        );
      }
    });

    test('what the text model tells stays as it is', () {
      final events = <OutgoingViewModelEvent>[
        const OutgoingModelDecorationsChangedEvent(
          ModelDecorationsChangedEvent(
            affectsMinimap: false,
            affectsOverviewRuler: false,
            affectsGlyphMargin: false,
            affectsLineNumber: false,
          ),
        ),
        const OutgoingModelLanguageChangedEvent(
          ModelLanguageChangedEvent(
            oldLanguage: 'a',
            newLanguage: 'b',
            source: 'c',
          ),
        ),
        const OutgoingModelLanguageConfigurationChangedEvent(
          ModelLanguageConfigurationChangedEvent(),
        ),
        const OutgoingModelContentChangedEvent(
          ModelContentChangedEvent(
            changes: [],
            eol: '\n',
            versionId: 1,
            isUndoing: false,
            isRedoing: false,
            isFlush: false,
            isEolChange: false,
            detailedReasons: [],
            detailedReasonsChangeLengths: [],
          ),
        ),
        const OutgoingModelOptionsChangedEvent(
          ModelOptionsChangedEvent(
            tabSize: false,
            indentSize: false,
            insertSpaces: false,
            trimAutoWhitespace: false,
          ),
        ),
        const OutgoingModelTokensChangedEvent(
          ModelTokensChangedEvent(semanticTokensApplied: false, ranges: []),
        ),
        const OutgoingModelLineHeightChangedEvent(
          ModelLineHeightChangedEvent([]),
        ),
        const OutgoingModelFontChangedEvent(ModelFontChangedEvent([])),
      ];
      merge([...events, ...events]);
      expect(sent, [...events, ...events]);
    });

    test('cursors at the same places in the same text have not changed', () {
      const a = [Selection(1, 1, 1, 1)];
      expect(_cursor(a, const [Selection(1, 1, 1, 1)]).isNoOp, isTrue);
      expect(_cursor(a, a, modelVersionId: 2).isNoOp, isFalse);
      expect(_cursor(a, const [Selection(1, 1, 1, 2)]).isNoOp, isFalse);
      expect(_cursor(null, a).isNoOp, isFalse);
    });
  });
}
