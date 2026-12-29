import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/screen_reader_content.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/screen_reader_page.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../../platform/theme/test/common/test_theme_service.dart';
import '../../config/test_configuration.dart';
import '../../view_model/test_view_model.dart';

/// What a screen reader finds, with the number of times that it was told of a change
/// and that a page was made.
class _Reader(
  final ViewModel viewModel,
  final TextModel model,
  final TestConfiguration configuration, {
  final int? _linesPerPage,
}) {
  int changes = 0;
  int pages = 0;
  late final ScreenReaderContent content = ScreenReaderContent(
    ViewContext(configuration, TestColorTheme(), viewModel),
    linesPerPage: () {
      pages++;
      return _linesPerPage;
    },
  )..onChanged = (() => changes++);

  void type(String text) => viewModel.type(text, 'keyboard');

  /// How often it is told while [action] runs.
  int changesOf(void Function() action) {
    final before = changes;
    action();
    return changes - before;
  }
}

/// Hears where the view shall go.
class _Reveals() extends ViewEventHandler {
  final List<ViewRevealRangeRequestEvent> events = [];

  @override
  bool handleEvent(ViewEvent event) {
    if (event is ViewRevealRangeRequestEvent) {
      events.add(event);
    }
    return false;
  }
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  void testReader(
    String name,
    void Function(_Reader reader) body, {
    List<String> lines = const ['one', 'two', 'three', 'four'],
    AccessibilitySupport support = .enabled,
    int? linesPerPage = 2,
    bool hasFocus = true,
  }) => test(name, () {
    testViewModel(lines, EditorOptions(accessibilitySupport: support), (
      viewModel,
      model,
      configuration,
    ) {
      viewModel.hasFocus = hasFocus;
      final reader = _Reader(
        viewModel,
        model,
        configuration,
        linesPerPage: linesPerPage,
      );
      final content = reader.content;
      body(reader);
      content.dispose();
    });
  });

  group('the page', () {
    testReader('is the one of the cursor', (reader) {
      reader.viewModel.setSelections('test', const [Selection(4, 3, 3, 2)]);
      final page = reader.content.read()!;
      expect(page.text, 'three\nfour');
      expect((page.anchorOffset, page.cursorOffset), (8, 1));
    });

    testReader('is only the line where no more is told at once', (reader) {
      reader.viewModel.setSelections('test', const [Selection(2, 2, 2, 2)]);
      expect(reader.content.read()!.text, 'two');
    }, linesPerPage: null);

    testReader('is what was selected first', (reader) {
      reader.viewModel.setSelections('test', const [
        Selection(3, 1, 3, 1),
        Selection(1, 1, 1, 1),
      ]);
      expect(reader.content.read()!.text, 'three\nfour');
    });

    testReader('stays as it was without the focus', (reader) {
      expect(reader.content.read()!.text, 'one\ntwo\n');
      reader.viewModel.hasFocus = false;
      expect(reader.changesOf(() => reader.type('x')), 0);
      expect(reader.content.read()!.text, 'one\ntwo\n');
      expect(reader.pages, 1);
      reader.viewModel.hasFocus = true;
      expect(reader.content.read()!.text, 'xone\ntwo\n');
    });

    testReader('comes with the focus', (reader) {
      expect(reader.content.read(), isNull);
      expect(reader.changesOf(() => reader.viewModel.hasFocus = true), 1);
      expect(reader.content.read(), isNotNull);
    }, hasFocus: false);

    testReader('goes with the screen reader', (reader) {
      void listen(AccessibilitySupport support) => reader.configuration
          .updateOptions(EditorOptions(accessibilitySupport: support));
      expect(reader.content.read(), isNotNull);
      expect(reader.changesOf(() => listen(.unknown)), 1);
      expect(reader.content.read(), isNull);
      listen(.enabled);
      final page = reader.content.read();
      expect(page, isNotNull);
      // Without the focus nothing changes, as in upstream.
      reader.viewModel.hasFocus = false;
      listen(.unknown);
      expect(reader.content.read(), same(page));
      reader.viewModel.hasFocus = true;
      expect(reader.content.read(), isNull);
    });

    testReader('is left as it was when the view model is gone', (reader) {
      final page = reader.content.read();
      reader.viewModel.dispose();
      expect(reader.content.read(), same(page));
      reader.content.select(page!, 0, 1);
      expect(reader.pages, 1);
    });
  });

  group('is told', () {
    testReader('of each connection of a browser', (reader) {
      final content = reader.content;
      expect(content.inputId, 0);
      expect(reader.changesOf(() => content.inputId = 3), 1);
      expect(content.inputId, 3);
    });

    testReader('once for each change', (reader) {
      final viewModel = reader.viewModel;
      expect(reader.changesOf(() => reader.type('x')), 1);
      expect(
        reader.changesOf(
          () => viewModel.setSelections('test', const [Selection(2, 1, 3, 2)]),
        ),
        1,
      );
      expect(
        reader.changesOf(() => reader.model.setValue('other')),
        isPositive,
      );
      expect(reader.content.read()!.text, 'other');
      expect(reader.pages, 1, reason: 'a page is made only when it is read');
    });

    testReader('of a change by a program in another line', (reader) {
      reader.content.read();
      final changes = reader.changesOf(
        () => reader.model.applyEdits(const [
          SingleEditOperation(range: Range(2, 1, 2, 4), text: '2'),
        ]),
      );
      expect(changes, isPositive);
      expect(reader.content.read()!.text, 'one\n2\n');
    });

    testReader('of lines that come and go', (reader) {
      void edit(Range range, String text) => reader.model.applyEdits([
        SingleEditOperation(range: range, text: text),
      ]);
      expect(
        reader.changesOf(() => edit(const Range(1, 4, 1, 4), '\nnew')),
        isPositive,
      );
      expect(reader.content.read()!.text, 'one\nnew\n');
      expect(
        reader.changesOf(() => edit(const Range(1, 4, 2, 4), '')),
        isPositive,
      );
      expect(reader.content.read()!.text, 'one\ntwo\n');
    });

    testReader('of folded lines', (reader) {
      final changes = reader.changesOf(
        () => reader.viewModel.setHiddenAreas(const [Range(2, 1, 2, 1)]),
      );
      expect(changes, isPositive);
      expect(reader.content.read()!.text, 'one\ntwo\nthree\n');
    });

    testReader('nothing of a scroll', (reader) {
      final layout = reader.viewModel.viewLayout;
      expect(
        reader.changesOf(
          () => layout.setScrollPosition(.immediate, scrollTop: 19),
        ),
        0,
      );
      expect(layout.currentScrollTop, 19);
    });

    testReader('of an option that it reads, and of no other', (reader) {
      int changesOf(EditorOptions options) =>
          reader.changesOf(() => reader.configuration.updateOptions(options));
      expect(changesOf(EditorOptions(ariaLabel: 'Search')), 1);
      expect(changesOf(EditorOptions(ariaRequired: true)), 1);
      expect(changesOf(EditorOptions(readOnly: true)), 1);
      expect(changesOf(EditorOptions(accessibilityPageSize: 7)), 1);
      expect(changesOf(EditorOptions(glyphMargin: false)), 0);
    });

    testReader('nothing when it is gone', (reader) {
      reader.content.dispose();
      expect(reader.changesOf(() => reader.type('x')), 0);
    });
  });

  for (final AccessibilitySupport support in const [.unknown, .disabled]) {
    testReader('while nobody listens a letter costs nothing: $support', (
      reader,
    ) {
      final changes = reader.changesOf(() {
        for (var i = 0; i < 100; i++) {
          reader.type('x');
        }
        reader.viewModel.setSelections('test', const [Selection(2, 1, 3, 2)]);
        reader.model.setValue('other');
      });
      expect(changes, 0);
      expect(reader.content.read(), isNull);
      expect(reader.pages, 0);
    }, support: support);
  }

  group('the name', () {
    testReader('is one for all, or that of the option', (reader) {
      expect(reader.content.label, 'Editor content');
      reader.configuration.updateOptions(EditorOptions(ariaLabel: 'Search'));
      expect(reader.content.label, 'Search');
    });

    testReader('says that nothing can be read', (reader) {
      reader.configuration.updateOptions(EditorOptions(ariaLabel: 'Search'));
      expect(
        reader.content.label,
        'The editor is not accessible at this time.',
      );
    }, support: .disabled);

    testReader('stands while the system does not know of a reader', (reader) {
      expect(reader.content.label, 'Editor content');
    }, support: .unknown);
  });

  testReader('says what can be done', (reader) {
    expect(
      (reader.content.isReadOnly, reader.content.isRequired),
      (false, false),
    );
    reader.configuration.updateOptions(
      EditorOptions(readOnly: true, ariaRequired: true),
    );
    expect(
      (reader.content.isReadOnly, reader.content.isRequired),
      (true, true),
    );
  });

  group('a selection by the screen reader', () {
    late ScreenReaderPage page;

    testReader('is that of the editor, and shown', (reader) {
      final viewModel = reader.viewModel;
      final reasons = <CursorChangeReason>[];
      viewModel.setSelections('test', const [
        Selection(4, 1, 4, 1),
        Selection(1, 1, 1, 1),
      ]);
      final listener = viewModel.onEvent.listen((event) {
        if (event is CursorStateChangedEvent) {
          reasons.add(event.reason);
        }
      });
      page = reader.content.read()!;
      reader.content.select(page, 8, 1);
      listener.dispose();
      expect(viewModel.selections, const [Selection(4, 3, 3, 2)]);
      expect(reasons, [CursorChangeReason.explicit]);
      expect(reader.content.read()!.cursorOffset, 1);
    });

    testReader('asks the view to show it', (reader) {
      final asked = _Reveals();
      final context = ViewContext(
        reader.configuration,
        TestColorTheme(),
        reader.viewModel,
      )..addEventHandler(asked);
      page = reader.content.read()!;
      reader.content.select(page, 5, 5);
      context.removeEventHandler(asked);
      asked.dispose();
      final event = asked.events.single;
      expect(event.range, const Range(2, 2, 2, 2));
      expect(event.revealsHorizontally, isTrue);
    });

    testReader('ends the step to undo', (reader) {
      reader.type('a');
      page = reader.content.read()!;
      reader.content.select(page, 1, 1);
      reader.type('b');
      reader.model.undo();
      expect(reader.model.getLineContent(1), 'aone');
    });

    testReader('of another text does nothing', (reader) {
      page = reader.content.read()!;
      reader.type('x');
      reader.content.select(page, 0, 3);
      expect(reader.viewModel.selection, const Selection(1, 2, 1, 2));
    });

    testReader('of a page elsewhere does nothing, with the same text', (
      reader,
    ) {
      page = reader.content.read()!;
      reader.viewModel.setSelections('test', const [Selection(3, 1, 3, 1)]);
      expect(reader.content.read()!.text, page.text);
      reader.content.select(page, 0, 3);
      expect(reader.viewModel.selection, const Selection(3, 1, 3, 1));
    }, lines: const ['same', 'line', 'same', 'line', '']);

    testReader('of a page with another end does nothing', (reader) {
      final viewModel = reader.viewModel
        ..setSelections('test', const [Selection(1, 1, 9, 1)]);
      page = reader.content.read()!;
      const longer = Selection(1, 1, 21, 1);
      viewModel.setSelections('test', const [longer]);
      expect(reader.content.read()!.text, page.text);
      reader.content.select(page, page.text.length, page.text.length);
      expect(viewModel.selection, longer);
    }, lines: List.filled(40, 'x'));

    testReader('does nothing without the focus or a reader', (reader) {
      page = reader.content.read()!;
      reader.viewModel.hasFocus = false;
      reader.content.select(page, 0, 3);
      expect(reader.viewModel.selection, const Selection(1, 1, 1, 1));
      reader.viewModel.hasFocus = true;
      reader.configuration.updateOptions(
        EditorOptions(accessibilitySupport: .disabled),
      );
      reader.content.select(page, 0, 3);
      expect(reader.viewModel.selection, const Selection(1, 1, 1, 1));
    });
  });
}
