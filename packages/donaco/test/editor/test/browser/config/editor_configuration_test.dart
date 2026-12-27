// Upstream: src/vs/editor/test/browser/config/editorConfiguration.test.ts
import 'package:donaco/src/base/common/platform.dart';
import 'package:donaco/src/editor/browser/config/editor_configuration.dart';
import 'package:donaco/src/editor/browser/config/font_measurements.dart';
import 'package:donaco/src/editor/browser/config/migrate_options.dart';
import 'package:donaco/src/editor/browser/config/tab_focus.dart';
import 'package:donaco/src/editor/common/config/editor_layout_info.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/editor_zoom.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:donaco/src/editor/common/input_mode.dart';
import 'package:donaco/src/platform/accessibility/common/accessibility.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import 'test_configuration.dart';

/// Characters of 10 pixels.
FontMeasurements _createFonts() => FontMeasurements(
  (_, requests) => [for (final request in requests) 10.0 * request.text.length],
);

/// Counts how often a configuration computes its options, for each of which it asks
/// for the font once.
class _CountingFonts() extends FontMeasurements {
  int count = 0;

  this
    : super(
        (_, requests) => [
          for (final request in requests) 10.0 * request.text.length,
        ],
      );

  @override
  FontInfo readFontInfo(BareFontInfo font) {
    count++;
    return super.readFontInfo(font);
  }
}

void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();

  TestConfiguration configure(
    Map<String, Object?> settings, {
    double width = 100,
  }) => store.add(
    TestConfiguration(EditorOptions.fromJson(settings), width: width),
  );

  group('Common Editor Config', () {
    tearDown(() => editorZoom.level = 0);

    test('Zoom Level', () {
      //Zoom levels are defined to go between -5, 20 inclusive
      for (final (level, expected) in <(double, double)>[
        (0, 0),
        (-0.0, 0),
        (5, 5),
        (-1, -1),
        (9, 9),
        (-9, -5),
        (20, 20),
        (-10, -5),
        (9.1, 9.1),
        (-9.1, -5),
        (double.infinity, 20),
        (double.negativeInfinity, -5),
      ]) {
        editorZoom.level = level;
        expect(editorZoom.level, expected);
      }
    });

    void checkWrapping(
      Map<String, Object?> settings, {
      required bool isViewportWrapping,
      required int wrappingColumn,
    }) {
      final layoutInfo = configure(
        settings,
        width: 1000,
      ).options.get(.layoutInfo);
      expect(layoutInfo.isViewportWrapping, isViewportWrapping);
      expect(layoutInfo.wrappingColumn, wrappingColumn);
    }

    test('wordWrap default', () {
      checkWrapping({}, isViewportWrapping: false, wrappingColumn: -1);
    });

    test('wordWrap compat false', () {
      checkWrapping(
        {'wordWrap': false},
        isViewportWrapping: false,
        wrappingColumn: -1,
      );
    });

    test('wordWrap compat true', () {
      checkWrapping(
        {'wordWrap': true},
        isViewportWrapping: true,
        wrappingColumn: 80,
      );
    });

    test('wordWrap on', () {
      checkWrapping(
        {'wordWrap': 'on'},
        isViewportWrapping: true,
        wrappingColumn: 80,
      );
    });

    test('wordWrap on without minimap', () {
      checkWrapping(
        {
          'wordWrap': 'on',
          'minimap': {'enabled': false},
        },
        isViewportWrapping: true,
        wrappingColumn: 88,
      );
    });

    test('wordWrap on does not use wordWrapColumn', () {
      checkWrapping(
        {'wordWrap': 'on', 'wordWrapColumn': 10},
        isViewportWrapping: true,
        wrappingColumn: 80,
      );
    });

    test('wordWrap off', () {
      checkWrapping(
        {'wordWrap': 'off'},
        isViewportWrapping: false,
        wrappingColumn: -1,
      );
    });

    test('wordWrap off does not use wordWrapColumn', () {
      checkWrapping(
        {'wordWrap': 'off', 'wordWrapColumn': 10},
        isViewportWrapping: false,
        wrappingColumn: -1,
      );
    });

    test('wordWrap wordWrapColumn uses default wordWrapColumn', () {
      checkWrapping(
        {'wordWrap': 'wordWrapColumn'},
        isViewportWrapping: false,
        wrappingColumn: 80,
      );
    });

    test('wordWrap wordWrapColumn uses wordWrapColumn', () {
      checkWrapping(
        {'wordWrap': 'wordWrapColumn', 'wordWrapColumn': 100},
        isViewportWrapping: false,
        wrappingColumn: 100,
      );
    });

    test('wordWrap wordWrapColumn validates wordWrapColumn', () {
      checkWrapping(
        {'wordWrap': 'wordWrapColumn', 'wordWrapColumn': -1},
        isViewportWrapping: false,
        wrappingColumn: 1,
      );
    });

    test('wordWrap bounded uses default wordWrapColumn', () {
      checkWrapping(
        {'wordWrap': 'bounded'},
        isViewportWrapping: true,
        wrappingColumn: 80,
      );
    });

    test('wordWrap bounded uses wordWrapColumn', () {
      checkWrapping(
        {'wordWrap': 'bounded', 'wordWrapColumn': 40},
        isViewportWrapping: true,
        wrappingColumn: 40,
      );
    });

    test('wordWrap bounded validates wordWrapColumn', () {
      checkWrapping(
        {'wordWrap': 'bounded', 'wordWrapColumn': -1},
        isViewportWrapping: true,
        wrappingColumn: 1,
      );
    });

    test(
      "issue #53152: Cannot assign to read only property 'enabled' of object",
      () {
        final config = configure(const <String, Object?>{
          'hover': <String, Object?>{'enabled': 'on'},
        });
        expect(config.options.get(.hover).enabled, EditorHoverEnabled.on);
        config.updateOptions(
          EditorOptions.fromJson({
            'hover': {'enabled': 'off'},
          }),
        );
        expect(config.options.get(.hover).enabled, EditorHoverEnabled.off);
      },
    );

    test('does not emit event when nothing changes', () {
      final config = configure({
        'glyphMargin': true,
        'roundedSelection': false,
      });
      ConfigurationChangedEvent? event;
      store.add(config.onDidChange.listen((e) => event = e));
      expect(config.options.get(.glyphMargin), true);

      config
        ..updateOptions(EditorOptions(glyphMargin: true))
        ..updateOptions(EditorOptions(roundedSelection: false));
      expect(event, isNull);
    });

    test('issue #94931: Unable to open source file', () {
      final config = configure({'quickSuggestions': null});
      expect(
        config.options.get(.quickSuggestions),
        const EditorQuickSuggestionsOptions(
          other: .offWhenInlineCompletions,
          comments: .off,
          strings: .off,
        ),
      );
    });

    test("issue #102920: Can't snap or split view with JSON files", () {
      final config = configure({'quickSuggestions': null})
        ..updateOptions(
          EditorOptions.fromJson({
            'quickSuggestions': {'strings': true},
          }),
        );
      expect(
        config.options.get(.quickSuggestions),
        const EditorQuickSuggestionsOptions(
          other: .offWhenInlineCompletions,
          comments: .off,
          strings: .on,
        ),
      );
    });

    test('issue #151926: Untyped editor options apply', () {
      final config = configure({})
        ..updateOptions(
          EditorOptions.fromJson({
            'unicodeHighlight': {
              'allowedCharacters': {'x': true},
            },
          }),
        );
      expect(
        config.options.get(.unicodeHighlight),
        const EditorUnicodeHighlightOptions(
          nonBasicAscii: .inUntrustedWorkspace,
          invisibleCharacters: true,
          ambiguousCharacters: true,
          includeComments: .inUntrustedWorkspace,
          includeStrings: .inUntrustedWorkspace,
          allowedCharacters: {'x'},
          allowedLocales: {'_os', '_vscode'},
        ),
      );
    });

    test('has another cursor while typed text replaces what is there', () {
      addTearDown(() => globalInputMode.mode = .insert);
      final config = configure({
        'cursorStyle': 'line-thin',
        'overtypeCursorStyle': 'underline',
      });
      final events = <bool>[];
      store.add(
        config.onDidChange.listen(
          (event) => events.add(event.hasChanged(.cursorStyle)),
        ),
      );
      expect(config.options.get(.cursorStyle), CursorStyle.lineThin);
      globalInputMode.mode = .overtype;
      expect(config.options.get(.cursorStyle), CursorStyle.underline);
      config.updateOptions(EditorOptions(cursorStyle: .block));
      expect(config.options.get(.cursorStyle), CursorStyle.underline);
      globalInputMode.mode = .insert;
      expect(config.options.get(.cursorStyle), CursorStyle.block);
      expect(events, [true, true]);
    });

    group('tabFocusMode', () {
      tearDown(() => tabFocus.isEnabled = false);

      List<bool> listen(TestConfiguration config) {
        final changes = <bool>[];
        store.add(
          config.onDidChange.listen((event) {
            expect(event.hasChanged(.tabFocusMode), true);
            changes.add(config.options.get(.tabFocusMode));
          }),
        );
        return changes;
      }

      test('inherits the global mode unless explicitly enabled', () {
        tabFocus.isEnabled = true;
        final configs = [
          for (final settings in [
            <String, Object?>{},
            {'tabFocusMode': false},
            {'tabFocusMode': true},
          ])
            configure(settings),
        ];
        expect([
          for (final config in configs) config.options.get(.tabFocusMode),
        ], everyElement(true));
        final changes = [for (final config in configs) listen(config)];

        for (final value in [false, false, true, true]) {
          tabFocus.isEnabled = value;
        }

        expect(changes, [
          [false, true],
          [false, true],
          <bool>[],
        ]);
      });

      test('emits only effective changes when updating the editor option', () {
        tabFocus.isEnabled = true;
        final config = configure({'tabFocusMode': false});
        final changes = listen(config);

        config
          ..updateOptions(EditorOptions(tabFocusMode: true))
          ..updateOptions(EditorOptions(tabFocusMode: false));
        tabFocus.isEnabled = false;
        config
          ..updateOptions(EditorOptions(tabFocusMode: true))
          ..updateOptions(EditorOptions(tabFocusMode: false));

        expect(changes, [false, true, false]);
      });
    });

    test('accessibilitySupport on auto honors a detected screen reader that is turned off', () {
      AccessibilitySupport read(
        AccessibilitySupport detected, {
        required bool isScreenReaderOptimized,
      }) {
        final fonts = store.add(_createFonts());
        return store
            .add(
              EditorConfiguration(
                EditorOptions(),
                fontMeasurements: fonts,
                environment: EditorEnvironment(
                  width: 100,
                  height: 100,
                  accessibilitySupport: .of(
                    detected,
                    isScreenReaderOptimized: isScreenReaderOptimized,
                  ),
                ),
              ),
            )
            .options
            .get(.accessibilitySupport);
      }

      for (final (isScreenReaderOptimized, detected, expected)
          in <(bool, AccessibilitySupport, AccessibilitySupport)>[
            (false, .enabled, .disabled),
            (true, .enabled, .enabled),
            (true, .unknown, .enabled),
            (false, .unknown, .unknown),
            (false, .disabled, .disabled),
          ]) {
        expect(
          read(detected, isScreenReaderOptimized: isScreenReaderOptimized),
          expected,
        );
      }
    });
  });

  group('migrateOptions', () {
    void check(Map<String, Object?> settings, Map<String, Object?> expected) =>
        expect(migrateOptions(settings), expected);

    test('wordWrap', () {
      check({'wordWrap': true}, {'wordWrap': 'on'});
      check({'wordWrap': false}, {'wordWrap': 'off'});
    });
    test('lineNumbers', () {
      check({'lineNumbers': true}, {'lineNumbers': 'on'});
      check({'lineNumbers': false}, {'lineNumbers': 'off'});
    });
    test('autoClosingBrackets', () {
      check(
        {'autoClosingBrackets': false},
        {
          'autoClosingBrackets': 'never',
          'autoClosingQuotes': 'never',
          'autoSurround': 'never',
        },
      );
    });
    test('cursorBlinking', () {
      check({'cursorBlinking': 'visible'}, {'cursorBlinking': 'solid'});
    });
    test('renderWhitespace', () {
      check({'renderWhitespace': true}, {'renderWhitespace': 'boundary'});
      check({'renderWhitespace': false}, {'renderWhitespace': 'none'});
    });
    test('renderLineHighlight', () {
      check({'renderLineHighlight': true}, {'renderLineHighlight': 'line'});
      check({'renderLineHighlight': false}, {'renderLineHighlight': 'none'});
    });
    test('acceptSuggestionOnEnter', () {
      check(
        {'acceptSuggestionOnEnter': true},
        {'acceptSuggestionOnEnter': 'on'},
      );
      check(
        {'acceptSuggestionOnEnter': false},
        {'acceptSuggestionOnEnter': 'off'},
      );
    });
    test('tabCompletion', () {
      check({'tabCompletion': true}, {'tabCompletion': 'onlySnippets'});
      check({'tabCompletion': false}, {'tabCompletion': 'off'});
    });
    test('suggest.filteredTypes', () {
      check(
        {
          'suggest': {
            'filteredTypes': {
              'method': false,
              'function': false,
              'constructor': false,
              'deprecated': false,
              'field': false,
              'variable': false,
              'class': false,
              'struct': false,
              'interface': false,
              'module': false,
              'property': false,
              'event': false,
              'operator': false,
              'unit': false,
              'value': false,
              'constant': false,
              'enum': false,
              'enumMember': false,
              'keyword': false,
              'text': false,
              'color': false,
              'file': false,
              'reference': false,
              'folder': false,
              'typeParameter': false,
              'snippet': false,
            },
          },
        },
        {
          'suggest': {
            'filteredTypes': null,
            'showMethods': false,
            'showFunctions': false,
            'showConstructors': false,
            'showDeprecated': false,
            'showFields': false,
            'showVariables': false,
            'showClasses': false,
            'showStructs': false,
            'showInterfaces': false,
            'showModules': false,
            'showProperties': false,
            'showEvents': false,
            'showOperators': false,
            'showUnits': false,
            'showValues': false,
            'showConstants': false,
            'showEnums': false,
            'showEnumMembers': false,
            'showKeywords': false,
            'showWords': false,
            'showColors': false,
            'showFiles': false,
            'showReferences': false,
            'showFolders': false,
            'showTypeParameters': false,
            'showSnippets': false,
          },
        },
      );
    });
    test('quickSuggestions', () {
      check(
        {'quickSuggestions': true},
        {
          'quickSuggestions': {
            'comments': 'on',
            'strings': 'on',
            'other': 'on',
          },
        },
      );
      check(
        {'quickSuggestions': false},
        {
          'quickSuggestions': {
            'comments': 'off',
            'strings': 'off',
            'other': 'off',
          },
        },
      );
      check(
        {
          'quickSuggestions': {'comments': 'on', 'strings': 'off'},
        },
        {
          'quickSuggestions': {'comments': 'on', 'strings': 'off'},
        },
      );
    });
    test('hover', () {
      check(
        {'hover': true},
        {
          'hover': {'enabled': 'on'},
        },
      );
      check(
        {'hover': false},
        {
          'hover': {'enabled': 'off'},
        },
      );
    });
    test('parameterHints', () {
      check(
        {'parameterHints': true},
        {
          'parameterHints': {'enabled': true},
        },
      );
      check(
        {'parameterHints': false},
        {
          'parameterHints': {'enabled': false},
        },
      );
    });
    test('autoIndent', () {
      check({'autoIndent': true}, {'autoIndent': 'full'});
      check({'autoIndent': false}, {'autoIndent': 'advanced'});
    });
    test('matchBrackets', () {
      check({'matchBrackets': true}, {'matchBrackets': 'always'});
      check({'matchBrackets': false}, {'matchBrackets': 'never'});
    });
    test('renderIndentGuides, highlightActiveIndentGuide', () {
      for (final value in [true, false]) {
        check(
          {'renderIndentGuides': value},
          {
            'renderIndentGuides': null,
            'guides': {'indentation': value},
          },
        );
        check(
          {'highlightActiveIndentGuide': value},
          {
            'highlightActiveIndentGuide': null,
            'guides': {'highlightActiveIndentation': value},
          },
        );
      }
    });

    test('migration does not overwrite new setting', () {
      check(
        {
          'renderIndentGuides': true,
          'guides': {'indentation': false},
        },
        {
          'renderIndentGuides': null,
          'guides': {'indentation': false},
        },
      );
      check(
        {
          'highlightActiveIndentGuide': true,
          'guides': {'highlightActiveIndentation': false},
        },
        {
          'highlightActiveIndentGuide': null,
          'guides': {'highlightActiveIndentation': false},
        },
      );
    });
  });

  group('migrateOptions, not in upstream:', () {
    test('changes neither the settings nor what it does not know', () {
      final guides = {'bracketPairs': true};
      final settings = {
        'renderIndentGuides': false,
        'guides': guides,
        'wordWrap': 'bounded',
        'other': 1,
      };
      final before = {...settings};
      expect(migrateOptions(settings), {
        'renderIndentGuides': null,
        'guides': {'bracketPairs': true, 'indentation': false},
        'wordWrap': 'bounded',
        'other': 1,
      });
      expect(settings, before);
      expect(guides, {'bracketPairs': true});
    });

    test('takes every other value of an old switch as JavaScript does', () {
      for (final (value, expected) in <(Object?, bool)>[
        (null, false),
        (0, false),
        ('', false),
        (double.nan, false),
        (1, true),
        ('false', true),
        (<Object?>[], true),
      ]) {
        expect(migrateOptions({'renderIndentGuides': value})['guides'], {
          'indentation': expected,
        });
      }
    });

    test('gives old names and values their new ones', () {
      for (final (settings, expected)
          in <(Map<String, Object?>, Map<String, Object?>)>[
            ({'renderFinalNewline': true}, {'renderFinalNewline': 'on'}),
            ({'renderFinalNewline': false}, {'renderFinalNewline': 'off'}),
            (
              {'cursorSmoothCaretAnimation': true},
              {'cursorSmoothCaretAnimation': 'on'},
            ),
            (
              {'cursorSmoothCaretAnimation': false},
              {'cursorSmoothCaretAnimation': 'off'},
            ),
            (
              {'occurrencesHighlight': true},
              {'occurrencesHighlight': 'singleFile'},
            ),
            ({'occurrencesHighlight': false}, {'occurrencesHighlight': 'off'}),
            (
              {'wordBasedSuggestions': true},
              {'wordBasedSuggestions': 'matchingDocuments'},
            ),
            ({'wordBasedSuggestions': false}, {'wordBasedSuggestions': 'off'}),
            (
              {'defaultColorDecorators': true},
              {'defaultColorDecorators': 'auto'},
            ),
            (
              {'defaultColorDecorators': false},
              {'defaultColorDecorators': 'never'},
            ),
            (
              {
                'minimap': {'autohide': true, 'side': 'left'},
              },
              {
                'minimap': {'autohide': 'mouseover', 'side': 'left'},
              },
            ),
            (
              {
                'minimap': {'autohide': false},
              },
              {
                'minimap': {'autohide': 'none'},
              },
            ),
            ({'autoClosingBrackets': true}, {'autoClosingBrackets': true}),
            (
              {
                'autoClosingBrackets': false,
                'autoClosingQuotes': 'always',
                'autoSurround': 'quotes',
              },
              {
                'autoClosingBrackets': 'never',
                'autoClosingQuotes': 'always',
                'autoSurround': 'quotes',
              },
            ),
            (
              {
                'suggest': {
                  'filteredTypes': {'method': false, 'text': true},
                  'showMethods': true,
                },
              },
              {
                'suggest': {'filteredTypes': null, 'showMethods': true},
              },
            ),
            (
              {
                'experimental': {
                  'stickyScroll': {'enabled': true, 'maxLineCount': 3},
                },
                'stickyScroll': {'enabled': false},
              },
              {
                'experimental': {
                  'stickyScroll': {'enabled': null, 'maxLineCount': null},
                },
                'stickyScroll': {'enabled': false, 'maxLineCount': 3},
              },
            ),
            (
              {
                'experimental': {
                  'stickyScroll': {'enabled': 'x', 'maxLineCount': 'x'},
                },
              },
              {
                'experimental': {
                  'stickyScroll': {'enabled': 'x', 'maxLineCount': 'x'},
                },
              },
            ),
            (
              {
                'editor': {'experimentalEditContextEnabled': true},
              },
              {
                'editor': {
                  'experimentalEditContextEnabled': null,
                  'editContext': true,
                },
              },
            ),
            (
              {
                'editor': {'experimentalEditContextEnabled': 1},
              },
              {
                'editor': {'experimentalEditContextEnabled': 1},
              },
            ),
            (
              {
                'codeActionsOnSave': {'a': true, 'b': false, 'c': 'always'},
              },
              {
                'codeActionsOnSave': {
                  'a': 'explicit',
                  'b': 'never',
                  'c': 'always',
                },
              },
            ),
            (
              {
                'codeActionWidget': {'includeNearbyQuickfixes': false},
              },
              {
                'codeActionWidget': {
                  'includeNearbyQuickfixes': null,
                  'includeNearbyQuickFixes': false,
                },
              },
            ),
            (
              {
                'codeActionWidget': {'includeNearbyQuickfixes': 'x'},
              },
              {
                'codeActionWidget': {'includeNearbyQuickfixes': 'x'},
              },
            ),
            (
              {
                'lightbulb': {'enabled': true},
              },
              {
                'lightbulb': {'enabled': null},
              },
            ),
            (
              {
                'lightbulb': {'enabled': false},
              },
              {
                'lightbulb': {'enabled': 'off'},
              },
            ),
            (
              {
                'lightbulb': {'enabled': 'onCode'},
              },
              {
                'lightbulb': {'enabled': 'onCode'},
              },
            ),
            for (final (value, name) in [(true, 'always'), (false, 'never')])
              (
                {
                  'inlineSuggest': {
                    'edits': {'codeShifting': value},
                  },
                },
                {
                  'inlineSuggest': {
                    'edits': {'codeShifting': null, 'allowCodeShifting': name},
                  },
                },
              ),
            (
              {
                'inlineSuggest': {
                  'edits': {'codeShifting': 'x'},
                },
              },
              {
                'inlineSuggest': {
                  'edits': {'codeShifting': 'x'},
                },
              },
            ),
            // Something else where the parts should be
            (
              {'renderIndentGuides': true, 'guides': true},
              {
                'renderIndentGuides': null,
                'guides': {'indentation': true},
              },
            ),
            ({'minimap': 1, 'hover': 'x'}, {'minimap': 1, 'hover': 'x'}),
          ]) {
        expect(migrateOptions(settings), expected);
      }
    });
  });

  group('EditorConfiguration, not in upstream:', () {
    tearDown(() {
      editorZoom.level = 0;
      tabFocus.isEnabled = false;
      operatingSystem = .linux;
    });

    EditorConfiguration create({
      EditorOptions? options,
      FontMeasurements? fonts,
      EditorEnvironment environment = const EditorEnvironment(
        width: 1000,
        height: 100,
      ),
      bool isSimpleWidget = false,
    }) => store.add(
      EditorConfiguration(
        options ?? EditorOptions(),
        fontMeasurements: fonts ?? store.add(_createFonts()),
        environment: environment,
        isSimpleWidget: isSimpleWidget,
      ),
    );

    /// The options that change, for each event.
    List<Set<EditorOption<Object?>>> listen(EditorConfiguration config) {
      final changes = <Set<EditorOption<Object?>>>[];
      store
        ..add(
          config.onDidChangeFast.listen(
            (event) =>
                changes.add({...EditorOption.values.where(event.hasChanged)}),
          ),
        )
        ..add(
          config.onDidChange.listen(
            (event) => expect(
              EditorOption.values.where(event.hasChanged),
              changes.last,
            ),
          ),
        );
      return changes;
    }

    test('tells first those who are fast, with the new options', () {
      final config = create();
      final calls = <(String, bool)>[];
      store
        ..add(
          config.onDidChange.listen(
            (_) => calls.add(('all', config.options.get(.readOnly))),
          ),
        )
        ..add(
          config.onDidChangeFast.listen(
            (_) => calls.add(('fast', config.options.get(.readOnly))),
          ),
        );
      config.updateOptions(EditorOptions(readOnly: true));
      expect(calls, [('fast', true), ('all', true)]);
    });

    test('keeps the options if nothing changes', () {
      final config = create();
      final changes = listen(config);
      final options = config.options;
      config
        ..updateOptions(EditorOptions(readOnly: false))
        ..environment = config.environment
        ..modelLineCount = 9
        ..modelLineCount = 0
        ..viewLineCount = 1
        ..reservedHeight = 0
        ..glyphMarginDecorationLaneCount = 1
        ..isDominatedByLongLines = false;
      expect(config.options, same(options));
      expect(changes, isEmpty);
    });

    test('follows what it is told', () {
      final config = create();
      final changes = listen(config);
      EditorLayoutInfo layout() => config.options.get(.layoutInfo);
      final before = layout();

      config.reservedHeight = 30;
      expect(layout().height, 70);
      config.reservedHeight = 0;
      expect(layout(), before);

      config.modelLineCount = 1000000;
      expect(layout().lineNumbersWidth, before.lineNumbersWidth + 20);
      config.modelLineCount = 99999;
      expect(layout(), before);

      config.glyphMarginDecorationLaneCount = 2;
      expect(layout().glyphMarginWidth, 2 * before.glyphMarginWidth);
      config.glyphMarginDecorationLaneCount = 1;
      expect(layout(), before);

      config.environment = const EditorEnvironment(width: 500, height: 50);
      expect((layout().width, layout().height), (500, 50));

      config.environment = const EditorEnvironment(width: 0, height: 4.9);
      expect((layout().width, layout().height), (5, 5));

      expect(changes, everyElement({EditorOption.layoutInfo}));
      expect(changes, hasLength(8));
    });

    test('knows the number of lines of the view, for the minimap', () {
      final config = create(
        options: EditorOptions(minimap: const EditorMinimapOptions(size: .fit)),
      );
      final changes = listen(config);
      config
        ..viewLineCount = 1000
        ..viewLineCount = 1000;
      expect(changes, [
        {EditorOption.layoutInfo},
      ]);
    });

    test('computes nothing for a new line that no minimap needs', () {
      final fonts = _CountingFonts();
      addTearDown(fonts.dispose);
      for (final (minimap, isComputed) in const [
        (EditorMinimapOptions(size: .proportional), false),
        (EditorMinimapOptions(enabled: false, size: .fit), false),
        (EditorMinimapOptions(size: .fit), true),
        (EditorMinimapOptions(size: .fill), true),
      ]) {
        final config = create(
          options: EditorOptions(minimap: minimap),
          fonts: fonts,
        );
        final before = fonts.count;
        config.viewLineCount = 1000;
        expect(fonts.count - before, isComputed ? 1 : 0, reason: '$minimap');
        // It is known when another option asks for it later.
        config.updateOptions(
          EditorOptions(
            minimap: const EditorMinimapOptions(enabled: true, size: .fit),
          ),
        );
        final expected = create(
          options: EditorOptions(
            minimap: const EditorMinimapOptions(size: .fit),
          ),
          fonts: fonts,
        )..viewLineCount = 1000;
        expect(
          config.options.get(.layoutInfo),
          expected.options.get(.layoutInfo),
        );
      }
    });

    test('wraps a text of long lines for a screen reader', () {
      final config = create(
        options: EditorOptions(accessibilitySupport: .enabled),
      )..isDominatedByLongLines = true;
      expect(config.options.get(.layoutInfo).isViewportWrapping, true);
      config.isDominatedByLongLines = false;
      expect(config.options.get(.layoutInfo).isViewportWrapping, false);
    });

    test('knows its environment', () {
      const environment = EditorEnvironment(width: 1000, height: 100);
      final config = create();
      expect(config.options.get(.emptySelectionClipboard), true);
      expect(
        config.options.get(.accessibilitySupport),
        environment.accessibilitySupport,
      );
      config.environment = const EditorEnvironment(
        width: 1000,
        height: 100,
        pixelRatio: 2,
        accessibilitySupport: .enabled,
        emptySelectionClipboard: false,
      );
      expect(config.options.get(.fontInfo).pixelRatio, 2);
      expect(config.options.get(.emptySelectionClipboard), false);
      expect(
        config.options.get(.accessibilitySupport),
        AccessibilitySupport.enabled,
      );

      final all = [
        environment,
        const EditorEnvironment(width: 1, height: 100),
        const EditorEnvironment(width: 1000, height: 1),
        const EditorEnvironment(width: 1000, height: 100, pixelRatio: 2),
        const EditorEnvironment(
          width: 1000,
          height: 100,
          accessibilitySupport: .disabled,
        ),
        const EditorEnvironment(
          width: 1000,
          height: 100,
          emptySelectionClipboard: false,
        ),
      ];
      expect({...all}, hasLength(all.length));
      expect({
        environment,
        EditorEnvironment(width: double.parse('1000'), height: 100),
      }, hasLength(1));
    });

    test('follows the zoom, unless it is a small one', () {
      final fonts = store.add(_createFonts());
      final config = create(fonts: fonts);
      final simple = create(fonts: fonts, isSimpleWidget: true);
      final changes = listen(config);
      final simpleChanges = listen(simple);
      expect(config.isSimpleWidget, false);
      expect(simple.isSimpleWidget, true);

      editorZoom.level = 5;
      expect(config.options.get(.fontSize), 21);
      expect(config.options.get(.lineHeight), 28);
      expect(simple.options.get(.fontSize), 14);
      expect(changes, hasLength(1));
      expect(simpleChanges, isEmpty);
    });

    test('is not a small one unless it is told so', () {
      final config = store.add(
        EditorConfiguration(
          EditorOptions(),
          fontMeasurements: store.add(_createFonts()),
          environment: const EditorEnvironment(width: 1000, height: 100),
        ),
      );
      expect(config.isSimpleWidget, false);
    });

    test('has room for the number of one line before it knows the text', () {
      final config = create(options: EditorOptions(lineNumbersMinChars: 1));
      num width() => config.options.get(.layoutInfo).lineNumbersWidth;
      expect(width(), 10);
      config.modelLineCount = 10;
      expect(width(), 20);
      config.modelLineCount = 9;
      expect(width(), 10);
    });

    test('reads the font again when the fonts change', () {
      var width = 10.0;
      final fonts = store.add(
        FontMeasurements((_, requests) => [for (final _ in requests) width]),
      );
      final config = create(fonts: fonts);
      width = 11;
      fonts.clearAllFontInfos();
      expect(config.options.get(.fontInfo).spaceWidth, 11);
    });

    test('has the options as they were passed in', () {
      final config = create(options: EditorOptions(fontSize: 1000))
        ..updateOptions(EditorOptions(readOnly: true));
      expect(config.rawOptions.validate().get(.fontSize), 100);
      expect(config.rawOptions.validate().get(.readOnly), true);
      config.rawOptions = EditorOptions(fontSize: 20);
      expect(config.options.get(.readOnly), false);
      expect(config.options.get(.fontSize), 20);
    });

    test('hears of nothing after its end', () {
      final fonts = store.add(_createFonts());
      final config = create(fonts: fonts);
      final options = config.options;
      config.dispose();
      editorZoom.level = 1;
      tabFocus.isEnabled = true;
      fonts.clearAllFontInfos();
      expect(config.options, same(options));
    });
  });

  test('the zoom and the Tab mode tell only of a change', () {
    addTearDown(() {
      editorZoom.level = 0;
      tabFocus.isEnabled = false;
    });
    final levels = <double>[];
    final modes = <bool>[];
    store
      ..add(editorZoom.onDidChange.listen(levels.add))
      ..add(tabFocus.onDidChange.listen(modes.add));
    for (final level in [0.0, 1.0, 1.0, 21.0, 20.0, -6.0]) {
      editorZoom.level = level;
    }
    expect(levels, [1, 20, -5]);
    expect(editorZoom.factor, 0.5);
    for (final mode in [false, true, true, false]) {
      tabFocus.isEnabled = mode;
    }
    expect(modes, [true, false]);
  });
}
