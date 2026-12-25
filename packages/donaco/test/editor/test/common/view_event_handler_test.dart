import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:test/test.dart';

import '../../../base/test/common/utils.dart';
import 'test_font_info.dart';

/// Has to be drawn for a change of the lines from line 3 on.
class _Part() extends ViewEventHandler {
  final List<ViewEvent> events = [];

  @override
  bool handleEvent(ViewEvent event) {
    events.add(event);
    return switch (event) {
      ViewLinesChangedEvent(:final fromLineNumber) => fromLineNumber >= 3,
      ViewFlushedEvent() => throw StateError('flushed'),
      _ => false,
    };
  }
}

void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();
  late _Part part;
  setUp(() => part = store.add(_Part())..onDidRender());

  test('a new part has to be drawn', () {
    final part = store.add(ViewEventHandler());
    expect(part.shouldRender, true);
    part.onDidRender();
    expect(part.shouldRender, false);
    part.forceShouldRender();
    expect(part.shouldRender, true);
  });

  test('a part that names no event is not drawn for any', () {
    final part = store.add(ViewEventHandler())
      ..onDidRender()
      ..handleEvents(const [ViewFlushedEvent(), ViewZonesChangedEvent()]);
    expect(part.shouldRender, false);
  });

  test('one event of many is enough, and all are given in their order', () {
    const events = [
      ViewZonesChangedEvent(),
      ViewLinesChangedEvent(fromLineNumber: 3, count: 1),
      ViewLinesChangedEvent(fromLineNumber: 2, count: 1),
      ViewCompositionEndEvent(),
    ];
    part.handleEvents(events);
    expect(part.events, events);
    expect(part.shouldRender, true);
  });

  test('events that do not concern a part leave it as it was', () {
    const others = [ViewLinesChangedEvent(fromLineNumber: 2, count: 1)];
    part.handleEvents(others);
    expect(part.shouldRender, false);
    part
      ..forceShouldRender()
      ..handleEvents(others)
      ..handleEvents(const []);
    expect(part.shouldRender, true);
  });

  test('an error ends the events of this part, as in upstream', () {
    expect(
      () => part.handleEvents(const [
        ViewLinesChangedEvent(fromLineNumber: 3, count: 1),
        ViewFlushedEvent(),
        ViewZonesChangedEvent(),
      ]),
      throwsStateError,
    );
    expect(part.events, hasLength(2));
    expect(part.shouldRender, false);
  });

  test('a change of the options names them', () {
    ComputedEditorOptions compute(EditorOptions options) =>
        options.validate().compute(
          EnvironmentalOptions(
            outerWidth: 400,
            outerHeight: 100,
            fontInfo: createTestFontInfo(lineHeight: 10),
            emptySelectionClipboard: true,
          ),
        );
    final event = ViewConfigurationChangedEvent(
      compute(EditorOptions(smoothScrolling: true))
          .changesFrom(compute(EditorOptions()))!,
    );
    expect(event.hasChanged(.smoothScrolling), isTrue);
    expect(event.hasChanged(.padding), isFalse);
  });

  test('a change of the decorations in the text', () {
    for (final isSet in [
      [true, false, false, false],
      [false, true, false, false],
      [false, false, true, false],
      [false, false, false, true],
    ]) {
      final event = ViewDecorationsChangedEvent.ofModel(
        ModelDecorationsChangedEvent(
          affectsMinimap: isSet[0],
          affectsOverviewRuler: isSet[1],
          affectsGlyphMargin: isSet[2],
          affectsLineNumber: isSet[3],
        ),
      );
      expect([
        event.affectsMinimap,
        event.affectsOverviewRuler,
        event.affectsGlyphMargin,
        event.affectsLineNumber,
      ], isSet);
    }
    const all = ViewDecorationsChangedEvent.all();
    expect([
      all.affectsMinimap,
      all.affectsOverviewRuler,
      all.affectsGlyphMargin,
      all.affectsLineNumber,
    ], everyElement(true));
  });
}
