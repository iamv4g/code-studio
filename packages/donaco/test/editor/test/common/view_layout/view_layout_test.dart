import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/editor/common/config/editor_configuration.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/view_layout/lines_layout.dart';
import 'package:donaco/src/editor/common/view_layout/view_layout.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_font_info.dart';

class _Configuration(var ComputedEditorOptions _options)
    implements IEditorConfiguration {
  @override
  ComputedEditorOptions get options => _options;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();
  late _Configuration configuration;
  late ViewLayout layout;
  late List<String> events;
  late List<void Function()> frames;
  late int now;

  /// Options without anything beside the text but a scrollbar.
  ComputedEditorOptions compute(
    EditorOptions options, {
    double width = 400,
    double height = 100,
    int lineHeight = 10,
  }) => options.validate().compute(
    EnvironmentalOptions(
      outerWidth: width,
      outerHeight: height,
      fontInfo: createTestFontInfo(lineHeight: lineHeight),
      emptySelectionClipboard: true,
    ),
  );

  EditorOptions options({
    bool scrollBeyondLastLine = false,
    int scrollBeyondLastColumn = 0,
    bool smoothScrolling = false,
    EditorPadding padding = const EditorPadding(),
    EditorWordWrap wordWrap = .off,
    EditorMinimapOptions minimap = const EditorMinimapOptions(enabled: false),
    EditorScrollbarOptions scrollbar = const EditorScrollbarOptions(
      verticalScrollbarSize: 14,
      horizontalScrollbarSize: 6,
    ),
  }) => EditorOptions(
    glyphMargin: false,
    folding: false,
    lineNumbers: .off,
    lineDecorationsWidth: const .pixels(0),
    scrollBeyondLastLine: scrollBeyondLastLine,
    scrollBeyondLastColumn: scrollBeyondLastColumn,
    smoothScrolling: smoothScrolling,
    padding: padding,
    wordWrap: wordWrap,
    minimap: minimap,
    scrollbar: scrollbar,
  );

  void create(ComputedEditorOptions options, {int lineCount = 30}) {
    configuration = _Configuration(options);
    layout = store.add(
      ViewLayout(
        configuration,
        lineCount,
        const [],
        scheduleAtNextAnimationFrame: (callback) {
          frames.add(callback);
          return toDisposable(() => frames.remove(callback));
        },
        now: () => now,
      ),
    );
    store
      ..add(
        layout.onDidScroll.listen(
          (event) => events.add(
            'to ${event.state.scrollLeft.toInt()}, '
            '${event.state.scrollTop.toInt()}',
          ),
        ),
      )
      ..add(
        layout.onDidContentSizeChange.listen(
          (event) => events.add(
            '${event.contentWidth} x ${event.contentHeight}'
            '${event.contentWidthChanged ? ' width' : ''}'
            '${event.contentHeightChanged ? ' height' : ''}',
          ),
        ),
      );
  }

  void change(ComputedEditorOptions options) {
    final event = options.changesFrom(configuration.options)!;
    configuration._options = options;
    layout.onConfigurationChanged(event);
  }

  setUp(() {
    events = [];
    frames = [];
    now = 1000;
  });

  test('the content is as high as the lines, the view as the editor', () {
    create(compute(options()));
    expect(layout.contentHeight, 300);
    expect(layout.scrollHeight, 300);
    expect(layout.contentWidth, 0);
    expect(layout.scrollWidth, 400);
    expect(layout.currentViewport, (top: 0, left: 0, width: 400, height: 100));
    final lines = layout.getLinesViewportData();
    expect((lines.startLineNumber, lines.endLineNumber), (1, 10));
  });

  test('a text that is lower than the view', () {
    create(compute(options()), lineCount: 3);
    expect(layout.contentHeight, 30);
    expect(layout.scrollHeight, 100);
  });

  test('the last line can be scrolled to the top', () {
    create(
      compute(
        options(
          scrollBeyondLastLine: true,
          padding: const EditorPadding(top: 5, bottom: 7),
        ),
      ),
    );
    // The lines, the padding, and the view without one line and the padding
    expect(layout.contentHeight, 300 + 12 + 100 - 10 - 7);
    layout.setScrollPosition(.immediate, scrollTop: 1000);
    // All but one line
    expect(layout.currentScrollTop, 290 + 5);

    // A view that is lower than the padding needs nothing more.
    change(
      compute(
        options(
          scrollBeyondLastLine: true,
          padding: const EditorPadding(top: 5, bottom: 7),
        ),
        height: 16,
      ),
    );
    expect(layout.contentHeight, 312);
  });

  test('the least width of a space counts at once', () {
    create(compute(options()));
    layout.maxLineWidth = 50;
    expect(layout.contentWidth, 64);
    late WhitespaceId id;
    layout.changeWhitespace(
      (accessor) => id = accessor.insertWhitespace(
        1,
        ordinal: 0,
        height: 5,
        minWidth: 500,
      ),
    );
    // With it comes the horizontal scrollbar, which is a part of the height.
    expect((layout.contentWidth, layout.contentHeight), (500, 311));

    // One that takes its place in the same change leaves the view where it is.
    layout.setScrollPosition(.immediate, scrollLeft: 90);
    expect(layout.currentScrollLeft, 90);
    events.clear();
    layout.changeWhitespace((accessor) {
      accessor.removeWhitespace(id);
      id = accessor.insertWhitespace(3, ordinal: 0, height: 5, minWidth: 500);
    });
    expect(layout.currentScrollLeft, 90);
    expect(events, isEmpty);

    layout.changeWhitespace((accessor) => accessor.removeWhitespace(id));
    expect((layout.contentWidth, layout.contentHeight), (64, 300));
  });

  test('the horizontal scrollbar takes room behind the last line', () {
    create(compute(options()));
    layout.maxLineWidth = 386;
    // With 14 pixels for the vertical scrollbar the line fits just.
    expect((layout.contentWidth, layout.contentHeight), (400, 300));
    layout.maxLineWidth = 387;
    expect((layout.contentWidth, layout.contentHeight), (401, 306));
    // Another size to scroll in is an event of its own, and comes first.
    expect(events, [
      '400 x 300 width',
      ...['to 0, 0', '401 x 300 width'],
      ...['to 0, 0', '401 x 306 height'],
    ]);

    for (final scrollbar in const [
      EditorScrollbarOptions(horizontal: .hidden, horizontalScrollbarSize: 6),
      EditorScrollbarOptions(
        horizontalScrollbarSize: 6,
        ignoreHorizontalScrollbarInContentHeight: true,
      ),
    ]) {
      change(compute(options(scrollbar: scrollbar)));
      expect(layout.contentHeight, 300, reason: '$scrollbar');
      change(compute(options()));
      expect(layout.contentHeight, 306);
    }
  });

  test('columns behind the longest line, and wide widgets', () {
    create(compute(options(scrollBeyondLastColumn: 3)));
    final columns =
        3 * configuration.options.get(.fontInfo).typicalHalfwidthCharacterWidth;
    layout.maxLineWidth = 500.75;
    expect(layout.contentWidth, (500.75 + columns + 14).toInt());

    layout.overlayWidgetsMinWidth = 600.5;
    expect(layout.contentWidth, 600);

    expect(
      layout.changeWhitespace(
        (accessor) =>
            accessor.insertWhitespace(2, ordinal: 0, height: 50, minWidth: 700),
      ),
      true,
    );
    expect(layout.contentHeight, 350 + 6);
    // It counts at once. In upstream it does from the next line that is measured.
    expect(layout.contentWidth, 700);
    layout.maxLineWidth = 10;
    expect(layout.contentWidth, 700);
  });

  test('nothing has a width before it is measured', () {
    const noScrollbar = EditorScrollbarOptions(verticalScrollbarSize: 0);
    for (final measure in [
      () => layout.maxLineWidth = 0.5,
      () => layout.overlayWidgetsMinWidth = 0.5,
    ]) {
      create(compute(options(scrollbar: noScrollbar)));
      measure();
      expect(layout.contentWidth, 0);
    }
  });

  test('a width that is no number counts as 0', () {
    create(compute(options()));
    for (final width in [double.infinity, double.nan]) {
      layout.maxLineWidth = 1000;
      expect(layout.contentWidth, 1014);
      layout.maxLineWidth = width;
      expect(layout.contentWidth, 0);
    }
    layout.maxLineWidth = 1000;
    expect(layout.contentWidth, 1014);
  });

  test('a line with a width below 0 leaves the content without a width', () {
    create(compute(options(wordWrap: .on)));
    layout.maxLineWidth = 100;
    expect(layout.contentWidth, 100);
    layout.maxLineWidth = -5;
    expect(layout.contentWidth, 0);
  });

  test('the place of a mouse has a fraction', () {
    create(
      compute(options(padding: const EditorPadding(top: 5, bottom: 3))),
      lineCount: 2,
    );
    expect([4, 4.5, 5].map(layout.isInTopPadding), [true, true, false]);
    expect([24.5, 25, 27.5].map(layout.isInBottomPadding), [false, true, true]);
    expect([28, 28.5].map(layout.isAfterLines), [false, true]);
    expect([14.5, 15].map(layout.getLineNumberAtVerticalOffset), [1, 2]);
  });

  test('a text that wraps at the view is as wide as its longest line', () {
    final characterWidth = compute(options())
        .get(.fontInfo)
        .typicalHalfwidthCharacterWidth;
    for (final (minimap, isRight) in const [
      (EditorMinimapOptions(), true),
      (EditorMinimapOptions(side: .left), false),
      (EditorMinimapOptions(enabled: false), false),
    ]) {
      create(
        compute(
          options(wordWrap: .on, minimap: minimap, scrollBeyondLastColumn: 5),
        ),
      );
      final width = configuration.options.get(.layoutInfo).contentWidth;
      layout.maxLineWidth = width + characterWidth;
      expect(layout.contentWidth, (width + characterWidth).toInt());
      // A longer one can be scrolled out from under the minimap.
      layout.maxLineWidth = width + characterWidth + 1;
      expect(
        layout.contentWidth,
        (width + characterWidth + 1).toInt() + (isRight ? 14 : 0),
        reason: '$isRight',
      );
      layout.overlayWidgetsMinWidth = 5000;
      expect(layout.contentWidth, lessThan(1000));
    }
  });

  test('other options move the lines and the view', () {
    create(compute(options()));
    layout.setScrollPosition(.immediate, scrollTop: 200);
    events.clear();

    change(compute(options(), lineHeight: 20));
    expect(layout.getLineHeightForLineNumber(1), 20);
    expect(layout.contentHeight, 600);

    change(
      compute(
        options(padding: const EditorPadding(top: 3, bottom: 4)),
        lineHeight: 20,
      ),
    );
    expect(layout.getVerticalOffsetForLineNumber(2), 23);
    expect(layout.contentHeight, 607);
    expect(layout.isInTopPadding(2), true);
    expect(layout.isInTopPadding(3), false);
    expect(layout.isInBottomPadding(602), false);
    expect(layout.isInBottomPadding(603), true);
    expect(events, [
      'to 0, 200',
      '0 x 600 height',
      'to 0, 200',
      '0 x 607 height',
    ]);

    change(
      compute(
        options(padding: const EditorPadding(top: 3, bottom: 4)),
        lineHeight: 20,
        width: 300,
        height: 1000,
      ),
    );
    expect(layout.currentViewport, (top: 0, left: 0, width: 300, height: 1000));
    // It goes back to where it was as soon as it can.
    change(
      compute(
        options(padding: const EditorPadding(top: 3, bottom: 4)),
        lineHeight: 20,
      ),
    );
    expect(layout.currentScrollTop, 200);
  });

  test('an editor that is narrower than its margin shows nothing', () {
    final narrow = EditorOptions(lineDecorationsWidth: const .pixels(50))
        .validate()
        .compute(
          EnvironmentalOptions(
            outerWidth: 20,
            outerHeight: 100,
            fontInfo: createTestFontInfo(lineHeight: 10),
            emptySelectionClipboard: true,
          ),
        );
    expect(narrow.get(.layoutInfo).contentWidth, isNegative);
    void expectNothing() {
      expect(layout.currentViewport.width, 0);
      expect(layout.scrollWidth, 0);
    }

    create(narrow);
    expectNothing();
    // One that becomes narrow
    create(compute(options()));
    expect(layout.currentViewport.width, isPositive);
    change(narrow);
    expectNothing();
  });

  test('inserted and deleted lines count after onHeightMaybeChanged', () {
    create(compute(options()));
    layout.onLinesInserted(5, 9);
    expect(layout.contentHeight, 300);
    layout.onHeightMaybeChanged();
    expect(layout.contentHeight, 350);
    layout
      ..onLinesDeleted(1, 10)
      ..onHeightMaybeChanged();
    expect(layout.contentHeight, 250);
    layout
      ..onFlushed(4, const [])
      ..onHeightMaybeChanged();
    expect(layout.contentHeight, 40);
    layout.onHeightMaybeChanged();
    expect(events.where((event) => !event.startsWith('to')), [
      '0 x 350 height',
      '0 x 250 height',
      '0 x 40 height',
    ]);
  });

  test('a line with a height of its own', () {
    create(compute(options()));
    expect(layout.changeLineHeights((accessor) {}), false);
    expect(
      layout.changeLineHeights(
        (accessor) => accessor.insertOrChangeCustomLineHeight(
          'a',
          startLineNumber: 2,
          endLineNumber: 2,
          lineHeight: 25,
        ),
      ),
      true,
    );
    expect(layout.contentHeight, 315);
    expect(layout.getCustomLineHeights(), [(lineNumber: 2, height: 25)]);
    expect(layout.getVerticalOffsetAfterLineNumber(2), 35);
  });

  test('the space between lines is a part of them only when asked', () {
    create(compute(options()));
    expect(layout.changeWhitespace((accessor) {}), false);
    late final WhitespaceId id;
    layout.changeWhitespace(
      (accessor) => id = accessor.insertWhitespace(
        2,
        ordinal: 0,
        height: 50,
        minWidth: 0,
      ),
    );
    expect(layout.whitespaces.single.id, id);
    expect(layout.getVerticalOffsetForLineNumber(3), 70);
    expect(
      layout.getVerticalOffsetForLineNumber(3, includeViewZones: true),
      20,
    );
    expect(layout.getVerticalOffsetAfterLineNumber(2), 20);
    expect(
      layout.getVerticalOffsetAfterLineNumber(2, includeViewZones: true),
      70,
    );
    expect(layout.getWhitespaceAtVerticalOffset(19), null);
    expect(layout.getWhitespaceAtVerticalOffset(20)?.id, id);
    expect(layout.getLineNumberAtVerticalOffset(30), 3);
    expect(layout.isAfterLines(350), false);
    expect(layout.isAfterLines(351), true);

    expect(layout.getWhitespaceViewportData().single.verticalOffset, 20);
    layout.setScrollPosition(.immediate, scrollTop: 80);
    expect(layout.getWhitespaceViewportData(), isEmpty);
    // The state does not depend on spaces that may come back later or not.
    expect(layout.saveState(), (
      scrollTop: 80,
      scrollTopWithoutViewZones: 30,
      scrollLeft: 0,
    ));
  });

  test('the lines at another place, which is one that can be reached', () {
    create(compute(options()));
    for (final (top, first) in [(-50, 1), (55, 6), (200, 21), (500, 21)]) {
      expect(
        layout.getLinesViewportDataAtScrollTop(top).startLineNumber,
        first,
        reason: '$top',
      );
    }
    expect(layout.currentScrollTop, 0);
  });

  test('scrolls at once', () {
    create(compute(options()));
    layout.maxLineWidth = 500;
    events.clear();
    layout.setScrollPosition(.smooth, scrollTop: 40, scrollLeft: 30);
    expect(layout.hasPendingScrollAnimation, false);
    layout.deltaScrollNow(-10, 15.5);
    expect((layout.currentScrollLeft, layout.currentScrollTop), (20, 55));
    layout.setScrollPosition(.immediate, scrollTop: 5000);
    expect(events, ['to 30, 40', 'to 20, 55', 'to 20, 206']);
    final state = layout.validateScrollPosition(scrollLeft: -5, scrollTop: 7);
    expect((state.scrollLeft, state.scrollTop), (0, 7));
    expect(layout.scrollable.state.scrollTop, 206);
  });

  test('scrolls in steps', () {
    create(compute(options(smoothScrolling: true)));
    layout.setScrollPosition(.smooth, scrollTop: 100);
    expect(layout.hasPendingScrollAnimation, true);
    expect(layout.currentScrollTop, 0);
    expect(layout.futureViewport.top, 100);
    expect(layout.saveState().scrollTop, 100);
    now += 124;
    frames.removeLast()();
    expect(layout.hasPendingScrollAnimation, true);
    now += 1;
    frames.removeLast()();
    expect(layout.hasPendingScrollAnimation, false);
    expect(layout.currentScrollTop, 100);

    change(compute(options()));
    layout.setScrollPosition(.smooth, scrollTop: 50);
    expect(layout.currentScrollTop, 50);
    change(compute(options(smoothScrolling: true)));
    layout.setScrollPosition(.smooth, scrollTop: 100);
    expect(layout.currentScrollTop, 50);
    layout.setScrollPosition(.immediate, scrollTop: 90);
    expect(layout.currentScrollTop, 90);
    expect(frames, isEmpty);
  });
}
