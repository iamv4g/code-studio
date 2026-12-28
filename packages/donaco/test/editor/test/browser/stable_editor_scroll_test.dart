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
      text.dispose();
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
