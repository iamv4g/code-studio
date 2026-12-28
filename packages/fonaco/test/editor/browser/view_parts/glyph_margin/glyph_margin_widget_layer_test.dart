@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart' show MarginTarget;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/probe.dart';
import '../../../../support/shown_editor.dart';
import '../../../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  final counts = <String, int>{};
  setUp(counts.clear);
  int count(String what) => counts[what] ?? 0;
  Finder at(Object content) =>
      find.byKey(ValueKey<Object?>(content), skipOffstage: false);

  Widget probe(BuildContext _, GlyphMarginWidget widget) => Probe(
    '${widget.content}',
    counts: counts,
    child: SizedBox.expand(key: ValueKey(widget.content)),
  );

  GlyphMarginWidget widgetAt(
    int lineNumber, {
    int? endLineNumber,
    GlyphMarginLane lane = .center,
    Object content = 'a',
  }) => GlyphMarginWidget(
    lineNumber: lineNumber,
    endLineNumber: endLineNumber,
    lane: lane,
    content: content,
  );

  testWidgets('fills its lane in the first picture, and only moves then', (
    tester,
  ) async {
    final shown = ShownEditor(tester, glyphMarginWidgetBuilder: probe);
    await shown.show();
    final left = shown.editor.view.layoutInfo.glyphMarginLeft.toDouble();
    shown.addToMargin(widgetAt(3));
    await tester.pump();
    expect(tester.getRect(at('a')), Rect.fromLTWH(left, 48, 24, 24));
    final before = {...counts};
    shown.scrollTo(top: 20);
    await tester.pump();
    expect(tester.getRect(at('a')), Rect.fromLTWH(left, 28, 24, 24));
    expect(counts, before);
    // A letter in its line and one more line above it
    shown.editor.model.applyEdits(const [
      SingleEditOperation(range: Range(3, 1, 3, 1), text: 'x'),
      SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
    ]);
    await tester.pump();
    expect(tester.getRect(at('a')).top, 52);
    expect(counts, before);
  });

  testWidgets(
    'stands beside the row where its lines begin, behind the rows of an '
    'injected text',
    (tester) async {
      final shown = ShownEditor(
        tester,
        text: 'one\ntwo\nthree',
        options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 8),
        glyphMarginWidgetBuilder: probe,
      );
      shown.editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 1, 2, 1),
          options: ModelDecorationOptions(
            description: 'test',
            showIfCollapsed: true,
            before: const InjectedTextOptions(content: 'aaaaaaa bbbbbbb '),
          ),
        ),
      ]);
      await shown.show();
      shown
        ..addToMargin(widgetAt(2, content: 'one'))
        ..addToMargin(
          widgetAt(2, endLineNumber: 3, lane: .left, content: 'both'),
        );
      await tester.pump();
      expect(tester.getRect(at('one')).top, 24);
      expect(tester.getRect(at('both')).top, 72);
      shown.scrollTo(top: 48);
      await tester.pump();
      expect(at('one'), findsNothing);
      expect(tester.getRect(at('both')).top, 24);
    },
  );

  testWidgets('one in another lane makes room for both in the same picture', (
    tester,
  ) async {
    final shown = ShownEditor(tester, glyphMarginWidgetBuilder: probe);
    await shown.show();
    final contentLeft = shown.contentLeft;
    final left = shown.editor.view.layoutInfo.glyphMarginLeft.toDouble();
    shown
      ..addToMargin(widgetAt(3, lane: .right, content: 'right'))
      ..addToMargin(widgetAt(3, lane: .left, content: 'left'));
    await tester.pump();
    expect(shown.contentLeft, contentLeft + 24);
    expect(tester.getRect(at('left')), Rect.fromLTWH(left, 48, 24, 24));
    expect(tester.getRect(at('right')), Rect.fromLTWH(left + 24, 48, 24, 24));
  });

  testWidgets(
    'stays beside its lines while one of them is in view, and is gone '
    'when none is',
    (tester) async {
      final shown = ShownEditor(tester, glyphMarginWidgetBuilder: probe);
      await shown.show();
      final widget = shown.addToMargin(widgetAt(3, endLineNumber: 10));
      await tester.pump();
      shown.scrollTo(top: 24 * 5);
      await tester.pump();
      expect(tester.getRect(at('a')).top, 0);
      shown.scrollTo(top: 24 * 50);
      await tester.pump();
      expect([count('a made'), count('a gone')], [1, 1]);
      shown.scrollTo(top: 0);
      await tester.pump();
      shown.editor.viewModel.setHiddenAreas([const Range(3, 1, 10, 1)]);
      await tester.pump();
      expect(at('a'), findsNothing);
      shown.editor.viewModel.setHiddenAreas([]);
      await tester.pump();
      expect(at('a'), findsOneWidget);
      shown.editor.view.glyphMarginWidgets.remove(widget);
      await tester.pump();
      expect([count('a made'), count('a gone')], [3, 3]);
    },
  );

  testWidgets('is not there without the glyph margin', (tester) async {
    final shown = ShownEditor(
      tester,
      glyphMarginWidgetBuilder: probe,
      options: EditorOptions(glyphMargin: false),
    );
    await shown.show();
    shown.addToMargin(widgetAt(3));
    await tester.pump();
    expect(at('a'), findsNothing);
    shown.editor.configuration.updateOptions(EditorOptions(glyphMargin: true));
    await tester.pump();
    expect(at('a'), findsOneWidget);
  });

  group('one with the focus', () {
    late FocusNode field;
    late ShownEditor shown;
    Future<void> showField(WidgetTester tester) async {
      field = FocusNode();
      addTearDown(field.dispose);
      shown = ShownEditor(
        tester,
        glyphMarginWidgetBuilder: (_, widget) => widget.content == 'field'
            ? Focus(
                focusNode: field,
                child: const SizedBox.expand(key: ValueKey<Object?>('field')),
              )
            : const SizedBox.expand(),
      );
      await shown.show();
      shown.addToMargin(widgetAt(3, content: 'field'));
      await tester.pump();
      field.requestFocus();
      await tester.pump();
      expect(field.hasPrimaryFocus, isTrue);
    }

    void coverByWidget() => shown.addToMargin(
      GlyphMarginWidget(lineNumber: 3, zIndex: 1, content: 'other'),
    );
    void coverBySign() => shown.editor.model.deltaDecorations([], [
      ModelDeltaDecoration(
        range: const Range(3, 1, 3, 1),
        options: ModelDecorationOptions(
          description: 'test',
          glyphMarginClassName: 'sign',
          zIndex: 1,
        ),
      ),
    ]);

    for (final (name, hide) in <(String, void Function())>[
      ('a widget covers it', coverByWidget),
      ('a sign covers it', coverBySign),
      (
        'the glyph margin goes',
        () => shown.editor.configuration.updateOptions(
          EditorOptions(glyphMargin: false),
        ),
      ),
      (
        'its line is folded away',
        () => shown.editor.viewModel.setHiddenAreas([const Range(3, 1, 3, 1)]),
      ),
    ]) {
      testWidgets('gives it to the text when $name', (tester) async {
        await showField(tester);
        hide();
        await tester.pump();
        expect(at('field'), findsNothing);
        expect(shown.textFocus.hasPrimaryFocus, isTrue);
      });
    }

    testWidgets('gives it to the text when it is covered in the last line in '
        'view', (tester) async {
      await showField(tester);
      final endLineNumber = shown.layout.getLinesViewportData().endLineNumber;
      shown.editor.view.glyphMarginWidgets.all.single.moveTo(endLineNumber);
      await tester.pump();
      expect(field.hasPrimaryFocus, isTrue);
      shown.addToMargin(
        GlyphMarginWidget(
          lineNumber: endLineNumber,
          zIndex: 1,
          content: 'other',
        ),
      );
      await tester.pump();
      expect(at('field'), findsNothing);
      expect(shown.textFocus.hasPrimaryFocus, isTrue);
    });

    testWidgets('gives it to the text when the glyph margin goes while it is '
        'out of view', (tester) async {
      await showField(tester);
      shown.scrollTo(top: 24 * 50);
      await tester.pump();
      expect(field.hasPrimaryFocus, isTrue);
      shown.editor.configuration.updateOptions(
        EditorOptions(glyphMargin: false),
      );
      await tester.pump();
      expect(shown.textFocus.hasPrimaryFocus, isTrue);
    });

    testWidgets(
      'comes back for who types in it, and nothing goes to the side',
      (tester) async {
        await showField(tester);
        shown.scrollTo(top: 24 * 50, left: 100);
        await tester.pump();
        expect(at('field'), findsOneWidget);
        expect(tester.getTopLeft(at('field')), const Offset(0, 48 - 24 * 50));
        tester.renderObject(at('field')).showOnScreen();
        await tester.pump();
        expect(shown.layout.currentScrollTop, 48);
        expect(shown.layout.currentScrollLeft, 100);
        expect(tester.getTopLeft(at('field')), Offset.zero);
        expect(field.hasPrimaryFocus, isTrue);
        // In view already
        shown.scrollTo(top: 24);
        await tester.pump();
        tester.renderObject(at('field')).showOnScreen();
        await tester.pump();
        expect(shown.layout.currentScrollTop, 24);
      },
    );

    testWidgets('keeps it while it is out of view, until it would come back '
        'below a sign', (tester) async {
      await showField(tester);
      shown.scrollTo(top: 24 * 50);
      await tester.pump();
      coverBySign();
      await tester.pump();
      expect(field.hasPrimaryFocus, isTrue);
      shown.scrollTo(top: 0);
      await tester.pump();
      expect(at('field'), findsNothing);
      expect(shown.textFocus.hasPrimaryFocus, isTrue);
    });
  });

  testWidgets('has its click, and the margin has what it does not take', (
    tester,
  ) async {
    var clicks = 0;
    final shown = ShownEditor(
      tester,
      glyphMarginWidgetBuilder: (_, widget) => widget.content == 'button'
          ? GestureDetector(
              behavior: .opaque,
              onTap: () => clicks++,
              child: const SizedBox.expand(key: ValueKey<Object?>('button')),
            )
          : const SizedBox.expand(key: ValueKey<Object?>('empty')),
    );
    await shown.show();
    shown
      ..addToMargin(widgetAt(3, content: 'button'))
      ..addToMargin(widgetAt(5, content: 'empty'));
    await tester.pump();
    final view = shown.editor.view;
    final pressed = <int?>[];
    final listener = view.mouse!.events.onDown.listen((event) {
      expect(event.target, isA<MarginTarget>());
      pressed.add(event.target.position?.lineNumber);
    });
    addTearDown(listener.dispose);
    final before = shown.editor.viewModel.selections;
    await tester.tapAt(tester.getCenter(at('button')), kind: .mouse);
    await tester.pumpAndSettle();
    expect((clicks, pressed.length), (1, 0));
    await tester.tapAt(tester.getCenter(at('empty')), kind: .mouse);
    await tester.pumpAndSettle();
    expect(clicks, 1);
    expect(pressed, [5]);
    expect(shown.editor.viewModel.selections, before);
  });

  testWidgets('has the mouse in all of the margin of an editor that is hardly '
      'wider than its scrollbar', (tester) async {
    final shown = ShownEditor(tester, glyphMarginWidgetBuilder: probe);
    await shown.show(
      around: (child) => Align(
        alignment: .topLeft,
        child: SizedBox(width: 30, child: child),
      ),
    );
    final widget = shown.addToMargin(widgetAt(2));
    await tester.pump();
    final view = shown.editor.view;
    expect(view.layoutInfo.contentLeft, greaterThan(20));
    // Without its limit the scrollbar would begin at 16.
    for (final x in [5.0, 20.0]) {
      expect(view.scrollbar.contains(Offset(x, 36)), isFalse);
      expect(view.glyphMarginWidgetLayer.findAt!(Offset(x, 36)), widget);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('without one nothing happens', (tester) async {
    final shown = ShownEditor(tester, glyphMarginWidgetBuilder: probe);
    await shown.show();
    var asked = 0;
    shown.editor.view.glyphMarginWidgetLayer.onNeedsPlaces = () => asked++;
    shown.scrollTo(top: 50);
    await tester.pump();
    shown.editor.viewModel.type('x', 'keyboard');
    await tester.pump();
    expect(asked, 0);
  });
}
