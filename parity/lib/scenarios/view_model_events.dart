import 'package:donaco/src/base/common/scrollable.dart';
import 'package:donaco/src/editor/common/core/selection.dart';
import 'package:donaco/src/editor/common/cursor_events.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';

import '../scenario.dart';

/// Covers `viewModelEventDispatcher.ts`: events for the parts of the view and
/// for others, collected in one another, while those who hear of them come and
/// go, send more events and throw.
class ViewModelEventsScenario extends Scenario {
  const ViewModelEventsScenario();

  @override
  String get name => 'viewModelEvents';

  static const _outgoing = [
    'size',
    'focus',
    'widgetFocus',
    'scroll',
    'zones',
    'hidden',
    'cursor',
    'readOnly',
    'model',
  ];

  @override
  Object? generate(Rng rng) {
    // Of a few kinds, so that events are often merged
    final kinds = [for (var i = 0; i < 3; i++) _outgoing[rng.below(9)]];
    Map<String, Object?> operation(int depth) {
      final kind = switch (rng.below(12)) {
        0 || 1 || 2 => 'view',
        3 || 4 when depth < 3 => 'collect',
        5 => 'handler',
        6 when rng.below(3) == 0 => 'throw',
        _ => kinds[rng.below(3)],
      };
      return {
        'do': kind,
        'numbers': [for (var i = 0; i < 4; i++) rng.below(4)],
        if (kind == 'collect')
          'operations': [
            for (var i = rng.below(5); i > 0; i--) operation(depth + 1),
          ],
      };
    }

    return {
      'operations': [
        for (var i = 1 + rng.below(3); i > 0; i--)
          {
            'do': 'handler',
            'numbers': [i, 0, 0, 0],
          },
        for (var i = 2 + rng.below(8); i > 0; i--) operation(0),
      ],
      'reactions': [
        for (var i = rng.below(8); i > 0; i--)
          rng.below(2) == 0 ? operation(1) : null,
      ],
    };
  }

  @override
  Object? run(Object? input) => _Run(input! as Map<String, Object?>).run();
}

class _Run(final Map<String, Object?> _input) {
  final _dispatcher = ViewModelEventDispatcher();
  final _log = <Object?>[];
  final _added = <int>{};
  late final _reactions = (_input['reactions']! as List).iterator;
  late final _handlers = [
    for (var number = 0; number < 3; number++)
      _Handler((events) {
        _log.add([
          number,
          for (final event in events.cast<ViewTokensChangedEvent>())
            event.ranges.single.fromLineNumber,
        ]);
        _react();
      }),
  ];

  List<Object?> run() {
    final listener = _dispatcher.onEvent.listen((event) {
      _log.add(_describe(event));
      try {
        _react();
      } on _TestError {
        _log.add('caught by the listener');
      }
    });
    for (final operation in _input['operations']! as List) {
      try {
        _run(operation as Map<String, Object?>, null);
        _log.add('done');
      } on _TestError {
        _log.add('threw');
      }
    }
    listener.dispose();
    for (final handler in _handlers) {
      handler.dispose();
    }
    _dispatcher.dispose();
    return _log;
  }

  void _react() {
    if (_reactions.moveNext()) {
      if (_reactions.current case final Map<String, Object?> reaction) {
        _run(reaction, null);
      }
    }
  }

  void _run(
    Map<String, Object?> operation,
    ViewModelEventsCollector? collector,
  ) {
    final kind = operation['do']! as String;
    final numbers = (operation['numbers']! as List).cast<int>();
    switch (kind) {
      case 'view':
        final event = ViewTokensChangedEvent([
          (fromLineNumber: numbers[0], toLineNumber: numbers[0]),
        ]);
        if (collector != null) {
          collector.emitViewEvent(event);
        } else {
          _dispatcher.emitSingleViewEvent(event);
        }
      case 'collect':
        _dispatcher.collectViewEvents((collector) {
          for (final operation in operation['operations']! as List) {
            _run(operation as Map<String, Object?>, collector);
          }
        });
      case 'throw':
        throw const _TestError();
      case 'handler':
        final number = numbers[0] % 3;
        if (_added.remove(number)) {
          _dispatcher.removeViewEventHandler(_handlers[number]);
        } else {
          _added.add(number);
          _dispatcher.addViewEventHandler(_handlers[number]);
        }
      default:
        final event = _create(kind, numbers);
        if (collector != null && numbers[1].isEven) {
          collector.emitOutgoingEvent(event);
        } else {
          _dispatcher.emitOutgoingEvent(event);
        }
    }
  }

  static List<Selection> _selections(int count) => [
    for (var i = 0; i < count % 3 + 1; i++) Selection(1, 1, 1 + count, 1 + i),
  ];

  static ScrollState _scrollState(int a, int b) => ScrollState(
    forceIntegerValues: false,
    width: 1,
    scrollWidth: 5 + a % 2,
    scrollLeft: b % 2,
    height: 1,
    scrollHeight: 5 + a % 3,
    scrollTop: b % 3,
  );

  static OutgoingViewModelEvent _create(String kind, List<int> numbers) {
    final [a, b, c, d] = numbers;
    return switch (kind) {
      'size' => ContentSizeChangedEvent(
        oldContentWidth: a,
        oldContentHeight: b,
        contentWidth: c,
        contentHeight: d,
      ),
      'focus' => FocusChangedEvent(oldHasFocus: a.isEven, hasFocus: b.isEven),
      'widgetFocus' => WidgetFocusChangedEvent(
        oldHasFocus: a.isEven,
        hasFocus: b.isEven,
      ),
      'scroll' => ScrollChangedEvent(
        oldState: _scrollState(a, b),
        state: _scrollState(c, d),
      ),
      'zones' => const OutgoingViewZonesChangedEvent(),
      'hidden' => const HiddenAreasChangedEvent(),
      'cursor' => CursorStateChangedEvent(
        oldSelections: a == 0 ? null : _selections(a),
        selections: _selections(b),
        oldModelVersionId: 1 + c % 2,
        modelVersionId: 2,
        source: 'source $d',
        reason: CursorChangeReason.values[d],
        reachedMaxCursorCount: d == 1,
      ),
      'readOnly' => const ReadOnlyEditAttemptEvent(),
      _ => switch (c < 2 ? 7 : c % 2 * 4 + d) {
        0 => const OutgoingModelDecorationsChangedEvent(
          ModelDecorationsChangedEvent(
            affectsMinimap: false,
            affectsOverviewRuler: false,
            affectsGlyphMargin: false,
            affectsLineNumber: false,
          ),
        ),
        1 => const OutgoingModelLanguageChangedEvent(
          ModelLanguageChangedEvent(
            oldLanguage: 'a',
            newLanguage: 'b',
            source: 'c',
          ),
        ),
        2 => const OutgoingModelLanguageConfigurationChangedEvent(
          ModelLanguageConfigurationChangedEvent(),
        ),
        3 => const OutgoingModelContentChangedEvent(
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
        4 => const OutgoingModelOptionsChangedEvent(
          ModelOptionsChangedEvent(
            tabSize: false,
            indentSize: false,
            insertSpaces: false,
            trimAutoWhitespace: false,
          ),
        ),
        5 => const OutgoingModelLineHeightChangedEvent(
          ModelLineHeightChangedEvent([]),
        ),
        6 => const OutgoingModelFontChangedEvent(ModelFontChangedEvent([])),
        _ => OutgoingModelTokensChangedEvent(
          ModelTokensChangedEvent(
            semanticTokensApplied: false,
            ranges: [(fromLineNumber: a, toLineNumber: b)],
          ),
        ),
      },
    };
  }

  static Object? _describe(OutgoingViewModelEvent event) => switch (event) {
    ContentSizeChangedEvent() => [
      'size',
      event.contentWidth,
      event.contentHeight,
      event.contentWidthChanged,
      event.contentHeightChanged,
    ],
    FocusChangedEvent() => ['focus', event.oldHasFocus, event.hasFocus],
    WidgetFocusChangedEvent() => [
      'widgetFocus',
      event.oldHasFocus,
      event.hasFocus,
    ],
    ScrollChangedEvent(:final state) => [
      'scroll',
      state.scrollWidth,
      state.scrollLeft,
      state.scrollHeight,
      state.scrollTop,
      event.scrollWidthChanged,
      event.scrollLeftChanged,
      event.scrollHeightChanged,
      event.scrollTopChanged,
    ],
    OutgoingViewZonesChangedEvent() => ['zones'],
    HiddenAreasChangedEvent() => ['hidden'],
    CursorStateChangedEvent() => [
      'cursor',
      event.oldSelections?.map((selection) => '$selection').toList(),
      [for (final selection in event.selections) '$selection'],
      event.oldModelVersionId,
      event.modelVersionId,
      event.source,
      event.reason.index,
      event.reachedMaxCursorCount,
    ],
    ReadOnlyEditAttemptEvent() => ['readOnly'],
    OutgoingModelTokensChangedEvent(
      event: ModelTokensChangedEvent(:final ranges),
    ) =>
      ['tokens', ranges.single.fromLineNumber, ranges.single.toLineNumber],
    OutgoingModelDecorationsChangedEvent() => ['model', 0],
    OutgoingModelLanguageChangedEvent() => ['model', 1],
    OutgoingModelLanguageConfigurationChangedEvent() => ['model', 2],
    OutgoingModelContentChangedEvent() => ['model', 3],
    OutgoingModelOptionsChangedEvent() => ['model', 4],
    OutgoingModelLineHeightChangedEvent() => ['model', 5],
    OutgoingModelFontChangedEvent() => ['model', 6],
  };
}

class _Handler(final void Function(List<ViewEvent> events) _handle)
    extends ViewEventHandler {
  @override
  void handleEvents(List<ViewEvent> events) => _handle(events);
}

class const _TestError() implements Exception;
