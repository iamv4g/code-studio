// Upstream has no tests for stableEditorScroll.ts. The scenario codeEditor
// compares it with upstream.
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/stable_editor_scroll.dart';
import 'package:test/test.dart';

import '../../../base/test/common/utils.dart';
import '../../../platform/theme/test/common/test_theme_service.dart';
import '../common/test_font_info.dart';
import 'test_clipboard.dart';

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createTestFontInfo();
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late CodeEditor editor;
  late EditorServices services;
  late int lineHeight;

  /// Editor with 100 lines, of which some fit into the view.
  void create({bool smoothScrolling = false}) {
    final font = _Font();
    final themes = TestThemeService();
    services = EditorServices(
      fontMeasurements: font,
      themes: themes,
      scheduleAtNextAnimationFrame: (_) => Disposable.none,
      clipboard: TestClipboard(),
    );
    final text = services.createText(
      [for (var i = 1; i <= 100; i++) 'line $i'].join('\n'),
    );
    editor = CodeEditor(
      services,
      text: text,
      options: EditorOptions(smoothScrolling: smoothScrolling),
    );
    editor.configuration.environment = const EditorEnvironment(
      width: 400,
      height: 200,
    );
    lineHeight = editor.getTopForPosition(const Position(2, 1));
    addTearDown(() {
      editor.dispose();
      if (!text.isDisposed) {
        text.dispose();
      }
      services.dispose();
      font.dispose();
      themes.dispose();
    });
  }

  WhitespaceId addSpace(int afterLine, int height) {
    late WhitespaceId id;
    editor.viewModel.viewLayout.changeWhitespace(
      (accessor) => id = accessor.insertWhitespace(
        afterLine,
        ordinal: 0,
        height: height,
        minWidth: 0,
      ),
    );
    return id;
  }

  /// How far the line [lineNumber] is below the upper edge of the view.
  int placeOf(int lineNumber) =>
      editor.getTopForPosition(Position(lineNumber, 1)) - editor.scrollTop;

  void scrollTo(int top) => editor.scrollTo(top: top.toDouble());

  test('space above the view does not move the text', () {
    create();
    scrollTo(20 * lineHeight + 5);
    final before = placeOf(30);
    final scroll = StableEditorScroll(editor);
    addSpace(3, 70);
    expect(placeOf(30), before + 70);
    scroll.restore();
    expect(placeOf(30), before);
  });

  test('space that goes from above to below does not move the text', () {
    create();
    final id = addSpace(3, 70);
    scrollTo(20 * lineHeight + 5);
    final before = placeOf(30);
    final scroll = StableEditorScroll(editor);
    editor.viewModel.viewLayout.changeWhitespace(
      (accessor) =>
          accessor.changeOneWhitespace(id, afterLineNumber: 90, height: 70),
    );
    expect(placeOf(30), before - 70);
    scroll.restore();
    expect(placeOf(30), before);
  });

  test('space below the view changes nothing', () {
    create();
    scrollTo(20 * lineHeight + 5);
    final scroll = StableEditorScroll(editor);
    addSpace(90, 70);
    scroll.restore();
    expect(editor.scrollTop, 20 * lineHeight + 5);
  });

  test('space in the middle of the view moves only what is below it', () {
    create();
    scrollTo(20 * lineHeight + 5);
    final first = placeOf(22);
    final scroll = StableEditorScroll(editor);
    addSpace(23, 70);
    scroll.restore();
    expect(placeOf(22), first);
  });

  test('a line of which the end is in view stays', () {
    create();
    editor.updateOptions(
      EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 1),
    );
    // Within the line, which has seven rows.
    final top = editor.getTopForPosition(const Position(20, 4));
    scrollTo(top + 5);
    final scroll = StableEditorScroll(editor);
    addSpace(3, 70);
    scroll.restore();
    expect(editor.getTopForPosition(const Position(20, 4)) - top, 70);
    expect(editor.scrollTop, top + 70 + 5);
  });

  test('a place within a line stays when the line is wrapped anew', () {
    create();
    void wrapAt(int column) => editor.updateOptions(
      EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: column),
    );
    wrapAt(1);
    const place = Position(20, 5);
    scrollTo(editor.getTopForPosition(place));
    final scroll = StableEditorScroll(editor);
    wrapAt(2);
    scroll.restore();
    expect(editor.scrollTop, editor.getTopForPosition(place));
  });

  test('an editor that has ended is left alone', () {
    create();
    scrollTo(20 * lineHeight);
    final scroll = StableEditorScroll(editor);
    final text = editor.text;
    editor.dispose();
    text.dispose();
    scroll
      ..restore()
      ..restoreCursor();
  });

  test('a smooth scroll that began meanwhile goes on', () {
    create(smoothScrolling: true);
    scrollTo(20 * lineHeight);
    final scroll = StableEditorScroll(editor);
    editor.scrollTo(top: 40.0 * lineHeight, scrollType: .smooth);
    scroll
      ..restore()
      ..restoreCursor();
    expect(editor.viewModel.viewLayout.hasPendingScrollAnimation, isTrue);
  });

  test('a smooth scroll that began meanwhile ends if the text has moved', () {
    create(smoothScrolling: true);
    scrollTo(20 * lineHeight);
    final scroll = StableEditorScroll(editor);
    editor.scrollTo(top: 40.0 * lineHeight, scrollType: .smooth);
    addSpace(3, 70);
    scroll.restore();
    expect(editor.scrollTop, 20 * lineHeight + 70);
    expect(editor.viewModel.viewLayout.hasPendingScrollAnimation, isFalse);
  });

  test('the end of the text does not follow a text that grows', () {
    create();
    // As far as it goes, which is kept until the next scroll.
    scrollTo(1000 * lineHeight);
    final end = editor.scrollTop;
    StableEditorScroll(editor).restore();
    addSpace(100, 70);
    expect(editor.scrollTop, end);
  });

  test('the place is there at once, also with smooth scrolling', () {
    create(smoothScrolling: true);
    scrollTo(20 * lineHeight);
    final scroll = StableEditorScroll(editor);
    addSpace(3, 70);
    scroll.restore();
    expect(editor.scrollTop, 20 * lineHeight + 70);
  });

  test('the start of the text stays in view', () {
    create();
    final scroll = StableEditorScroll(editor);
    addSpace(0, 70);
    scroll
      ..restore()
      ..restoreCursor();
    expect(editor.scrollTop, 0);
  });

  test('a smooth scroll that is under way goes on', () {
    create(smoothScrolling: true);
    scrollTo(20 * lineHeight);
    editor.scrollTo(top: 40.0 * lineHeight, scrollType: .smooth);
    expect(editor.viewModel.viewLayout.hasPendingScrollAnimation, isTrue);
    final scroll = StableEditorScroll(editor);
    addSpace(3, 70);
    scroll
      ..restore()
      ..restoreCursor();
    expect(editor.viewModel.viewLayout.hasPendingScrollAnimation, isTrue);
  });

  test('another text is left alone', () {
    create();
    scrollTo(20 * lineHeight);
    final scroll = StableEditorScroll(editor);
    final first = editor.text;
    final other = services.createText(first.getValue());
    addTearDown(other.dispose);
    editor.setText(other);
    scrollTo(5 * lineHeight);
    editor.setSelections(const [Selection(9, 1, 9, 1)], source: 'test');
    scroll
      ..restore()
      ..restoreCursor();
    expect(editor.scrollTop, 5 * lineHeight);
    editor.setText(null);
    scroll
      ..restore()
      ..restoreCursor();
    expect(editor.scrollTop, 0);
  });

  group('the line of the cursor', () {
    setUp(() {
      create();
      editor.setSelections(const [Selection(25, 1, 25, 1)], source: 'test');
      scrollTo(20 * lineHeight + 5);
    });

    test('stays when lines come above it', () {
      final before = placeOf(25);
      final scroll = StableEditorScroll(editor);
      editor.edit([
        const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'a\nb\n'),
      ], source: 'test');
      expect(editor.position, const Position(27, 1));
      scroll.restoreCursor();
      expect(placeOf(27), before);
    });

    test('does not scroll when it is only another line', () {
      final scroll = StableEditorScroll(editor);
      editor.setSelections(const [Selection(27, 1, 27, 1)], source: 'test');
      scroll.restoreCursor();
      expect(editor.scrollTop, 20 * lineHeight + 5);
    });

    test('moves with its line also after somebody has scrolled', () {
      final scroll = StableEditorScroll(editor);
      scrollTo(30 * lineHeight);
      editor.setSelections(const [Selection(29, 1, 29, 1)], source: 'test');
      scroll.restoreCursor();
      expect(editor.scrollTop, 34 * lineHeight);
    });

    test('moves at once with smooth scrolling', () {
      editor.updateOptions(EditorOptions(smoothScrolling: true));
      final scroll = StableEditorScroll(editor);
      editor.edit([
        const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'a\n'),
      ], source: 'test');
      scroll.restoreCursor();
      expect(editor.scrollTop, 21 * lineHeight + 5);
    });

    // A line that breaks behind its first letter, and an empty one.
    for (final (from, to) in [(25, 27), (27, 25)]) {
      test('counts from the start of the line, from $from to $to', () {
        editor
          ..updateOptions(
            EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 1),
          )
          ..edit([
            const SingleEditOperation(range: Range(27, 1, 27, 8), text: ''),
          ], source: 'test')
          ..setSelections([Selection(from, 1, from, 1)], source: 'test');
        scrollTo(20 * lineHeight + 5);
        final scroll = StableEditorScroll(editor);
        addSpace(90, 70);
        editor.setSelections([Selection(to, 1, to, 1)], source: 'test');
        final distance = placeOf(to) - placeOf(from);
        scroll.restoreCursor();
        expect(editor.scrollTop, 20 * lineHeight + 5 + distance);
      });
    }
  });
}
