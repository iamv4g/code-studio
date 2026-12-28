// Upstream: src/vs/editor/test/browser/viewModel/viewModelImpl.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../../../../platform/theme/test/common/test_theme_service.dart';
import '../../common/modes/test_language_configuration_service.dart';
import '../../common/test_text_model.dart';
import '../../common/test_tokenization_support.dart';
import '../config/test_configuration.dart';
import 'test_view_model.dart';

const _kUsualText = ['', 'line2', 'line3', 'line4', ''];

SingleEditOperation _edit(Range range, String? text) =>
    SingleEditOperation(range: range, text: text);

class _Handler(final void Function() _callback) extends ViewEventHandler {
  @override
  void handleEvents(List<ViewEvent> events) => _callback();
}

void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();

  void testLines(
    List<String> text,
    void Function(ViewModel viewModel, TextModel model) callback,
  ) => testViewModel(
    text,
    EditorOptions(),
    (viewModel, model, _) => callback(viewModel, model),
  );

  group('ViewModel', () {
    test(
      "issue #21073: SplitLinesCollection: attempt to access a 'newer' model",
      () {
        testViewModel([''], EditorOptions(lineNumbersMinChars: 1), (
          viewModel,
          model,
          _,
        ) {
          expect(viewModel.lineCount, 1);
          viewModel.setViewport(1);
          model.applyEdits([
            _edit(
              const Range(1, 1, 1, 1),
              [for (var i = 1; i <= 10; i++) 'line${'$i'.padLeft(2, '0')}']
                  .join('\n'),
            ),
          ]);
          expect(viewModel.lineCount, 10);
        });
      },
    );

    test(
      "issue #44805: SplitLinesCollection: attempt to access a 'newer' model",
      () {
        testLines([''], (viewModel, model) {
          expect(viewModel.lineCount, 1);
          for (final text in ['\ninsert1', '\ninsert2', '\ninsert3']) {
            model.pushEditOperations([], [
              _edit(const Range(1, 1, 1, 1), text),
            ], (_) => []);
          }

          final viewLineCount = [viewModel.lineCount];
          // Access the view model
          final eventHandler = _Handler(
            () => viewLineCount.add(viewModel.lineCount),
          );
          viewModel.addViewEventHandler(eventHandler);
          model.undo();
          viewLineCount.add(viewModel.lineCount);

          expect(viewLineCount, [4, 1, 1, 1, 1]);

          viewModel.removeViewEventHandler(eventHandler);
          eventHandler.dispose();
        });
      },
    );

    test('view models react first to model changes', () {
      final model = createTextModel('Hello\nworld');
      final languageConfigurations = store.add(
        TestLanguageConfigurationService(),
      );
      final themes = store.add(TestThemeService());
      ViewModel create(int editorId) => createTestViewModel(
        model,
        store.add(TestConfiguration(EditorOptions())),
        editorId: editorId,
        languageConfigurationService: languageConfigurations,
        themeService: themes,
      );
      final first = create(1);
      final second = create(2);

      // Add a nasty listener which modifies the model during the model change
      // event
      var isFirst = true;
      store.add(
        first.onEvent.listen((event) {
          if (event is OutgoingModelContentChangedEvent && isFirst) {
            isFirst = false;
            // delete the \n
            model.applyEdits([_edit(const Range(1, 6, 2, 1), '')]);
          }
        }),
      );

      model.applyEdits([_edit(const Range(2, 6, 2, 6), '!')]);

      expect(isFirst, isFalse);
      expect([first.lineCount, second.lineCount], [1, 1]);
      expect(second.getLineContent(1), 'Helloworld!');

      first.dispose();
      second.dispose();
      model.dispose();
    });

    test('what follows the text hears of a change before the view does', () {
      testLines(['one', 'two'], (viewModel, model) {
        final log = <String>[];
        final handler = _Handler(() => log.add('view'));
        viewModel.addViewEventHandler(handler);
        final subscriptions = [
          viewModel.onDidFollowText.listen((event) {
            // The lines of the view are already those of the new text.
            log.add('${event.changes.single.text} ${viewModel.lineCount}');
          }),
          model.onDidChangeContent.listen((_) => log.add('model')),
        ];
        model.applyEdits(const [
          SingleEditOperation(range: Range(1, 1, 1, 1), text: 'a\nb'),
        ]);
        expect(log.first, 'a\nb 3');
        expect(log.where((it) => it == 'a\nb 3'), hasLength(1));
        expect(log, containsAllInOrder(['a\nb 3', 'view', 'model']));

        log.clear();
        model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 1),
            options: ModelDecorationOptions(
              description: 'test',
              showIfCollapsed: true,
              after: const InjectedTextOptions(content: 'x'),
            ),
          ),
        ]);
        expect(log.toSet(), {'view'}, reason: 'the text is the same');
        for (final subscription in subscriptions) {
          subscription.dispose();
        }
        viewModel.removeViewEventHandler(handler);
        handler.dispose();
      });
    });

    test('issue #44805: No visible lines via API call', () {
      testLines(['line1', 'line2', 'line3'], (viewModel, model) {
        expect(viewModel.lineCount, 3);
        viewModel.setHiddenAreas([const Range(1, 1, 3, 1)]);
        // All lines are shown then.
        expect(viewModel.visibleRanges, [const Range(1, 1, 3, 6)]);
      });
    });

    test('issue #44805: No visible lines via undoing', () {
      testLines([''], (viewModel, model) {
        expect(viewModel.lineCount, 1);
        model.pushEditOperations([], [
          _edit(const Range(1, 1, 1, 1), 'line1\nline2\nline3'),
        ], (_) => []);
        viewModel.setHiddenAreas([const Range(1, 1, 1, 1)]);
        expect(viewModel.lineCount, 2);

        model.undo();
        expect(viewModel.visibleRanges, [const Range(1, 1, 1, 1)]);
      });
    });

    void expectCopied(
      List<Range> ranges,
      List<String> expected, {
      required bool emptySelectionClipboard,
    }) => testLines(_kUsualText, (viewModel, model) {
      final copied = viewModel.getPlainTextToCopy(
        ranges,
        emptySelectionClipboard: emptySelectionClipboard,
        forceCrlf: false,
      );
      expect([for (final (range: _, :text) in copied) text], expected);
    });

    test(
      'getPlainTextToCopy 0/1',
      () => expectCopied(
        [const Range(2, 2, 2, 2)],
        [],
        emptySelectionClipboard: false,
      ),
    );
    test(
      'getPlainTextToCopy 0/1 - emptySelectionClipboard',
      () => expectCopied(
        [const Range(2, 2, 2, 2)],
        ['line2\n'],
        emptySelectionClipboard: true,
      ),
    );
    test(
      'getPlainTextToCopy 1/1',
      () => expectCopied(
        [const Range(2, 2, 2, 6)],
        ['ine2'],
        emptySelectionClipboard: false,
      ),
    );
    test(
      'getPlainTextToCopy 1/1 - emptySelectionClipboard',
      () => expectCopied(
        [const Range(2, 2, 2, 6)],
        ['ine2'],
        emptySelectionClipboard: true,
      ),
    );
    test(
      'getPlainTextToCopy 0/2',
      () => expectCopied(
        [const Range(2, 2, 2, 2), const Range(3, 2, 3, 2)],
        [],
        emptySelectionClipboard: false,
      ),
    );
    test(
      'getPlainTextToCopy 0/2 - emptySelectionClipboard',
      () => expectCopied(
        [const Range(2, 2, 2, 2), const Range(3, 2, 3, 2)],
        ['line2\n', 'line3\n'],
        emptySelectionClipboard: true,
      ),
    );
    // Pasting with "editor.multiCursorPaste": "full" gives each cursor one of
    // these texts.
    test(
      'issue #256039: getPlainTextToCopy with multiple cursors and empty selections should return array',
      () => expectCopied(
        [const Range(2, 1, 2, 1), const Range(3, 1, 3, 1)],
        ['line2\n', 'line3\n'],
        emptySelectionClipboard: true,
      ),
    );
    test(
      'getPlainTextToCopy 1/2',
      () => expectCopied(
        [const Range(2, 2, 2, 6), const Range(3, 2, 3, 2)],
        ['ine2'],
        emptySelectionClipboard: false,
      ),
    );
    test(
      'getPlainTextToCopy 1/2 - emptySelectionClipboard',
      () => expectCopied(
        [const Range(2, 2, 2, 6), const Range(3, 2, 3, 2)],
        ['ine2', 'line3\n'],
        emptySelectionClipboard: true,
      ),
    );
    test(
      'getPlainTextToCopy 2/2',
      () => expectCopied(
        [const Range(2, 2, 2, 6), const Range(3, 2, 3, 6)],
        ['ine2', 'ine3'],
        emptySelectionClipboard: false,
      ),
    );
    test(
      'getPlainTextToCopy 2/2 reversed',
      () => expectCopied(
        [const Range(3, 2, 3, 6), const Range(2, 2, 2, 6)],
        ['ine2', 'ine3'],
        emptySelectionClipboard: false,
      ),
    );
    test(
      'getPlainTextToCopy 0/3 - emptySelectionClipboard',
      () => expectCopied(
        [
          const Range(2, 2, 2, 2),
          const Range(2, 3, 2, 3),
          const Range(3, 2, 3, 2),
        ],
        ['line2\n', 'line3\n'],
        emptySelectionClipboard: true,
      ),
    );

    test('issue #22688 - always use CRLF for clipboard on Windows', () {
      testLines(_kUsualText, (viewModel, model) {
        model.setEol(.lf);
        expect(
          viewModel.getPlainTextToCopy(
            [const Range(2, 1, 5, 1)],
            emptySelectionClipboard: true,
            forceCrlf: true,
          ),
          [
            (
              range: const Range(2, 1, 5, 1),
              text: 'line2\r\nline3\r\nline4\r\n',
            ),
          ],
        );
      });
    });

    test('issue #40926: Incorrect spacing when inserting new line after multiple folded blocks of code', () {
      testLines(
        [
          'foo = {',
          for (var i = 0; i < 3; i++) ...[
            '    foobar: function() {',
            '        this.foobar();',
            '    },',
          ],
          '}',
        ],
        (viewModel, model) {
          viewModel.setHiddenAreas(const [
            Range(3, 1, 3, 1),
            Range(6, 1, 6, 1),
            Range(9, 1, 9, 1),
          ]);
          model.applyEdits([
            _edit(const Range(4, 7, 4, 7), '\n    '),
            _edit(const Range(7, 7, 7, 7), '\n    '),
            _edit(const Range(10, 7, 10, 7), '\n    '),
          ]);
          expect(viewModel.lineCount, 11);
        },
      );
    });

    test('injected text between the two characters of a line ending, '
        'not in upstream', () {
      testLines(['abc', 'def'], (viewModel, model) {
        model
          ..setEol(.crlf)
          ..deltaDecorations([], [
            for (final content in ['one', 'two'])
              ModelDeltaDecoration(
                range: const Range(1, 1, 1, 3),
                options: ModelDecorationOptions(
                  description: 'test',
                  after: InjectedTextOptions(content: content),
                ),
              ),
          ])
          // The end of both stays 2 characters behind the start, behind `\r`.
          ..applyEdits([_edit(const Range(1, 1, 1, 4), 'x\n')]);
        expect([
          for (final it in model.getInjectedTextDecorations()) it.range,
        ], everyElement(const Range(1, 1, 1, 3)));
        expect(model.getLineContent(1), 'x');

        const all = Range(1, 1, 3, 4);
        void expectLines(List<String> expected) {
          expect(viewModel.lineCount, expected.length);
          for (final (index, content) in expected.indexed) {
            final line = index + 1;
            expect(viewModel.getLineContent(line), content);
            expect(viewModel.getLineLength(line), content.length);
            expect(
              viewModel
                  .getViewportViewLineRenderingData(all, line)
                  .line
                  .content,
              content,
            );
          }
        }

        expectLines(['xonetwo', '', 'def']);
        // An edit of the line moves the end into the text again.
        model.applyEdits([_edit(const Range(1, 2, 2, 1), '')]);
        expect([
          for (final it in model.getInjectedTextDecorations()) it.range,
        ], everyElement(const Range(1, 1, 1, 2)));
        expectLines(['xonetwo', 'def']);
      });
    });

    test('normalizePosition with multiple touching injected text', () {
      testLines(['just some text'], (viewModel, model) {
        model.deltaDecorations([], [
          for (final content in ['bar', 'bz'])
            ModelDeltaDecoration(
              range: const Range(1, 8, 1, 8),
              options: ModelDecorationOptions(
                description: 'test',
                before: InjectedTextOptions(content: content),
                showIfCollapsed: true,
              ),
            ),
        ]);

        // just sobarbzme text

        List<int> normalize(PositionAffinity affinity) => [
          for (final column in [8, 9, 11, 12, 13])
            viewModel.normalizePosition(Position(1, column), affinity).column,
        ];
        expect(normalize(.none), [8, 8, 11, 11, 13]);
        expect(normalize(.left), [8, 8, 8, 8, 8]);
        expect(normalize(.right), [13, 13, 13, 13, 13]);
      });
    });

    test('issue #193262: Incorrect implementation of modifyPosition', () {
      testViewModel(
        ['just some text'],
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 5),
        (viewModel, model, _) => expect(
          viewModel.modifyPosition(const Position(3, 2), -1),
          const Position(3, 1),
        ),
      );
    });

    group('hidden areas must always leave at least one visible line', () {
      List<String> lines(int count) => [
        for (var i = 1; i <= count; i++) 'line$i',
      ];

      void hide(ViewModel viewModel, List<(int, int)> ranges, int visible) {
        viewModel.setHiddenAreas([
          for (final (from, to) in ranges) Range(from, 1, to, 1),
        ]);
        expect(viewModel.lineCount, visible);
      }

      test(
        'replacing the only visible line content does not make it hidden',
        () {
          testLines(lines(3), (viewModel, model) {
            // Hide lines 1 and 3, leaving only line 2 visible
            hide(viewModel, [(1, 1), (3, 3)], 1);

            // Replace line 2 content entirely
            model.applyEdits([_edit(const Range(2, 1, 2, 6), 'new content')]);
            expect(viewModel.lineCount, greaterThanOrEqualTo(1));
          });
        },
      );

      test('deleting the only visible line when it is the last line', () {
        testLines(lines(3), (viewModel, model) {
          // Hide lines 1-2, leaving only line 3 visible
          hide(viewModel, [(1, 2)], 1);

          // Delete line 3 by merging it into line 2
          model.applyEdits([_edit(const Range(2, 6, 3, 6), null)]);
          expect(viewModel.lineCount, greaterThanOrEqualTo(1));
        });
      });

      test('deleting the only visible line when it is in the middle', () {
        testLines(lines(5), (viewModel, model) {
          // Hide lines 1-2 and 4-5, leaving only line 3 visible
          hide(viewModel, [(1, 2), (4, 5)], 1);

          // Delete line 3 by merging adjacent lines
          model.applyEdits([_edit(const Range(2, 6, 4, 1), null)]);
          expect(viewModel.lineCount, greaterThanOrEqualTo(1));
        });
      });

      test('undo that removes the only visible line', () {
        testLines(['line1'], (viewModel, model) {
          expect(viewModel.lineCount, 1);

          // Insert lines to create content
          model.pushEditOperations([], [
            _edit(const Range(1, 6, 1, 6), '\nline2\nline3\nline4\nline5'),
          ], (_) => []);
          expect(viewModel.lineCount, 5);

          // Hide lines 1-2 and 4-5, leaving only line 3 visible
          hide(viewModel, [(1, 2), (4, 5)], 1);

          // Undo collapses back to 1 line, but hidden area decorations may grow
          model.undo();
          expect(viewModel.lineCount, greaterThanOrEqualTo(1));
        });
      });

      test('deleting the only visible line between two hidden areas leaves all lines hidden', () {
        testLines(lines(8), (viewModel, model) {
          expect(viewModel.lineCount, 8);

          // Hide lines 1-5 and 7-8, leaving only line 6 visible
          hide(viewModel, [(1, 5), (7, 8)], 1);

          // Delete lines 6, 7, 8 — the only visible line plus some hidden ones
          model.applyEdits([_edit(const Range(6, 1, 8, 5), null)]);

          // The view model must still have at least one visible line
          expect(viewModel.lineCount, greaterThanOrEqualTo(1));
        });
      });

      test('multiple visible lines deleted leaving only hidden lines', () {
        testLines(
          ['hidden1', 'hidden2', 'visible1', 'visible2', 'hidden3', 'hidden4'],
          (viewModel, model) {
            hide(viewModel, [(1, 2), (5, 6)], 2);

            // Delete visible lines 3 and 4
            model.applyEdits([_edit(const Range(2, 8, 5, 1), null)]);
            expect(viewModel.lineCount, greaterThanOrEqualTo(1));
          },
        );
      });

      test('hidden areas from multiple sources that overlap produce valid merged result', () {
        testLines(lines(10), (viewModel, model) {
          viewModel
            ..setHiddenAreas([const Range(1, 1, 8, 1)], source: 'sourceA')
            ..setHiddenAreas(const [
              Range(2, 1, 3, 1),
              Range(5, 1, 6, 1),
              Range(8, 1, 9, 1),
            ], source: 'sourceB');

          expect(
            viewModel.lineCount,
            1,
            reason: 'only line 10 should be visible',
          );
          // Not overlapping, and sorted
          expect(viewModel.hiddenAreas, [const Range(1, 1, 9, 1)]);
        });
      });

      test('tab size change with drifted hidden area decorations must not leave 0 visible lines', () {
        testLines(lines(3), (viewModel, model) {
          // Hide lines 1-2, leaving only line 3 visible.
          hide(viewModel, [(1, 2)], 1);

          // Insert at the end edge of the hidden area decoration, which grows.
          model
            ..applyEdits([_edit(const Range(2, 1, 2, 1), 'x\n')])
            // Insert again to push decoration further
            ..applyEdits([_edit(const Range(3, 1, 3, 1), 'y\n')])
            // Delete lines 4-5 to collapse back, making decoration cover
            // everything
            ..applyEdits([_edit(const Range(4, 1, 5, 6), '')])
            // It makes all lines anew.
            ..updateOptions(tabSize: 8);
          expect(viewModel.lineCount, greaterThanOrEqualTo(1));
        });
      });
    });
  });

  group('not in upstream', () {
    test('tells that it is disposed', () {
      late ViewModel disposed;
      testViewModel(['a'], EditorOptions(), (viewModel, _, _) {
        expect(viewModel.isDisposed, isFalse);
        disposed = viewModel;
      });
      expect(disposed.isDisposed, isTrue);
    });

    /// The names of all events and what the view sees of the text, for what
    /// [change] does.
    List<String> eventsOf(ViewModel viewModel, void Function() change) {
      final log = <String>[];
      final handler = _Recorder(log);
      viewModel.addViewEventHandler(handler);
      final subscription = viewModel.onEvent.listen(
        (event) => log.add('> ${_nameOf(event)}'),
      );
      change();
      subscription.dispose();
      viewModel.removeViewEventHandler(handler);
      handler.dispose();
      return log;
    }

    List<String> contents(ViewModel viewModel) => [
      for (var line = 1; line <= viewModel.lineCount; line++)
        viewModel.getLineContent(line),
    ];

    final manyLines = [for (var i = 1; i <= 50; i++) '$i'];

    test('the view and others hear of the focus and of compositions', () {
      testLines([''], (viewModel, _) {
        expect(viewModel.hasWidgetFocus, isFalse);
        final events = <Object>[];
        final subscription = viewModel.onEvent.listen(events.add);
        final log = eventsOf(
          viewModel,
          () => viewModel
            ..hasFocus = true
            ..hasWidgetFocus = true
            ..onCompositionStart()
            ..onCompositionEnd()
            ..hasWidgetFocus = false
            ..hasFocus = false,
        );
        subscription.dispose();
        expect(log, [
          'ViewFocusChanged true',
          '> FocusChanged',
          '> WidgetFocusChanged',
          'ViewCompositionStart',
          'ViewCompositionEnd',
          '> WidgetFocusChanged',
          'ViewFocusChanged false',
          '> FocusChanged',
        ]);
        expect(
          [
            for (final event in events)
              switch (event) {
                FocusChangedEvent(:final oldHasFocus, :final hasFocus) ||
                WidgetFocusChangedEvent(
                  :final oldHasFocus,
                  :final hasFocus,
                ) => (oldHasFocus, hasFocus),
                _ => null,
              },
          ],
          [(false, true), (false, true), (true, false), (true, false)],
        );
      });
    });

    test('a batch sends its events at its end', () {
      testLines(['abc'], (viewModel, _) {
        late List<String> inside;
        final log = <String>[];
        final handler = _Recorder(log);
        viewModel
          ..addViewEventHandler(handler)
          ..batchEvents(() {
            viewModel
              ..onCompositionStart()
              ..setSelections('test', const [Selection(1, 2, 1, 2)]);
            inside = [...log];
          })
          ..removeViewEventHandler(handler);
        handler.dispose();
        expect(inside, isEmpty);
        expect(log, ['ViewCompositionStart', 'ViewCursorStateChanged']);
      });
    });

    test('the theme and the colors of the tokens go to the view', () {
      final themes = store.add(TestThemeService());
      final model = createTextModel('');
      final viewModel = createTestViewModel(
        model,
        store.add(TestConfiguration(EditorOptions())),
        languageConfigurationService: store
            .add<TestLanguageConfigurationService>(
              TestLanguageConfigurationService(),
            ),
        themeService: themes,
      );
      expect(eventsOf(viewModel, () => themes.setTheme(TestColorTheme())), [
        'ViewThemeChanged',
      ]);
      expect(
        eventsOf(
          viewModel,
          () => tokenizationRegistry.handleChange(const ['a']),
        ),
        isEmpty,
      );
      expect(
        eventsOf(
          viewModel,
          () => tokenizationRegistry.setColorMap([
            EditorColor.fromHex('#000000'),
            EditorColor.fromHex('#ffffff'),
          ]),
        ),
        ['ViewTokensColorsChanged'],
      );
      viewModel.dispose();
      // It does not listen any more.
      themes.setTheme(TestColorTheme());
      model.dispose();
    });

    test('a language and its settings are used at once', () {
      final configurations = store.add(TestLanguageConfigurationService());
      final model = createTextModel(
        '',
        languageConfigurationService: configurations,
      );
      final viewModel = createTestViewModel(
        model,
        store.add(TestConfiguration(EditorOptions())),
        languageConfigurationService: configurations,
        themeService: store.add<TestThemeService>(TestThemeService()),
      );
      expect(
        eventsOf(
          viewModel,
          () => store.add(
            configurations.register(
              'plaintext',
              const LanguageConfiguration(
                surroundingPairs: [AutoClosingPair(open: '<', close: '>')],
              ),
            ),
          ),
        ),
        [
          'ViewLanguageConfiguration',
          '> OutgoingModelLanguageConfigurationChanged',
        ],
      );
      expect(viewModel.cursorConfig.surroundingPairs, {'<': '>'});

      // The view hears of the settings before the cursors have them.
      late Map<String, String> before;
      final handler = _Handler(
        () => before = viewModel.cursorConfig.surroundingPairs,
      );
      viewModel.addViewEventHandler(handler);
      store.add(
        configurations.register(
          'plaintext',
          const LanguageConfiguration(
            surroundingPairs: [AutoClosingPair(open: '«', close: '»')],
          ),
        ),
      );
      viewModel.removeViewEventHandler(handler);
      handler.dispose();
      expect(before, {'<': '>'});
      expect(viewModel.cursorConfig.surroundingPairs, isNot(before));
      final log = eventsOf(viewModel, () => model.setLanguage('other'));
      expect(log, contains('> OutgoingModelLanguageChanged'));
      expect(viewModel.cursorConfig.surroundingPairs, isEmpty);
      viewModel.dispose();
      model.dispose();
    });

    group('options that change', () {
      test('wrap the lines anew', () {
        testViewModel(['abcdefgh', 'x'], EditorOptions(), (
          viewModel,
          model,
          configuration,
        ) {
          expect(viewModel.lineCount, 2);
          expect(
            eventsOf(
              viewModel,
              () => configuration.updateOptions(
                EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 3),
              ),
            ),
            [
              'ViewFlushed',
              'ViewLineMappingChanged',
              'ViewDecorationsChanged all',
              'ViewConfigurationChanged',
              'ViewScrollChanged',
              '> ScrollChanged',
              '> ContentSizeChanged',
            ],
          );
          expect(contents(viewModel), ['abc', 'def', 'gh', 'x']);
          expect(viewModel.viewLayout.getVerticalOffsetForLineNumber(4), 57);
        });
      });

      test('read the decorations again', () {
        testViewModel(['a'], EditorOptions(renderValidationDecorations: .on), (
          viewModel,
          model,
          configuration,
        ) {
          const line = Range(1, 1, 1, 2);
          model.deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: line,
              options: ModelDecorationOptions(
                description: 'error',
                className: 'squiggly-error',
              ),
            ),
          ]);
          int countErrors() => viewModel
              .getDecorationsInViewport(line)
              .where((decoration) => decoration.options.description == 'error')
              .length;
          void expectCount(int count, EditorOptions options) {
            expect(
              eventsOf(viewModel, () => configuration.updateOptions(options)),
              ['ViewDecorationsChanged all', 'ViewConfigurationChanged'],
            );
            expect(countErrors(), count);
          }

          expect(countErrors(), 1);
          expectCount(1, EditorOptions(renderValidationDecorations: .editable));
          expectCount(0, EditorOptions(readOnly: true));
          expectCount(1, EditorOptions(renderValidationDecorations: .on));
          expectCount(0, EditorOptions(renderValidationDecorations: .off));
          expect(
            eventsOf(
              viewModel,
              () => configuration.updateOptions(
                EditorOptions(cursorSurroundingLines: 3),
              ),
            ),
            ['ViewConfigurationChanged'],
          );
        });
      });

      test('apply to the fonts of the decorations that were read', () {
        testViewModel(['ab'], EditorOptions(), (
          viewModel,
          model,
          configuration,
        ) {
          const line = Range(1, 1, 1, 3);
          model.deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: line,
              options: ModelDecorationOptions(
                description: 'large',
                inlineClassName: 'large',
                fontSize: '30px',
              ),
            ),
          ]);
          bool hasVariableFonts() => viewModel
              .getViewportViewLineRenderingData(line, 1)
              .hasVariableFonts;
          expect(hasVariableFonts(), isTrue);
          expect(
            eventsOf(
              viewModel,
              () => configuration.updateOptions(
                EditorOptions(allowVariableFonts: false),
              ),
            ),
            ['ViewDecorationsChanged all', 'ViewConfigurationChanged'],
          );
          expect(hasVariableFonts(), isFalse);
          configuration.updateOptions(EditorOptions(allowVariableFonts: true));
          expect(hasVariableFonts(), isTrue);
        });
      });

      test('reach the cursors', () {
        testViewModel([''], EditorOptions(), (viewModel, _, configuration) {
          expect(viewModel.cursorConfig.readOnly, isFalse);
          configuration.updateOptions(EditorOptions(readOnly: true));
          expect(viewModel.cursorConfig.readOnly, isTrue);
          expect(
            eventsOf(viewModel, () => viewModel.type('x', kKeyboardSource)),
            ['> ReadOnlyEditAttempt'],
          );
        });
      });

      test('change the heights of the lines', () {
        testViewModel(['a', 'b', 'c'], EditorOptions(), (
          viewModel,
          model,
          configuration,
        ) {
          model.deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: const Range(2, 1, 2, 1),
              options: ModelDecorationOptions(
                description: 'high',
                lineHeight: 2,
              ),
            ),
          ]);
          List<int> heights() => [
            for (var line = 1; line <= 3; line++)
              viewModel.viewLayout.getLineHeightForLineNumber(line),
          ];
          expect(heights(), [19, 38, 19]);
          // It is a multiple of the usual height.
          configuration.lineHeight = 10;
          expect(heights(), [10, 20, 10]);
          configuration.updateOptions(
            EditorOptions(allowVariableLineHeights: false),
          );
          expect(heights(), [10, 10, 10]);
          // No line is asked for its height then.
          model.applyEdits([_edit(const Range(1, 1, 1, 1), '\n')]);
          expect(heights(), [10, 10, 10]);
          configuration.updateOptions(
            EditorOptions(allowVariableLineHeights: true),
          );
          expect(viewModel.lineCount, 4);
          expect(viewModel.viewLayout.getVerticalOffsetForLineNumber(4), 40);
        });
      });

      test('the size of a tab', () {
        testViewModel(['\ta'], EditorOptions(), (viewModel, model, _) {
          expect(eventsOf(viewModel, () => model.updateOptions(tabSize: 7)), [
            'ViewFlushed',
            'ViewLineMappingChanged',
            'ViewDecorationsChanged all',
            '> OutgoingModelOptionsChanged',
          ]);
          expect(viewModel.cursorConfig.tabSize, 7);
          expect(
            eventsOf(viewModel, () => model.updateOptions(insertSpaces: false)),
            ['> OutgoingModelOptionsChanged'],
          );
          expect(viewModel.cursorConfig.insertSpaces, isFalse);
        });
      });
    });

    test('the lines are wrapped with the options and by their strategy', () {
      final log = <String>[];
      final model = createTextModel('漢');
      final configuration = store.add(TestConfiguration(EditorOptions()));
      final viewModel = createTestViewModel(
        model,
        configuration,
        languageConfigurationService: store
            .add<TestLanguageConfigurationService>(
              TestLanguageConfigurationService(),
            ),
        themeService: store.add<TestThemeService>(TestThemeService()),
        advancedLineBreaks: _LineBreaks('advanced', log),
        simpleLineBreaks: _LineBreaks('simple', log),
      );
      void expectLog(EditorOptions options, String expected) {
        log.clear();
        configuration.updateOptions(options);
        expect(log, [expected]);
      }

      expectLog(EditorOptions(wordWrap: .on), 'simple');
      expectLog(EditorOptions(wrappingStrategy: .advanced), 'advanced');
      expectLog(
        EditorOptions(wrapOnEscapedLineFeeds: true),
        'advanced lineFeeds',
      );
      expectLog(
        EditorOptions(fullwidthCharacterWidth: .twoCells),
        'advanced lineFeeds twoCells',
      );
      expectLog(
        EditorOptions(wrappingStrategy: .simple),
        'simple lineFeeds twoCells',
      );
      viewModel.dispose();
      model.dispose();
    });

    test('changes of the cursors go through the function of the editor', () {
      var count = 0;
      final model = createTextModel('abc');
      final viewModel = createTestViewModel(
        model,
        store.add(TestConfiguration(EditorOptions())),
        languageConfigurationService: store
            .add<TestLanguageConfigurationService>(
              TestLanguageConfigurationService(),
            ),
        themeService: store.add<TestThemeService>(TestThemeService()),
        batchChanges: <T>(change) {
          count++;
          return change();
        },
      );
      viewModel.type('x', kKeyboardSource);
      expect(count, 1);
      viewModel.setSelections('test', const [Selection(1, 1, 1, 1)]);
      expect(count, 2);
      viewModel.batchEvents(() {});
      expect(count, 3);
      viewModel.dispose();
      model.dispose();
    });

    group('the number of lines', () {
      late _CountingConfiguration configuration;
      late TextModel model;
      late ViewModel viewModel;

      setUp(() {
        configuration = _CountingConfiguration(EditorOptions());
        model = createTextModel('abcd\n\te\nf');
        viewModel = createTestViewModel(
          model,
          configuration,
          languageConfigurationService: store
              .add<TestLanguageConfigurationService>(
                TestLanguageConfigurationService(),
              ),
          themeService: store.add<TestThemeService>(TestThemeService()),
        );
      });

      tearDown(() {
        model.dispose();
        configuration.dispose();
      });

      test('is told after a change of how the text is shown', () async {
        Future<void> expectCount(int count) async {
          expect(configuration.counts, isEmpty);
          await Future<void>.delayed(const Duration(milliseconds: 5));
          expect(configuration.counts, [count]);
          configuration.counts.clear();
        }

        expect(configuration.counts, [3]);
        configuration.counts.clear();
        viewModel.setHiddenAreas(const [Range(3, 1, 3, 1)]);
        await expectCount(2);
        configuration.updateOptions(
          EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 3),
        );
        await expectCount(4);
        model.updateOptions(tabSize: 1);
        await expectCount(3);
        viewModel.dispose();
      });

      test(
        'is not told any more by a view model that is disposed of',
        () async {
          viewModel
            ..setHiddenAreas(const [Range(3, 1, 3, 1)])
            ..setViewport(1);
          configuration.counts.clear();
          expect(model.getAllDecorations(), isNotEmpty);
          viewModel.dispose();
          // Neither hidden lines nor the first line of the view are left.
          expect(model.getAllDecorations(), isEmpty);
          model.setValue('a');
          await Future<void>.delayed(const Duration(milliseconds: 5));
          expect(configuration.counts, isEmpty);
        },
      );
    });

    test('a very large text is shown as it is', () {
      testViewModel(
        ['${'x' * 50}\n' * 300001],
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 10),
        (viewModel, model, configuration) {
          expect(model.isTooLargeForTokenization, isTrue);
          expect(viewModel.lineCount, model.lineCount);
          model.deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: const Range(2, 1, 2, 1),
              options: ModelDecorationOptions(
                description: 'high',
                lineHeight: 2,
              ),
            ),
          ]);
          final layout = viewModel.viewLayout;
          expect(layout.getVerticalOffsetForLineNumber(3), 19 * 3);
          configuration.lineHeight = 10;
          expect(layout.getVerticalOffsetForLineNumber(3), 10 * 3);

          final events = <ViewEvent>[];
          final handler = _Keeper(events);
          viewModel.addViewEventHandler(handler);
          model.updateOptions(insertSpaces: false);
          expect(events, isEmpty);
          model.updateOptions(tabSize: 7);
          expect(
            events.whereType<ViewLinesChangedEvent>().map(
              (it) => (it.fromLineNumber, it.count),
            ),
            [(1, 300002)],
          );
          viewModel.removeViewEventHandler(handler);
          handler.dispose();
        },
      );
    });

    test('a font that was not measured has lines without a height', () {
      testViewModel(['a', 'b'], EditorOptions(), (
        viewModel,
        model,
        configuration,
      ) {
        configuration.lineHeight = 0;
        model.applyEdits([_edit(const Range(1, 1, 1, 1), 'x\n')]);
        expect(viewModel.visibleRanges, isNotEmpty);
        expect(viewModel.visibleRangesPlusViewportAboveBelow, [
          const Range(1, 1, 3, 2),
        ]);
      });
    });

    test('the lines of the view and the guides of their indentation', () {
      testLines(['a', '\tb', '\t\tc', '\td', 'e'], (viewModel, _) {
        viewModel.setHiddenAreas(const [Range(1, 1, 1, 1)]);
        expect(viewModel.getLinesIndentGuides(1, 3), [1, 2, 1]);
        expect(viewModel.getLinesIndentGuides(2, 2), [2]);
        expect(
          [
            for (final line in viewModel.getViewLinesData(2, 4, [
              true,
              false,
              true,
            ]))
              line?.content,
          ],
          ['\t\tc', null, 'e'],
        );
      });
    });

    test('the guide of the indentation at a line ends with the view', () {
      testLines(['a', '\tb', '\tc', '\td', '\te', 'f'], (viewModel, _) {
        (int, int) find(int from, int to, {int line = 3}) {
          final guide = viewModel.getActiveIndentGuide(line, from, to);
          return (guide.startLineNumber, guide.endLineNumber);
        }

        expect(find(1, 6), (2, 5));
        // The two lines beside it count in any case.
        expect(find(3, 4), (2, 4));
        expect(find(4, 5, line: 4), (3, 5));
      });
    });

    test('decorations of another editor change nothing', () {
      testLines(['a', 'b'], (viewModel, model) {
        List<String> add(int ownerId) => eventsOf(
          viewModel,
          () => model.deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: const Range(1, 1, 1, 2),
              options: ModelDecorationOptions(
                description: 'high',
                lineHeight: 2,
                fontWeight: 'bold',
              ),
            ),
          ], ownerId: ownerId),
        );
        expect(add(2), [
          'ViewDecorationsChanged',
          '> OutgoingModelDecorationsChanged',
        ]);
        expect(viewModel.viewLayout.getLineHeightForLineNumber(1), 19);
        for (final ownerId in [0, 1]) {
          expect(
            add(ownerId),
            containsAll([
              '> OutgoingModelLineHeightChanged',
              '> OutgoingModelFontChanged',
            ]),
          );
        }
        expect(viewModel.viewLayout.getLineHeightForLineNumber(1), 38);
      });
    });

    test('a line is shown again when all of the view are gone', () {
      testLines(['a', 'b', 'c'], (viewModel, model) {
        viewModel.setHiddenAreas(const [Range(1, 1, 1, 1)]);
        expect(contents(viewModel), ['b', 'c']);
        expect(
          eventsOf(
            viewModel,
            () => model.applyEdits([_edit(const Range(1, 2, 3, 2), 'x')]),
          ),
          containsAllInOrder(['ViewLinesDeleted 1-2', 'ViewLinesInserted 1-1']),
        );
        expect(contents(viewModel), ['ax']);
        final data = viewModel.viewLayout.getLinesViewportData();
        expect((data.startLineNumber, data.endLineNumber), (1, 1));
        expect(viewModel.viewLayout.contentHeight, greaterThanOrEqualTo(19));
      });
    });

    test('a line that is shown again keeps its height', () {
      testLines(['first', 'b', 'c', 'd'], (viewModel, model) {
        viewModel.setHiddenAreas(const [Range(1, 1, 2, 1)]);
        model
          ..deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: const Range(1, 1, 1, 2),
              options: ModelDecorationOptions(
                description: 'high',
                lineHeight: 2,
              ),
            ),
          ])
          ..applyEdits([_edit(const Range(2, 2, 4, 2), null)]);
        expect(contents(viewModel), ['first']);
        expect(viewModel.viewLayout.getLineHeightForLineNumber(1), 19 * 2);
      });
    });

    test('a line shown again as high as the one before tells no height', () {
      testLines(['a', 'b', 'c'], (viewModel, model) {
        viewModel.setHiddenAreas(const [Range(1, 1, 2, 1)]);
        model.deltaDecorations(const [], [
          // The one of line 3 comes to line 2, which stays hidden and gives its
          // height to the line that is shown.
          for (final (line, height) in const [(1, 1.5), (3, 2.0)])
            ModelDeltaDecoration(
              range: Range(line, 1, line, 2),
              options: ModelDecorationOptions(
                description: 'high',
                lineHeight: height,
              ),
            ),
        ]);
        final layout = viewModel.viewLayout;
        final height = layout.contentHeight;
        expect(contents(viewModel), ['c']);
        expect(layout.getLineHeightForLineNumber(1), 38);

        final events = eventsOf(
          viewModel,
          () => model.applyEdits([_edit(const Range(2, 2, 3, 1), null)]),
        );
        expect(contents(viewModel), ['a']);
        expect(layout.getLineHeightForLineNumber(1), 38);
        expect(layout.contentHeight, height);
        expect(
          events,
          containsAllInOrder(['ViewLinesDeleted 1-1', 'ViewLinesInserted 1-1']),
        );
        expect(
          events.where((it) => it.contains(RegExp('Scroll|Size'))),
          isEmpty,
        );
      });
    });

    test('no line has lanes for its glyphs before the view sets them', () {
      testLines(['a', 'b'], (viewModel, _) {
        final lanes = viewModel.glyphLanes
          ..push(.left, const Range(1, 1, 1, 1));
        expect(lanes.getLanesAtLine(1), [GlyphMarginLane.center]);
        lanes
          ..reset(2)
          ..push(.left, const Range(1, 1, 1, 1));
        expect(lanes.getLanesAtLine(1), [GlyphMarginLane.left]);
      });
    });

    test('a line wrapped anew is told whatever else has changed', () {
      testViewModel(
        ['abcd', 'x', 'efgh'],
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 4),
        (viewModel, model, _) {
          for (final ranges in const [
            [Range(1, 1, 1, 1), Range(3, 1, 3, 1)],
            [Range(1, 1, 1, 1), Range(2, 1, 2, 1)],
            [Range(2, 1, 2, 1), Range(3, 1, 3, 1)],
          ]) {
            // One or both of the lines get a second line in the view.
            expect(
              eventsOf(
                viewModel,
                () => model.applyEdits([
                  for (final range in ranges) _edit(range, '_'),
                ]),
              ),
              containsAllInOrder([
                'ViewLineMappingChanged',
                'ViewDecorationsChanged all',
              ]),
              reason: '$ranges',
            );
            model.setValue('abcd\nx\nefgh');
          }
          expect(
            eventsOf(
              viewModel,
              () => model.applyEdits([_edit(const Range(2, 1, 2, 1), '_')]),
            ),
            isNot(contains('ViewLineMappingChanged')),
          );
        },
      );
    });

    group('hidden areas', () {
      test('that are the same change nothing', () {
        testLines(manyLines, (viewModel, _) {
          const areas = [Range(2, 1, 5, 1)];
          viewModel.setHiddenAreas(areas);
          expect(
            eventsOf(viewModel, () => viewModel.setHiddenAreas(areas)),
            isEmpty,
          );
          // Another source with the same lines
          expect(
            eventsOf(
              viewModel,
              () => viewModel.setHiddenAreas(areas, source: 'other'),
            ),
            isEmpty,
          );
          viewModel.setHiddenAreas(const []);
          expect(viewModel.lineCount, 46);
          expect(
            eventsOf(
              viewModel,
              () => viewModel.setHiddenAreas(const [], source: 'other'),
            ),
            [
              'ViewDecorationsChanged',
              'ViewFlushed',
              'ViewLineMappingChanged',
              'ViewDecorationsChanged all',
              'ViewScrollChanged',
              '> OutgoingModelDecorationsChanged',
              '> ScrollChanged',
              '> ContentSizeChanged',
              '> HiddenAreasChanged',
            ],
          );
        });
      });

      test('that would hide all lines show all, and change nothing twice', () {
        testLines(['a', 'b', 'c'], (viewModel, _) {
          List<String> hide(List<Range> areas, [Object? source]) => eventsOf(
            viewModel,
            () => viewModel.setHiddenAreas(areas, source: source),
          );
          expect(hide(const [Range(1, 1, 3, 1)]), isEmpty);
          expect(hide(const [Range(1, 1, 2, 1)]), isNotEmpty);
          // Two sources that hide all together
          expect(
            hide(const [Range(3, 1, 3, 1)], 'other'),
            contains('> HiddenAreasChanged'),
          );
          expect(viewModel.lineCount, 3);
          expect(hide(const [Range(3, 1, 3, 1)], 'other'), isEmpty);
        });
      });

      test('that are the same leave the view where it is', () {
        testLines(manyLines, (viewModel, _) {
          final layout = viewModel.viewLayout
            ..setScrollPosition(.immediate, scrollTop: 190);
          viewModel
            ..setHiddenAreas(const [Range(40, 1, 41, 1)])
            ..setViewport(11)
            ..changeWhitespace(
              (accessor) => accessor.insertWhitespace(
                1,
                ordinal: 0,
                height: 57,
                minWidth: 0,
              ),
            )
            ..setHiddenAreas(const [Range(40, 1, 41, 1)]);
          expect(layout.currentScrollTop, 190);
        });
      });

      test('above the first line of the view leave it where it is', () {
        testLines(manyLines, (viewModel, _) {
          final layout = viewModel.viewLayout
            ..setScrollPosition(.immediate, scrollTop: 19 * 20 + 7);
          viewModel
            ..setViewport(21)
            ..setHiddenAreas(const [Range(3, 1, 12, 1)]);
          expect(layout.currentScrollTop, 19 * 10 + 7);
          // The first line itself: the view stays at the same height.
          viewModel
            ..setViewport(11)
            ..setHiddenAreas(const [Range(20, 1, 22, 1)]);
          expect(layout.currentScrollTop, 19 * 10 + 7);
        });
      });

      test('do not move a view that has been scrolled since', () {
        testLines(manyLines, (viewModel, _) {
          final layout = viewModel.viewLayout
            ..setScrollPosition(.immediate, scrollTop: 190);
          viewModel.setViewport(11);
          layout.setScrollPosition(.immediate, scrollTop: 380);
          viewModel.setHiddenAreas(const [Range(40, 1, 41, 1)]);
          expect(layout.currentScrollTop, 380);
          viewModel.setHiddenAreas(const [Range(3, 1, 12, 1)]);
          expect(layout.currentScrollTop, 380);
        });
      });

      test('do not move a view that was not drawn yet', () {
        testLines(manyLines, (viewModel, _) {
          final layout = viewModel.viewLayout
            ..setScrollPosition(.immediate, scrollTop: 190);
          viewModel.setHiddenAreas(const [Range(20, 1, 22, 1)]);
          expect(layout.currentScrollTop, 190);
        });
      });

      test('that open above a view that is scrolled by one pixel', () {
        testLines(manyLines, (viewModel, _) {
          viewModel.setHiddenAreas(const [Range(1, 1, 2, 1)]);
          final layout = viewModel.viewLayout
            ..setScrollPosition(.immediate, scrollTop: 1);
          viewModel
            ..setViewport(1)
            ..setHiddenAreas(const []);
          expect(layout.currentScrollTop, 19 * 2 + 1);
        });
      });

      test('at the top of the text nothing is scrolled', () {
        testLines(manyLines, (viewModel, _) {
          viewModel
            ..setViewport(1)
            ..setHiddenAreas(const [Range(3, 1, 12, 1)]);
          expect(viewModel.viewLayout.currentScrollTop, 0);
        });
      });
    });

    test('other options leave the first line of the view where it is', () {
      testViewModel(manyLines, EditorOptions(), (viewModel, _, configuration) {
        final layout = viewModel.viewLayout
          ..setScrollPosition(.immediate, scrollTop: 19 * 20 + 7);
        viewModel.setViewport(21);
        configuration.lineHeight = 10;
        expect(layout.currentScrollTop, 207);
      });
    });

    test('an edit of another editor leaves the view where it is', () {
      for (final (hasFocus, editors, isSet, expected) in [
        (false, 2, true, 19 * 21 + 7),
        // The own editor scrolls by itself.
        (true, 2, true, 19 * 20 + 7),
        (false, 1, true, 19 * 20 + 7),
        (false, 2, false, 19 * 20 + 7),
      ]) {
        testLines(manyLines, (viewModel, model) {
          final views = [
            for (var i = 0; i < editors; i++) model.onBeforeAttached(),
          ];
          final layout = viewModel.viewLayout
            ..setScrollPosition(.immediate, scrollTop: 19 * 20 + 7);
          if (isSet) {
            viewModel.setViewport(21);
          }
          viewModel.hasFocus = hasFocus;
          model.applyEdits([_edit(const Range(1, 1, 1, 1), 'new\n')]);
          expect(
            layout.currentScrollTop,
            expected,
            reason: '$hasFocus $editors $isSet',
          );
          views.forEach(model.onBeforeDetached);
        });
      }
    });

    test('two such edits, one in the middle of the other, leave it there', () {
      testLines(manyLines, (viewModel, model) {
        final views = [for (var i = 0; i < 2; i++) model.onBeforeAttached()];
        final editing = _EditingViewModel(
          () => model.applyEdits([_edit(const Range(1, 1, 1, 1), 'newer\n')]),
        );
        // The other view is told first.
        model
          ..unregisterViewModel(viewModel)
          ..registerViewModel(editing)
          ..registerViewModel(viewModel);
        final layout = viewModel.viewLayout
          ..setScrollPosition(.immediate, scrollTop: 19 * 20 + 7);
        viewModel.setViewport(21);
        model.applyEdits([_edit(const Range(1, 1, 1, 1), 'new\n')]);
        expect(editing.hasEdited, isTrue);
        expect(layout.currentScrollTop, 19 * 22 + 7);
        // The view was not drawn since then, so that nobody knows what it shows.
        model.applyEdits([_edit(const Range(1, 1, 1, 1), 'newest\n')]);
        expect(layout.currentScrollTop, 19 * 22 + 7);
        views.forEach(model.onBeforeDetached);
      });
    });

    test('nobody knows what a view shows between an edit and its picture', () {
      testViewModel(
        List.filled(200, 'aaaa bbbb cccc'),
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 12),
        (viewModel, model, configuration) {
          final layout = viewModel.viewLayout
            ..setScrollPosition(.immediate, scrollTop: 19 * 100);
          viewModel.setViewport(101);
          model.applyEdits([_edit(const Range(1, 1, 1, 1), 'new\n')]);
          // Otherwise it would go on with the line that was at the top.
          configuration.updateOptions(EditorOptions(wordWrapColumn: 6));
          expect(layout.currentScrollTop, 19 * 100);
        },
      );
    });

    test('such an edit does not move a view that has been scrolled since', () {
      testLines(manyLines, (viewModel, model) {
        final views = [for (var i = 0; i < 2; i++) model.onBeforeAttached()];
        final layout = viewModel.viewLayout
          ..setScrollPosition(.immediate, scrollTop: 190);
        viewModel.setViewport(11);
        layout.setScrollPosition(.immediate, scrollTop: 380);
        model.applyEdits([_edit(const Range(1, 1, 1, 1), 'new\n')]);
        expect(layout.currentScrollTop, 380);
        views.forEach(model.onBeforeDetached);
      });
    });

    test('a view that is drawn again during such an edit stays there', () {
      testViewModel(
        List.filled(99, 'x'),
        EditorOptions(lineNumbersMinChars: 1),
        (viewModel, model, configuration) {
          final views = [for (var i = 0; i < 2; i++) model.onBeforeAttached()];
          final layout = viewModel.viewLayout
            ..setScrollPosition(.immediate, scrollTop: 19 * 10 + 5);
          viewModel.setViewport(11);
          // The line numbers need one more digit.
          var count = 0;
          final listener = configuration.onDidChange.listen((_) {
            count++;
            layout.setScrollPosition(.immediate, scrollTop: 19 * 21 + 1);
            viewModel.setViewport(22);
          });
          model.applyEdits([_edit(const Range(1, 1, 1, 1), 'new\n')]);
          expect(count, 1);
          expect(layout.currentScrollTop, 19 * 21 + 1);
          listener.dispose();
          views.forEach(model.onBeforeDetached);
        },
      );
    });

    test('what the view shows is told to the text', () {
      final visible = _VisibleLines();
      final model = createTextModel(manyLines.join('\n'));
      final viewModel = createTestViewModel(
        model,
        store.add(TestConfiguration(EditorOptions())),
        languageConfigurationService: store
            .add<TestLanguageConfigurationService>(
              TestLanguageConfigurationService(),
            ),
        themeService: store.add<TestThemeService>(TestThemeService()),
        attachedView: visible,
      )..setHiddenAreas(const [Range(12, 1, 13, 1)]);
      viewModel.viewLayout.setScrollPosition(.immediate, scrollTop: 190);
      // Lines 11 and 14 to 18, the last of which is seen in part
      expect(visible.log, ['11-11 14-18 false']);
      viewModel.viewLayout.setScrollPosition(.immediate, scrollLeft: 1);
      expect(visible.log, hasLength(1));
      viewModel.visibleLinesStabilized();
      expect(visible.log.last, '11-11 14-18 true');
      model.applyEdits([_edit(const Range(1, 1, 1, 1), 'x')]);
      expect(visible.log.skip(2), ['11-11 14-18 false']);
      viewModel.dispose();
      model.dispose();
    });

    test('the ranges that can be seen', () {
      testLines(manyLines, (viewModel, _) {
        viewModel
          ..setHiddenAreas(const [Range(12, 1, 13, 1), Range(50, 1, 50, 1)])
          ..viewLayout.setScrollPosition(.immediate, scrollTop: 190);
        expect(viewModel.completelyVisibleViewRange, const Range(11, 1, 15, 3));
        expect(
          viewModel.getCompletelyVisibleViewRangeAtScrollTop(0),
          const Range(1, 1, 5, 2),
        );
        expect(viewModel.visibleRanges, const [
          Range(11, 1, 11, 3),
          Range(14, 1, 17, 3),
        ]);
        // 20 lines more on both sides
        expect(viewModel.visibleRangesPlusViewportAboveBelow, const [
          Range(1, 1, 11, 3),
          Range(14, 1, 37, 3),
        ]);
        viewModel.viewLayout.setScrollPosition(.immediate, scrollTop: 10000);
        expect(
          viewModel.visibleRangesPlusViewportAboveBelow.last.endLineNumber,
          49,
        );
      });
    });

    test('an empty line behind hidden lines can be seen', () {
      testLines(['a', 'b', ''], (viewModel, _) {
        viewModel.setHiddenAreas(const [Range(2, 1, 2, 1)]);
        expect(viewModel.visibleRanges, const [
          Range(1, 1, 1, 2),
          Range(3, 1, 3, 1),
        ]);
      });
    });

    test('a high editor asks for its height around the view', () {
      final configuration = TestConfiguration(EditorOptions(), height: 19 * 30);
      store.add(configuration);
      final model = createTextModel(List.filled(4000, 'x').join('\n'));
      final viewModel = createTestViewModel(
        model,
        configuration,
        languageConfigurationService: store
            .add<TestLanguageConfigurationService>(
              TestLanguageConfigurationService(),
            ),
        themeService: store.add<TestThemeService>(TestThemeService()),
      )..viewLayout.setScrollPosition(.immediate, scrollTop: 19 * 100);
      expect(viewModel.visibleRangesPlusViewportAboveBelow, const [
        Range(71, 1, 160, 2),
      ]);
      configuration.lineHeight = 1;
      viewModel.viewLayout.setScrollPosition(.immediate, scrollTop: 1000);
      expect(viewModel.visibleRangesPlusViewportAboveBelow, const [
        Range(431, 1, 2140, 2),
      ]);
      viewModel.dispose();
      model.dispose();
    });

    test('a state is where the view was scrolled to', () {
      testLines(manyLines, (viewModel, model) {
        viewModel.viewLayout.setScrollPosition(.immediate, scrollTop: 197);
        final state = viewModel.saveState();
        expect(state.firstPosition, const Position(11, 1));
        expect(state.firstPositionDeltaTop, -7);
        model.applyEdits([_edit(const Range(1, 1, 1, 1), '\n')]);
        expect(viewModel.reduceRestoreState(state), (
          scrollLeft: 0,
          scrollTop: 197,
        ));
        // A line that is not there any more
        expect(
          viewModel.reduceRestoreState((
            scrollLeft: 5,
            firstPosition: const Position(100, 1),
            firstPositionDeltaTop: 2,
          )),
          (scrollLeft: 5, scrollTop: 19 * 50 - 2),
        );
      });
    });

    test('a cursor keeps lines around it', () {
      for (final (surrounding, sticky, from, to) in [
        (0, 0, 1, 20),
        (3, 0, 4, 18),
        (3, 5, 6, 16),
        (6, 5, 7, 15),
        // At most half of the lines
        (50, 0, 11, 11),
      ]) {
        testViewModel(
          manyLines,
          EditorOptions(
            cursorSurroundingLines: surrounding,
            stickyScroll: .new(enabled: sticky > 0, maxLineCount: sticky),
          ),
          (viewModel, _, _) => expect(
            viewModel.getViewRangeWithCursorPadding(const Range(1, 1, 20, 3)),
            Range(from, 1, to, viewModel.getLineMaxColumn(to)),
            reason: '$surrounding $sticky',
          ),
        );
      }
    });

    test('zones between the lines', () {
      testLines(['a', 'b'], (viewModel, _) {
        expect(
          eventsOf(viewModel, () => viewModel.changeWhitespace((_) {})),
          isEmpty,
        );
        expect(
          eventsOf(
            viewModel,
            () => viewModel.changeWhitespace(
              (accessor) => accessor.insertWhitespace(
                1,
                ordinal: 0,
                height: 30,
                minWidth: 0,
              ),
            ),
          ),
          containsAllInOrder([
            'ViewZonesChanged',
            '> OutgoingViewZonesChanged',
          ]),
        );
        expect(viewModel.viewLayout.getVerticalOffsetForLineNumber(2), 49);
      });
    });

    test('a text that a decoration adds is not one of ASCII with an emoji', () {
      testViewModel(
        ['ab', 'cd', 'ef', 'gh ij', 'kl mn'],
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 4),
        (viewModel, model, _) {
          expect(model.mightContainNonBasicAscii, isFalse);
          model.deltaDecorations(const [], [
            for (final (line, column, content) in [
              (2, 1, 'x'),
              (3, 1, '😀'),
              (4, 1, '😀'),
              (5, 5, '😀'),
            ])
              ModelDeltaDecoration(
                range: Range(line, column, line, column + 1),
                options: ModelDecorationOptions(
                  description: 'i',
                  before: InjectedTextOptions(content: content),
                ),
              ),
          ]);
          expect(
            [
              for (var line = 1; line <= viewModel.lineCount; line++)
                viewModel.getViewLineRenderingData(line),
            ].map((it) => (it.line.content, it.isBasicAscii)),
            [
              ('ab', true),
              ('xcd', true),
              ('😀ef', false),
              // Each line of the view is asked for itself.
              ('😀gh', false),
              (' ij', true),
              ('kl ', true),
              ('m😀n', false),
            ],
          );
        },
      );
    });

    test('what is drawn of a line', () {
      testViewModel(
        ['ab', 'שלום', 'é', 'x'],
        EditorOptions(allowVariableFonts: true),
        (viewModel, model, _) {
          model.deltaDecorations(const [], [
            for (final (line, options) in [
              (
                1,
                ModelDecorationOptions(description: 'l', textDirection: .rtl),
              ),
              (
                3,
                ModelDecorationOptions(
                  description: 'f',
                  inlineClassName: 'big',
                  fontSize: '20px',
                ),
              ),
              (
                4,
                ModelDecorationOptions(
                  description: 'i',
                  inlineClassName: 'inline',
                  after: const InjectedTextOptions(
                    content: 'y',
                    inlineClassName: 'injected',
                  ),
                ),
              ),
            ])
              ModelDeltaDecoration(
                range: Range(line, 1, line, 2),
                options: options,
              ),
          ]);
          const all = Range(1, 1, 4, 3);
          for (var line = 1; line <= 4; line++) {
            for (final data in [
              viewModel.getViewportViewLineRenderingData(all, line),
              viewModel.getViewLineRenderingData(line),
            ]) {
              expect(data.line.content, ['ab', 'שלום', 'é', 'xy'][line - 1]);
              expect(data.isBasicAscii, line == 1 || line == 4);
              expect(data.containsRtl, line == 2);
              expect(data.hasVariableFonts, line == 3);
              expect(
                data.textDirection,
                line == 1 ? EditorTextDirection.rtl : EditorTextDirection.ltr,
              );
              expect(data.tabSize, 4);
              if (line == 4) {
                expect(
                  [
                    for (final decoration in data.inlineDecorations)
                      decoration.inlineClassName,
                  ],
                  ['inline', 'injected'],
                );
              }
            }
          }
          expect(viewModel.getTextDirection(1), EditorTextDirection.rtl);
          expect(viewModel.getTextDirection(2), EditorTextDirection.ltr);
          expect(viewModel.getFontSizeAtPosition(const Position(3, 1)), '20px');
          expect(viewModel.getFontSizeAtPosition(const Position(1, 1)), '14px');
        },
      );
      testViewModel(
        ['a'],
        EditorOptions(allowVariableFonts: false),
        (viewModel, _, _) => expect(
          viewModel.getFontSizeAtPosition(const Position(1, 1)),
          isNull,
        ),
      );
    });

    test('the conditions of a line follow its decorations', () {
      testLines(['a', 'bcd', 'bcd', 'e'], (viewModel, model) {
        var ids = <String>[];
        void decorate(int lineNumber, ModelDecorationOptions options) {
          ids = model.deltaDecorations(ids, [
            ModelDeltaDecoration(
              range: Range(lineNumber, 1, lineNumber, 3),
              options: options,
            ),
          ]);
        }

        // The lines in view do not begin with the first one.
        ViewLineConditions of(int lineNumber) => viewModel
            .getViewportLineConditions(const Range(2, 1, 4, 2), lineNumber);
        ModelDecorationOptions inline(String name) =>
            ModelDecorationOptions(description: 'test', inlineClassName: name);

        final plain = of(2);
        expect([of(3), of(4)], [plain, plain]);

        decorate(3, inline('one'));
        final one = of(3);
        expect([of(2), of(4)], [plain, plain]);
        expect(one, isNot(plain));
        decorate(3, inline('one'));
        expect((of(3), of(3).hashCode), (one, one.hashCode));
        decorate(3, inline('two'));
        expect(of(3), isNot(one));

        // Neither has a class of its own.
        decorate(
          3,
          ModelDecorationOptions(description: 'test', textDirection: .rtl),
        );
        expect([of(2), of(4)], [plain, plain]);
        expect(of(3), isNot(plain));

        ModelDecorationOptions large(String? fontSize) =>
            ModelDecorationOptions(
              description: 'test',
              inlineClassName: 'large',
              fontSize: fontSize,
            );
        decorate(3, large(null));
        final usual = of(3);
        decorate(3, large('30px'));
        expect(of(3), isNot(usual));
      });
    });

    test('the direction in which most decorations say', () {
      testLines(['a'], (viewModel, model) {
        var ids = <String>[];
        for (final (directions, expected) in [
          (const [EditorTextDirection.rtl], EditorTextDirection.rtl),
          (
            const [EditorTextDirection.rtl, EditorTextDirection.ltr],
            EditorTextDirection.ltr,
          ),
          (
            const [
              EditorTextDirection.rtl,
              EditorTextDirection.ltr,
              EditorTextDirection.rtl,
            ],
            EditorTextDirection.rtl,
          ),
          (const [EditorTextDirection.ltr], EditorTextDirection.ltr),
        ]) {
          ids = model.deltaDecorations(ids, [
            for (final direction in directions)
              ModelDeltaDecoration(
                range: const Range(1, 1, 1, 2),
                options: ModelDecorationOptions(
                  description: 'direction',
                  textDirection: direction,
                ),
              ),
          ]);
          expect(viewModel.getTextDirection(1), expected);
        }
      });
    });

    test('the overview ruler groups by color', () {
      testLines(['a', 'b', 'c', 'd'], (viewModel, model) {
        viewModel.setHiddenAreas(const [Range(2, 1, 2, 1)]);
        model.deltaDecorations(const [], [
          for (final (line, color) in [
            (1, '#ff0000'),
            (3, '#ff0000'),
            (4, '#00ff00'),
          ])
            ModelDeltaDecoration(
              range: Range(line, 1, line, 2),
              options: ModelDecorationOptions(
                description: 'ruler',
                zIndex: line,
                overviewRuler: ModelDecorationOverviewRulerOptions(
                  color: FixedDecorationColor(.fromHex(color)),
                  position: .left,
                ),
              ),
            ),
        ]);
        expect(
          [
            for (final group in viewModel.getAllOverviewRulerDecorations(
              TestColorTheme(),
            ))
              for (final (:lane, :from, :to) in group.lines)
                ('${group.color}', group.zIndex, lane, from, to),
          ],
          [
            ('#ff0000', 1, OverviewRulerLane.left, 1, 2),
            ('#00ff00', 4, OverviewRulerLane.left, 3, 3),
          ],
        );
      });
    });

    test('a position some characters away', () {
      testLines(['ab', 'cd', 'ef'], (viewModel, model) {
        viewModel.setHiddenAreas(const [Range(1, 1, 1, 1)]);
        Position deduce(Position from, int delta, int lineFeeds) => viewModel
            .deduceModelPositionRelativeToViewPosition(from, delta, lineFeeds);
        for (final eol in EndOfLineSequence.values) {
          model.setEol(eol);
          // From the start of `cd` into `ef` and back, over one line break
          expect(deduce(const Position(1, 1), 4, 1), const Position(3, 2));
          expect(deduce(const Position(2, 2), -4, 1), const Position(2, 1));
        }
      });
    });

    test('text in a range of the view', () {
      testLines(['ab', 'cd', 'ef'], (viewModel, model) {
        viewModel.setHiddenAreas(const [Range(1, 1, 1, 1)]);
        const range = Range(1, 2, 2, 2);
        expect(viewModel.getValueInRange(range, .crlf), 'd\r\ne');
        expect(viewModel.getValueLengthInRange(range, .crlf), 4);
        expect(viewModel.getLineLength(1), 2);
        expect(viewModel.getInjectedTextAt(const Position(1, 1)), isNull);
      });
    });

    test('reveals the end of the upper line where one wraps', () {
      testViewModel(
        ['one two three'],
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 8),
        (viewModel, _, _) {
          final revealed = <ViewEvent>[];
          final handler = _Keeper(revealed);
          viewModel.addViewEventHandler(handler);
          // The cursor itself is before "three".
          expect(
            viewModel.coordinatesConverter.convertModelPositionToViewPosition(
              const Position(1, 9),
            ),
            const Position(2, 1),
          );
          viewModel
            ..revealPosition(const Position(1, 9))
            ..removeViewEventHandler(handler);
          handler.dispose();
          expect(
            (revealed.single as ViewRevealRangeRequestEvent).range,
            const Range(1, 9, 1, 9),
          );
        },
      );
    });

    test('reveals a place of the text', () {
      testLines(['ab', 'cd', 'ef'], (viewModel, _) {
        viewModel.setHiddenAreas(const [Range(1, 1, 1, 1)]);
        final revealed = <ViewEvent>[];
        final handler = _Keeper(revealed);
        viewModel
          ..addViewEventHandler(handler)
          ..revealPosition(const Position(3, 2))
          ..revealPosition(const Position(9, 9), smooth: false)
          ..revealPrimaryCursor('primary', horizontally: false)
          ..revealAllCursors('all', horizontally: true, minimally: true)
          ..revealAllCursors('all', horizontally: false)
          ..removeViewEventHandler(handler);
        handler.dispose();
        expect(
          [
            for (final event in revealed.cast<ViewRevealEvent>())
              (
                event.source,
                switch (event) {
                  ViewRevealRangeRequestEvent(:final range) => range,
                  ViewRevealSelectionsRequestEvent(:final selections) =>
                    selections.single,
                },
                event.isMinimal,
                event.revealsHorizontally,
                event.scrollType,
              ),
          ],
          [
            ('api', const Range(2, 2, 2, 2), false, true, ScrollType.smooth),
            ('api', const Range(2, 3, 2, 3), false, true, ScrollType.immediate),
            (
              'primary',
              const Selection(1, 1, 1, 1),
              false,
              false,
              ScrollType.smooth,
            ),
            ('all', const Range(1, 1, 1, 1), true, true, ScrollType.smooth),
            ('all', const Range(1, 1, 1, 1), false, false, ScrollType.smooth),
          ],
        );
        expect(viewModel.selection, const Selection(1, 1, 1, 1));
        expect(viewModel.lastAddedCursorIndex, 0);
      });
    });
  });

  // Not in upstream, which has no test of it. The scenario textToHtml compares it.
  group('getRichTextToCopy', () {
    const language = 'richTextLanguage';

    setUp(() {
      final registration = tokenizationRegistry.register(
        language,
        // Bold and in the color 3
        TestTokenizationSupport(
          (line, state) => (
            tokens: [0, 3 << kForegroundOffset | 2 << kFontStyleOffset],
            endState: state,
          ),
        ),
      );
      addTearDown(registration.dispose);
      tokenizationRegistry.setColorMap([.black, .white, .black, .red]);
      addTearDown(() => tokenizationRegistry.setColorMap(const []));
    });

    ({String html, String mode})? copy(
      String text,
      List<Range> ranges, {
      String languageId = language,
      bool emptySelectionClipboard = true,
      String? fontFamily,
    }) {
      final model = createTextModel(text, languageId: languageId);
      ({String html, String mode})? result;
      testViewModelOfModel(model, EditorOptions(), (
        viewModel,
        model,
        configuration,
      ) {
        if (fontFamily != null) {
          configuration.fontFamily = fontFamily;
        }
        model.tokenization.forceTokenization(model.lineCount);
        final copied = viewModel.getRichTextToCopy(
          ranges,
          emptySelectionClipboard: emptySelectionClipboard,
        );
        if (copied case (:final mode, :final toHtml)?) {
          result = (html: toHtml(), mode: mode);
        }
      });
      model.dispose();
      return result;
    }

    const red = '<span style="color: #ff0000;font-weight: bold;">';
    const begin =
        '<div style="color: #ffffff;background-color: #000000;'
        "font-family: mockFont, 'Droid Sans Mono', monospace;"
        'font-weight: normal;font-size: 14px;line-height: 19px;'
        'white-space: pre;">';

    test('has the colors, the font and the language', () {
      expect(copy('one\n\ntwo three', const [Range(1, 2, 3, 4)]), (
        html:
            '$begin<div>${red}ne</span></div><br>'
            '<div>${red}two</span></div></div>',
        mode: language,
      ));
    });

    test('an empty selection copies its line', () {
      const cursor = [Range(2, 2, 2, 2)];
      expect(
        copy('one\ntwo', cursor)?.html,
        '$begin<div>${red}two</span></div></div>',
      );
      expect(copy('one\ntwo', cursor, emptySelectionClipboard: false), isNull);
      expect(
        copy('one\ntwo', const [
          Range(1, 1, 1, 2),
        ], emptySelectionClipboard: false),
        isNotNull,
      );
    });

    test('only a single selection of a language', () {
      const range = Range(1, 1, 1, 2);
      expect(copy('one', const []), isNull);
      expect(copy('one', const [range, Range(1, 3, 1, 4)]), isNull);
      expect(copy('one', const [range], languageId: 'plaintext'), isNull);
    });

    test('without the colors of a theme it has the fonts', () {
      tokenizationRegistry.setColorMap(const []);
      expect(
        copy('one', const [Range(1, 1, 1, 4)])?.html,
        '${begin.replaceFirst(RegExp('color.*#000000;'), '')}'
        '<div><span style="font-weight: bold;">one</span></div></div>',
      );
    });

    test('the name of a font cannot end the style', () {
      final byDefault = defaultFontFamily;
      for (final (family, expected) in [
        ('Menlo', 'Menlo, $byDefault'),
        ('Fira Code', "'Fira Code', $byDefault"),
        ('"Fira Code", A', "'Fira Code', A, $byDefault"),
        (byDefault, byDefault),
        ('a;color:red', byDefault),
        ('a"></div><b>', byDefault),
      ]) {
        expect(
          copy('a', const [Range(1, 1, 1, 2)], fontFamily: family)?.html,
          contains('font-family: $expected;font-weight'),
        );
      }
    });

    test('on Windows every other space does not break', () {
      operatingSystem = .windows;
      addTearDown(() => operatingSystem = .linux);
      expect(
        copy('  a', const [Range(1, 1, 1, 4)])?.html,
        contains('$red&#160; a</span>'),
      );
    });
  });
}

String _nameOf(Object event) =>
    '${event.runtimeType}'.replaceFirst(RegExp(r'Event$'), '');

/// Notes the names of the events.
class _Recorder(final List<String> _log) extends ViewEventHandler {
  @override
  void handleEvents(List<ViewEvent> events) => _log.addAll([
    for (final event in events)
      switch (event) {
        ViewFocusChangedEvent(:final isFocused) =>
          '${_nameOf(event)} $isFocused',
        ViewLinesDeletedEvent(:final fromLineNumber, :final toLineNumber) ||
        ViewLinesInsertedEvent(
          :final fromLineNumber,
          :final toLineNumber,
        ) => '${_nameOf(event)} $fromLineNumber-$toLineNumber',
        ViewDecorationsChangedEvent(affectsLineNumber: true) =>
          '${_nameOf(event)} all',
        _ => _nameOf(event),
      },
  ]);
}

/// Tells which of the two it is, and with which options it wraps.
class _LineBreaks(final String _name, final List<String> _log)
    implements ILineBreaksComputerFactory {
  @override
  ILineBreaksComputer createLineBreaksComputer(
    ILineBreaksComputerContext context, {
    required FontInfo fontInfo,
    required int tabSize,
    required int wrappingColumn,
    required WrappingIndent wrappingIndent,
    required WordBreak wordBreak,
    required bool wrapOnEscapedLineFeeds,
    required bool useTwoCellFullwidthCharacters,
  }) {
    _log.add(
      [
        _name,
        if (wrapOnEscapedLineFeeds) 'lineFeeds',
        if (useTwoCellFullwidthCharacters) 'twoCells',
      ].join(' '),
    );
    return MonospaceLineBreaksComputerFactory.fromOptions(
      EditorOptions().validate().compute(
        EnvironmentalOptions(
          outerWidth: 100,
          outerHeight: 100,
          fontInfo: fontInfo,
          emptySelectionClipboard: true,
        ),
      ),
    ).createLineBreaksComputer(
      context,
      fontInfo: fontInfo,
      tabSize: tabSize,
      wrappingColumn: wrappingColumn,
      wrappingIndent: wrappingIndent,
      wordBreak: wordBreak,
      wrapOnEscapedLineFeeds: wrapOnEscapedLineFeeds,
      useTwoCellFullwidthCharacters: useTwoCellFullwidthCharacters,
    );
  }
}

/// Notes each number of lines of the view that it is told.
class _CountingConfiguration(super.options) extends TestConfiguration {
  final List<int> counts = [];

  @override
  set viewLineCount(int value) {
    counts.add(value);
    super.viewLineCount = value;
  }
}

class _Keeper(final List<ViewEvent> _events) extends ViewEventHandler {
  @override
  void handleEvents(List<ViewEvent> events) => _events.addAll(events);
}

class _VisibleLines() implements IAttachedView {
  final List<String> log = [];

  @override
  void setVisibleLines(
    List<({int startLineNumber, int endLineNumber})> visibleLines, {
    required bool stabilized,
  }) => log.add(
    [
      for (final (:startLineNumber, :endLineNumber) in visibleLines)
        '$startLineNumber-$endLineNumber',
      '$stabilized',
    ].join(' '),
  );
}

/// Edits when it tells of a change for the first time.
class _EditingViewModel(final void Function() _edit) implements IViewModel {
  bool hasEdited = false;

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {}

  @override
  void emitFollowedChanges() {
    if (!hasEdited) {
      hasEdited = true;
      _edit();
    }
  }

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {}
}
