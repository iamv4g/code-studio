// Upstream: src/vs/editor/test/browser/widget/codeEditorWidget.test.ts
import 'dart:async';
import 'dart:collection';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/view.dart' show ContentWidgetInView;
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../../../../platform/theme/test/common/test_theme_service.dart';
import '../../common/test_font_info.dart';
import '../../common/test_tokenization_support.dart';
import '../test_clipboard.dart';

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) {
    asked.add(font.fontSize);
    return createTestFontInfo();
  }

  /// The sizes of the fonts that were measured.
  final List<double> asked = [];
}

class _View() extends ViewEventHandler {
  final List<(Range, VerticalRevealType, bool, ScrollType)> asked = [];

  @override
  void handleEvents(List<ViewEvent> events) {
    for (final event in events) {
      if (event is ViewRevealRangeRequestEvent) {
        asked.add((
          event.range,
          event.verticalType,
          event.revealsHorizontally,
          event.scrollType,
        ));
      }
    }
  }
}

/// Keeps something for an editor.
class _Notes(final CodeEditor editor) implements IDisposable {
  static const contribution = EditorContribution(_Notes.new);

  final int created = editor.text.lineCount;
  final List<String> calls = [];
  void Function() onDispose = () {};

  @override
  void dispose() {
    calls.add('${editor.text.lineCount} lines');
    // The widgets go after it, and others have heard of the end.
    expect(editor.services.editors, isNot(contains(editor)));
    onDispose();
  }
}

/// Needs the notes, which stand before it in the list.
class _Later(CodeEditor editor) implements IDisposable {
  static const contribution = EditorContribution(_Later.new);

  final _Notes notes = editor.getContribution(_Notes.contribution)!;

  @override
  void dispose() => notes.calls.add('later');
}

/// Fails when it is made or at the end.
class _Fails(CodeEditor editor) implements IDisposable {
  static const whenMade = EditorContribution<_Fails>(_make);
  static const atTheEnd = EditorContribution(_Fails.new);

  static _Fails _make(CodeEditor editor) => throw 'made';

  @override
  void dispose() => throw 'end';
}

/// Disposes of the editor at once.
class _Ends(CodeEditor editor) implements IDisposable {
  static const contribution = EditorContribution(_Ends.new);
  static int disposed = 0;

  this {
    editor.dispose();
  }

  @override
  void dispose() => disposed++;
}

/// Runs [_act] when the editor asks how many texts were copied.
class _Copied(final void Function() _act) extends ListBase<String> {
  @override
  int get length {
    _act();
    return 0;
  }

  @override
  set length(int value) => throw UnsupportedError('length');

  @override
  String operator [](int index) => throw RangeError.index(index, this);

  @override
  void operator []=(int index, String value) => throw UnsupportedError('[]=');
}

class _Notifications implements INotificationService {
  final List<(NotificationText, List<({String label, void Function() run})>)>
  offered = [];

  @override
  void warn(String message) => throw StateError(message);

  @override
  void error(Object error) => throw StateError('$error');

  @override
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  ) => offered.add((message, choices));
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  final font = _Font();
  final themes = TestThemeService();
  final notifications = _Notifications();
  final applicationCommands = <Object>[];
  late EditorServices services;
  tearDownAll(() {
    font.dispose();
    themes.dispose();
  });
  setUp(() {
    notifications.offered.clear();
    applicationCommands.clear();
    services = EditorServices(
      fontMeasurements: font,
      themes: themes,
      scheduleAtNextAnimationFrame: (_) => Disposable.none,
      clipboard: TestClipboard(),
      notifications: notifications,
      runApplicationCommand: (id, [arguments]) =>
          applicationCommands.add((id, arguments)),
    );
    addTearDown(services.dispose);
  });

  ITextModel createText(String value) {
    final text = services.createText(value);
    addTearDown(() {
      if (!text.isDisposed) {
        text.dispose();
      }
    });
    return text;
  }

  CodeEditor create(String? value, [EditorOptions? options]) {
    final editor = CodeEditor(
      services,
      text: value == null ? null : createText(value),
      options: options,
    );
    addTearDown(editor.dispose);
    return editor;
  }

  /// What [editor] tells of its content and its cursors, in [calls].
  List<String> listen(
    CodeEditor editor, {
    String name = '',
    List<String>? calls,
    void Function()? onContent,
  }) {
    calls ??= [];
    editor.onDidChangeContent.listen((event) {
      final changes = [
        for (final change in event.changes) ...[
          change.text,
          change.rangeOffset,
          change.rangeLength,
        ],
      ];
      calls!.add('${name}contentchange(${changes.join(', ')})');
      onContent?.call();
    });
    editor.onDidChangeCursor.listen((event) {
      final Position(:lineNumber, :column) = event.selections.first.position;
      calls!.add('${name}cursorchange($lineNumber, $column)');
    });
    return calls;
  }

  group('CodeEditorWidget', () {
    group('tabFocusMode', () {
      setUp(() => tabFocus.isEnabled = false);
      tearDown(() => tabFocus.isEnabled = false);

      for (final tabFocusMode in [null, false, true]) {
        test('tabMovesFocus follows the effective mode with '
            'tabFocusMode=${tabFocusMode ?? 'undefined'}', () {
          final editor = create(
            null,
            EditorOptions(tabFocusMode: tabFocusMode),
          );
          final states = <bool>[];
          // Upstream also asks the context key tabMovesFocus, by which it finds
          // the command of the key Tab. Here the command itself asks the option.
          void recordState() => states.add(editor.getOption(.tabFocusMode));

          recordState();
          tabFocus.isEnabled = false;
          recordState();
          tabFocus.isEnabled = true;
          recordState();
          tabFocus.isEnabled = false;
          recordState();
          editor.updateOptions(EditorOptions(tabFocusMode: true));
          recordState();
          tabFocus.isEnabled = false;
          recordState();
          editor.updateOptions(EditorOptions(tabFocusMode: false));
          recordState();

          final initialValue = tabFocusMode ?? false;
          expect(states, [
            initialValue,
            initialValue,
            true,
            initialValue,
            true,
            true,
            false,
          ]);
        });
      }
    });

    test(
      'preserves the documentation link when the cursor limit is reached',
      () {
        create('first\nsecond', EditorOptions(multiCursorLimit: 1)).selections =
            const [Selection(1, 2, 1, 2), Selection(2, 2, 2, 2)];
        final (message, choices) = notifications.offered.single;
        expect(
          '$message',
          'The number of cursors has been limited to 1. Consider using find '
              'and replace for larger changes or increase the editor multi cursor '
              'limit setting.',
        );
        expect(message.parts.where((part) => part.link != null), [
          (
            text: 'find and replace',
            link:
                'https://code.visualstudio.com/docs/editor/codebasics'
                '#_find-and-replace',
          ),
        ]);
        expect(
          [for (final choice in choices) choice.label],
          ['Find and Replace', 'Increase Multi Cursor Limit'],
        );
        for (final choice in choices) {
          choice.run();
        }
        expect(applicationCommands, hasLength(2));
      },
    );

    test('onDidChangeModelDecorations', () {
      final editor = create('');
      var invoked = false;
      editor.onDidChangeDecorations.listen((_) => invoked = true);
      editor.text.deltaDecorations(const [], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(description: 'test'),
        ),
      ]);
      expect(invoked, isTrue);
    });

    test('onDidChangeModelLanguage', () {
      final editor = create('');
      services.languages.registerLanguage(
        const LanguageExtensionPoint(id: 'testMode'),
      );
      var invoked = false;
      editor.onDidChangeLanguage.listen((_) => invoked = true);
      editor.text.setLanguage('testMode');
      expect(invoked, isTrue);
    });

    test('onDidChangeModelLanguageConfiguration', () {
      final editor = create('');
      services.languages.registerLanguage(
        const LanguageExtensionPoint(id: 'testMode'),
      );
      editor.text.setLanguage('testMode');
      var invoked = false;
      editor.onDidChangeLanguageConfiguration.listen((_) => invoked = true);
      services.languageConfigurations.register(
        'testMode',
        const LanguageConfiguration(brackets: [(open: '(', close: ')')]),
      );
      expect(invoked, isTrue);
    });

    test('onDidChangeModelContent', () {
      final editor = create('');
      var invoked = false;
      editor.onDidChangeContent.listen((_) => invoked = true);
      editor.viewModel.type('hello', 'test');
      expect(invoked, isTrue);
    });

    test('onDidChangeModelOptions', () {
      final editor = create('');
      var invoked = false;
      editor.onDidChangeTextOptions.listen((_) => invoked = true);
      editor.text.updateOptions(tabSize: 3);
      expect(invoked, isTrue);
    });

    test('issue #145872 - Model change events are emitted before the selection updates', () {
      final editor = create('');
      Selection? observedSelection;
      editor.onDidChangeContent.listen(
        (_) => observedSelection = editor.selection,
      );
      editor.viewModel.type('hello', 'test');
      expect(observedSelection, const Selection(1, 6, 1, 6));
    });

    test('monaco-editor issue #2774 - Wrong order of events onDidChangeModelContent and onDidChangeCursorSelection on redo', () {
      final editor = create('');
      final calls = listen(editor);
      editor.viewModel.type('a', 'test');
      editor.text
        ..undo()
        ..redo();
      expect(calls, [
        'contentchange(a, 0, 0)',
        'cursorchange(1, 2)',
        'contentchange(, 0, 1)',
        'cursorchange(1, 1)',
        'contentchange(a, 0, 0)',
        'cursorchange(1, 2)',
      ]);
    });

    void checkOrder({required bool addsDecorations}) {
      final editor = create('');
      final calls = listen(
        editor,
        name: 'listener1 - ',
        onContent: () {
          if (addsDecorations) {
            editor.changeDecorations(
              (accessor) => accessor.deltaDecorations(const [], [
                ModelDeltaDecoration(
                  range: const Range(1, 1, 1, 1),
                  options: ModelDecorationOptions(description: 'test'),
                ),
              ]),
            );
          }
        },
      );
      listen(editor, name: 'listener2 - ', calls: calls);
      editor.viewModel.type('a', 'test');
      expect(calls, [
        'listener1 - contentchange(a, 0, 0)',
        'listener2 - contentchange(a, 0, 0)',
        'listener1 - cursorchange(1, 2)',
        'listener2 - cursorchange(1, 2)',
      ]);
    }

    test(
      'issue #146174: Events delivered out of order when adding decorations in content change listener (1 of 2)',
      () => checkOrder(addsDecorations: false),
    );

    test(
      'issue #146174: Events delivered out of order when adding decorations in content change listener (2 of 2)',
      () => checkOrder(addsDecorations: true),
    );

    test(
      'getBottomForLineNumber should handle invalid line numbers gracefully',
      () {
        final editor = create('line1\nline2\nline3');
        // Test with lineNumber greater than line count
        expect(editor.getBottomForLineNumber(100), greaterThanOrEqualTo(0));
        // Test with lineNumber less than 1
        expect(editor.getBottomForLineNumber(0), greaterThanOrEqualTo(0));
        // Test with negative lineNumber
        expect(editor.getBottomForLineNumber(-5), greaterThanOrEqualTo(0));
        // Test with valid lineNumber should still work
        expect(editor.getBottomForLineNumber(2), greaterThan(0));
      },
    );
  });

  group('not in upstream', () {
    test('a text that is disposed of while it changes is let go at once', () {
      final editor = create('abc');
      final text = editor.text;
      final viewModel = editor.viewModel;
      final texts = <Object?>[];
      editor.onDidChangeText.listen((event) => texts.add(event.newText));
      final seen = <Object>[];
      editor.onDidChangeContent.listen((_) {
        text.dispose();
        seen.add((viewModel.isDisposed, editor.viewModel == viewModel));
      });
      editor.type('x');
      expect(seen, [(true, false)]);
      expect(texts, [null]);
      expect(editor.hasOpenText, isFalse);
      expect(editor.text.getValue(), '');
      expect(viewModel.isDisposed, isTrue);
      // It goes on with the next one.
      editor.setText(createText('next'));
      editor.type('x');
      expect(editor.text.getValue(), 'xnext');
    });

    final edits = <String, void Function(CodeEditor editor)>{
      'typing': (editor) => editor.type('xyz'),
      'pasting': (editor) => editor.paste('xyz', pasteOnNewLine: false),
      'an edit': (editor) => editor.edit([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x'),
      ], selections: (_) => const [Selection(1, 2, 1, 2)]),
      'a command': (editor) => editor.runCommand('deleteRight'),
      'undo': (editor) => editor.runCommand('undo'),
    };
    for (final MapEntry(key: name, value: edit) in edits.entries) {
      test('a listener of the text can dispose of it during $name', () {
        final editor = create('abc')..type('q');
        final text = editor.text;
        text.onDidChangeContent.listen((_) {
          if (!text.isDisposed) {
            text.dispose();
          }
        });
        edit(editor);
        expect(editor.hasOpenText, isFalse);
        expect(editor.text.isDisposed, isFalse);
      });

      test('a listener of the text can show another during $name', () {
        final editor = create('abc')..type('q');
        final text = editor.text;
        final next = createText('next');
        text.onDidChangeContent.listen((_) => editor.setText(next));
        edit(editor);
        expect(editor.text, next);
        expect(next.getValue(), 'next');
        expect(text.getAllDecorations(), isEmpty);
        expect(text.isAttachedToEditor, isFalse);
      });
    }

    for (final id in ['undo', 'redo']) {
      test('a listener of the cursor can dispose of the text on $id', () {
        final editor = create('abc')..type('q');
        if (id == 'redo') {
          editor.runCommand('undo');
        }
        var heard = 0;
        editor.onDidChangeCursor.listen((_) {
          heard++;
          editor.text.dispose();
        });
        // Nobody has to be told of an error.
        editor.runCommand(id);
        expect(heard, 1);
        expect(editor.hasOpenText, isFalse);
      });
    }

    for (final event in ['size', 'options']) {
      test('a listener of the $event can dispose of the text', () {
        final editor = create(
          'line\n' * 98,
          EditorOptions(lineNumbersMinChars: 1),
        );
        final errors = expectReportedErrors();
        var heard = 0;
        void dispose(_) {
          if (heard++ == 0) {
            editor.text.dispose();
          }
        }

        // The number of the last line gets a digit more.
        event == 'size'
            ? editor.onDidChangeContentSize.listen(dispose)
            : editor.onDidChangeOptions.listen(dispose);
        // Typing goes through the commands, an edit does not.
        event == 'size'
            ? editor.edit([
                const SingleEditOperation(
                  range: Range(1, 1, 1, 1),
                  text: '\n\n',
                ),
              ])
            : editor.type('\n\n');
        expect(heard, 1);
        expect(editor.hasOpenText, isFalse);
        // What was left of the edit did not go on for the text that is gone.
        editor.setText(createText('one'));
        expect(
          editor.getOption(.layoutInfo).lineNumbersWidth,
          create(
            'one',
            EditorOptions(lineNumbersMinChars: 1),
          ).getOption(.layoutInfo).lineNumbersWidth,
        );
        expect(errors, isEmpty);
      });
    }

    test('tells of the options for a text when it shows that text', () {
      final editor = create('one', EditorOptions(lineNumbersMinChars: 1));
      final log = <Object>[];
      editor
        ..onDidChangeOptions.listen(
          (event) => log.add((
            event.hasChanged(.layoutInfo),
            editor.text.lineCount,
            editor.viewModel.isDisposed,
          )),
        )
        ..onDidChangeText.listen((_) => log.add('text'));
      editor.setText(createText('\n' * 99));
      expect(log, ['text', (true, 100, false)]);
    });

    test('its own text can be disposed of like any other', () {
      final editor = create(null);
      final placeholder = editor.text..dispose();
      expect(editor.text, isNot(placeholder));
      expect(editor.text.isDisposed, isFalse);
      expect(editor.hasOpenText, isFalse);
    });

    test('a listener can dispose of the text or the editor before', () {
      final editor = create('one');
      final next = createText('two');
      final shown = <Object?>[];
      editor
        ..onWillChangeText.listen((event) => event.newText?.dispose())
        ..onDidChangeText.listen((event) => shown.add(event.newText))
        ..setText(next);
      expect(shown, [null]);
      expect(editor.hasOpenText, isFalse);

      final other = create('one');
      final log = <Object>[];
      other
        ..onWillChangeText.listen((_) => other.dispose())
        ..onDidChangeText.listen(log.add)
        ..setText(createText('two'));
      expect(log, isEmpty);
      expect(other.isDisposed, isTrue);
    });

    test('nobody can type without an open text', () {
      final editor = create(null);
      final calls = listen(editor);
      var attempts = 0;
      editor.onDidAttemptReadOnlyEdit.listen((_) => attempts++);
      final placeholder = editor.text;
      expect(editor.hasOpenText, isFalse);
      editor
        ..onWillType.listen((_) => calls.add('type'))
        ..onDidType.listen((_) => calls.add('type'))
        ..onDidPaste.listen((_) => calls.add('paste'))
        ..onDidChangeComposition.listen((_) => calls.add('composition'));
      editor
        ..type('x')
        ..startComposition()
        ..compositionType(
          'x',
          replacePrevCharCount: 0,
          replaceNextCharCount: 0,
          positionDelta: 0,
        )
        ..endComposition()
        ..paste('x', pasteOnNewLine: false)
        ..cut();
      expect(
        editor.edit([
          const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x'),
        ]),
        isFalse,
      );
      for (final id in ['tab', 'lineBreakInsert', 'deleteLeft', 'undo']) {
        expect(editor.runCommand(id).status, CommandStatus.ran);
      }
      expect(placeholder.getValue(), '');
      expect(calls, isEmpty);
      expect(textToCopy(editor.viewModel), isNull);
      // It is no setting of the user.
      expect(attempts, 0);
      expect(editor.getOption(.readOnly), isFalse);

      editor.setText(createText('a'));
      expect(placeholder.isDisposed, isTrue);
      calls.clear();
      editor.type('x');
      expect(editor.text.getValue(), 'xa');
    });

    group('who hears of the brackets that a key asks for', () {
      const first = Selection(1, 1, 1, 1);
      const second = Selection(2, 1, 2, 1);

      /// Types a bracket with cursors at [before]. In the middle of it, before the
      /// text changes, somebody moves them to [meanwhile].
      CodeEditor type(List<Selection> before, List<Selection> meanwhile) {
        final editor = create('\n\nlast')
          ..viewModel.hasFocus = true
          ..selections = before;
        var count = 0;
        editor.text.bracketPairs.onDidChange.listen((_) {
          if (count++ > 0) return;
          expect(editor.text.getValue(), '\n\nlast');
          editor.selections = meanwhile;
        });
        editor.type('(');
        expect(count, isPositive);
        return editor;
      }

      for (final (name, before, meanwhile) in const [
        ('add a cursor', [first], [Selection(3, 5, 3, 5), second]),
        ('take one away', [first, second], [Selection(3, 5, 3, 5)]),
        ('move the only one', [first], [Selection(3, 1, 3, 5)]),
      ]) {
        test('can $name, and the key counts for those before', () {
          final editor = type(before, meanwhile);
          final typed = before.length == 1 ? '()\n\nlast' : '()\n()\nlast';
          final after = [
            for (final Selection(positionLineNumber: line) in before)
              Selection(line, 2, line, 2),
          ];
          expect(editor.text.getValue(), typed);
          expect(editor.selections, after);
          // Each cursor knows the pair that it is in, and types over its end.
          final other = type(before, meanwhile)..type(')');
          expect(other.text.getValue(), typed);
          // Also in the history.
          editor.text.undo();
          expect(editor.text.getValue(), '\n\nlast');
          expect(editor.selections, before);
          editor.text.redo();
          expect(editor.text.getValue(), typed);
          expect(editor.selections, after);
        });
      }
    });

    test('who has heard of the focus hears that it is gone, also when another '
        'text comes first', () {
      final editor = create('one'), next = createText('two');
      final log = <Object>[];
      editor
        ..onDidChangeTextFocus.listen(log.add)
        ..onDidChangeText.listen((_) => log.add('text'))
        // The event of the focus waits behind that of the cursor.
        ..onDidChangeContent.listen((_) => editor.viewModel.hasFocus = false)
        ..onDidChangeCursor.listen((_) => editor.setText(next));
      editor.viewModel.hasFocus = true;
      editor.type('x');
      expect(editor.text, next);
      expect(editor.hasTextFocus, isFalse);
      expect(log, [true, false, 'text']);
      editor.viewModel.hasFocus = true;
      expect(log, [true, false, 'text', true]);
    });

    test('another text keeps the options, the focus and who listens', () {
      final editor = create('one', EditorOptions(readOnly: true));
      final log = <Object>[];
      editor
        ..onWillChangeText.listen((event) {
          log.add(('will', editor.text == event.oldText));
        })
        ..onDidChangeText.listen((event) {
          log.add(('did', editor.text == event.newText));
        })
        ..onDidChangeTextFocus.listen((hasFocus) => log.add(hasFocus))
        ..onDidChangeCursor.listen((_) => log.add('cursor'));
      editor.viewModel.hasFocus = true;
      final old = editor.viewModel;
      final second = createText('two');
      editor.setText(second);
      expect(log, [true, ('will', true), ('did', true)]);
      expect(old.isDisposed, isTrue);
      expect(editor.hasTextFocus, isTrue);
      expect(editor.getOption(.readOnly), isTrue);
      editor.setText(second);
      expect(log, hasLength(3));
      editor.selection = const Selection(1, 2, 1, 3);
      expect(log.last, 'cursor');
      editor.viewModel.hasFocus = false;
      expect(log.last, false);
    });

    test('its zones follow the text without a view, and end with it', () {
      final editor = create('one\ntwo\nthree');
      final zones = editor.zones;
      final zone = ViewZone(afterLineNumber: 2);
      zones.changeZones((change) => change.add(zone));
      int height() => editor.viewModel.viewLayout.scrollHeight;
      final before = height();
      editor.text.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'zero\n'),
      ]);
      expect(zone.afterLineNumber, 3);
      expect(height(), greaterThan(before));

      editor.setText(createText('one\ntwo\nthree\nfour'));
      expect(editor.zones, isNot(same(zones)));
      expect(editor.viewModel.viewLayout.whitespaces, isEmpty);
      // It belongs to no editor any more, and can go into another one.
      editor.zones.changeZones((change) => change.add(zone));
      expect(editor.viewModel.viewLayout.whitespaces, hasLength(1));
    });

    test('the width for its widgets is no event of the text before', () {
      final editor = create('one');
      final overlay = OverlayWidget(minContentWidth: 5000);
      editor.overlayWidgets.add(overlay);
      final other = createText('two');
      final heard = <String>[];
      void tell(String event) => heard.add('$event ${editor.text.getValue()}');
      final listeners = [
        editor.onDidScroll.listen((_) => tell('scroll')),
        editor.onDidChangeContentSize.listen((_) => tell('size')),
        editor.onDidChangeText.listen((_) => tell('text')),
      ];
      editor.setText(other);
      expect(heard, ['text two']);
      expect(editor.viewModel.viewLayout.scrollWidth, 5000);
      heard.clear();
      overlay.minContentWidth = 6000;
      expect(heard, contains('size two'));
      for (final listener in listeners) {
        listener.dispose();
      }
    });

    test('its widgets are where the text is now, not where it scrolls to', () {
      final editor = create(
        'one\n' * 200,
        EditorOptions(smoothScrolling: true),
      );
      editor.contentWidgets.add(
        ContentWidget(
          position: const ContentWidgetPosition(
            Position(1, 1),
            preference: .below,
          ),
        ),
      );
      // The frames in which it goes there do not come.
      final layout = editor.viewModel.viewLayout
        ..setScrollPosition(.immediate, scrollTop: 10)
        ..setScrollPosition(.smooth, scrollTop: 500);
      expect(layout.futureViewport.top, 500);
      final [it] = editor.contentWidgets.findInView(
        startLineNumber: 1,
        endLineNumber: 9,
        getLeftOf: (_) => 0,
      );
      expect(it.top, -10);
    });

    test('its widgets stay with another text, and end with it', () {
      final editor = create('one\ntwo\nthree');
      final widget = ContentWidget(
        position: const ContentWidgetPosition(
          Position(3, 5),
          preference: .below,
        ),
      );
      final overlay = OverlayWidget(minContentWidth: 5000);
      editor.contentWidgets.add(widget);
      editor.overlayWidgets.add(overlay);
      int width() => editor.viewModel.viewLayout.scrollWidth;
      List<ContentWidgetInView> find() => editor.contentWidgets.findInView(
        startLineNumber: 1,
        endLineNumber: editor.viewModel.lineCount,
        getLeftOf: (_) => 0,
      );
      expect(width(), 5000);
      expect(find(), hasLength(1));
      final first = editor.text
        ..applyEdits([
          const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'zero\n'),
        ]);
      expect(widget.position!.position, const Position(4, 5));

      editor.setText(createText('one\ntwo'));
      expect(widget.position!.position, const Position(2, 4));
      expect(width(), 5000);
      expect(find(), hasLength(1));
      first.setValue('');
      expect(widget.position!.position, const Position(2, 4));

      editor.setText(null);
      expect(editor.contentWidgets.all, [widget]);
      expect(find(), isEmpty);
      expect(width(), lessThan(5000));
      editor.setText(createText('one\ntwo'));
      expect(find(), hasLength(1));
      expect(width(), 5000);

      editor.dispose();
      final other = create('one\ntwo');
      other.contentWidgets.add(widget);
      other.overlayWidgets.add(overlay);
      expect(other.contentWidgets.contains(widget), isTrue);
    });

    group('contributions', () {
      EditorServices createServices(
        List<EditorContribution<IDisposable>> contributions,
      ) {
        final services = EditorServices(
          fontMeasurements: font,
          themes: themes,
          scheduleAtNextAnimationFrame: (_) => Disposable.none,
          clipboard: TestClipboard(),
          contributions: contributions,
        );
        addTearDown(services.dispose);
        return services;
      }

      test('each editor has its own, and a command finds it', () {
        final services = createServices(const [_Notes.contribution]);
        final heard = <int>[];
        services.onDidAddEditor.listen((editor) {
          // It is there before others hear of the editor.
          heard.add(editor.getContribution(_Notes.contribution)!.created);
        });
        final text = createText('one\ntwo');
        final one = CodeEditor(services, text: text);
        final other = CodeEditor(services);
        addTearDown(other.dispose);
        final notes = one.getContribution(_Notes.contribution)!;
        expect(notes.editor, one);
        expect(notes.created, 2, reason: 'the lines of the first text');
        expect(heard, [2, 1]);
        expect(one.getContribution(_Notes.contribution), same(notes));
        expect(other.getContribution(_Notes.contribution), isNot(same(notes)));
        expect(one.getContribution(_Later.contribution), isNull);

        one.dispose();
        expect(one.getContribution(_Notes.contribution), isNull);
        expect(other.getContribution(_Notes.contribution)!.calls, isEmpty);
      });

      test('are made and disposed of in their order, with the text there', () {
        final services = createServices(const [
          _Notes.contribution,
          _Later.contribution,
        ]);
        final editor = CodeEditor(services, text: createText('one\ntwo'));
        final notes = editor.getContribution(_Notes.contribution)!;
        expect(editor.getContribution(_Later.contribution)!.notes, notes);
        var isGone = false;
        editor.onDidDispose.listen((_) => isGone = true);
        notes.onDispose = () => expect(isGone, isFalse);
        editor
          ..dispose()
          ..dispose();
        expect(notes.calls, ['2 lines', 'later']);
      });

      test('the one that fails does not harm the editor and the others', () {
        final reported = expectReportedErrors();
        final services = createServices(const [
          _Fails.whenMade,
          _Fails.atTheEnd,
          _Notes.contribution,
        ]);
        final text = createText('one\ntwo');
        final editor = CodeEditor(services, text: text);
        expect(reported, ['made']);
        expect(services.editors, [editor]);
        expect(editor.getContribution(_Fails.whenMade), isNull);
        final notes = editor.getContribution(_Notes.contribution)!;
        var isGone = false;
        editor.onDidDispose.listen((_) => isGone = true);
        editor.dispose();
        expect(reported, ['made', 'end']);
        expect(notes.calls, ['2 lines']);
        expect(isGone, isTrue);
      });

      test('one that is there twice is made once', () {
        final services = createServices(const [
          _Notes.contribution,
          _Later.contribution,
          _Notes.contribution,
        ]);
        final editor = CodeEditor(services, text: createText('one'));
        final notes = editor.getContribution(_Notes.contribution)!;
        expect(editor.getContribution(_Later.contribution)!.notes, notes);
        editor.dispose();
        expect(notes.calls, ['1 lines', 'later']);
      });

      test('one can dispose of the editor when it is made', () {
        final services = createServices(const [
          _Notes.contribution,
          _Ends.contribution,
          _Fails.whenMade,
        ]);
        final added = <CodeEditor>[];
        services.onDidAddEditor.listen(added.add);
        _Ends.disposed = 0;
        final editor = CodeEditor(services, text: createText('one'));
        expect(editor.isDisposed, isTrue);
        expect(_Ends.disposed, 1);
        expect(added, isEmpty);
        expect(services.editors, isEmpty);
      });
    });

    test('who changes the zones can let go of the text', () {
      final editor = create('one\ntwo');
      final zone = ViewZone(afterLineNumber: 1);
      editor.zones.changeZones((change) {
        change.add(zone);
        editor.text.dispose();
      });
      expect(editor.hasOpenText, isFalse);
      expect(editor.viewModel.viewLayout.whitespaces, isEmpty);
      editor.setText(createText('three'));
      editor.zones.changeZones((change) => change.add(zone));
      expect(editor.viewModel.viewLayout.whitespaces, hasLength(1));
    });

    test('its decorations leave the text with it', () {
      final editor = create('one');
      final text = editor.text;
      final other = CodeEditor(services, text: text);
      addTearDown(other.dispose);
      for (final it in [editor, other]) {
        it.changeDecorations(
          (accessor) => accessor.addDecoration(
            const Range(1, 1, 1, 2),
            ModelDecorationOptions(description: '${it.id}'),
          ),
        );
      }
      List<String> names() => [
        for (final it in text.getAllDecorations())
          if (int.tryParse(it.options.description) != null)
            it.options.description,
      ];
      expect(names(), unorderedEquals(['${editor.id}', '${other.id}']));
      final onChange = <List<String>>[];
      editor.onDidChangeText.listen((_) => onChange.add(names()));
      editor.setText(null);
      // Who hears of the change can still look at them.
      expect(onChange.single, hasLength(2));
      expect(names(), ['${other.id}']);
      other.dispose();
      expect(names(), isEmpty);
      expect(text.isDisposed, isFalse);
      expect(text.isAttachedToEditor, isFalse);
    });

    test('it refuses a text that is gone, and any after its own end', () {
      final editor = create('one');
      final gone = createText('two')..dispose();
      expect(() => editor.setText(gone), throwsA(isA<BugIndicatingError>()));
      expect(editor.text.getValue(), 'one');
      var disposed = 0;
      editor.onDidDispose.listen((_) => disposed++);
      editor
        ..dispose()
        ..dispose();
      expect(disposed, 1);
      expect(
        () => editor.setText(createText('two')),
        throwsA(isA<BugIndicatingError>()),
      );
    });

    test('a listener can show yet another text before the change', () {
      final editor = create('one');
      final second = createText('two'), third = createText('three');
      var isFirst = true;
      editor.onWillChangeText.listen((_) {
        if (isFirst) {
          isFirst = false;
          editor.setText(third);
        }
      });
      final shown = <Object?>[];
      editor.onDidChangeText.listen((event) => shown.add(event.newText));
      editor.setText(second);
      expect(shown, [third, second]);
      expect(editor.text, second);
      expect(third.isAttachedToEditor, isFalse);
      expect(second.attachedEditorCount, 1);
    });

    test('tells what the user types, and what a program changes not', () {
      final editor = create('abc');
      final log = <Object>[];
      editor
        ..onWillType.listen((text) => log.add(('will', text)))
        ..onDidChangeContent.listen((_) => log.add('content'))
        ..onDidType.listen((text) => log.add(('did', text)))
        ..onDidChangeComposition.listen((isOn) => log.add(('composes', isOn)))
        ..onDidPaste.listen(
          (event) => log.add((event.range, event.languageId)),
        );
      editor.type('x');
      expect(log, [('will', 'x'), 'content', ('did', 'x')]);
      log.clear();
      editor.type('');
      editor.edit([
        const SingleEditOperation(range: Range(1, 1, 1, 2), text: 'y'),
      ]);
      expect(log, ['content']);
      log.clear();
      editor
        ..position = const Position(1, 2)
        ..paste('1\n23', pasteOnNewLine: false, mode: 'dart');
      expect(log, ['content', (const Range(1, 2, 2, 3), 'dart')]);
      log.clear();
      editor.startComposition();
      expect(editor.isComposing, isTrue);
      editor.endComposition();
      expect(editor.isComposing, isFalse);
      expect(log, [('composes', true), ('composes', false)]);
      log.clear();
      editor
        ..startComposition()
        ..setText(createText('another'));
      expect(log, [('composes', true), ('composes', false)]);
      expect(editor.isComposing, isFalse);
      editor.endComposition();
      expect(log, hasLength(2));
    });

    test(
      'a line that goes above that of the cursor is where it is said to be',
      () {
        final editor = create('one\n  two');
        final ranges = <Range>[];
        editor.onDidPaste.listen((event) => ranges.add(event.range));
        void paste(
          Selection selection,
          String text, {
          bool pasteOnNewLine = true,
        }) {
          editor
            ..selection = selection
            ..paste(text, pasteOnNewLine: pasteOnNewLine);
          final Selection(:startPosition) = editor.selection;
          expect(ranges, hasLength(1));
          expect(ranges.single.endLineNumber, startPosition.lineNumber);
        }

        paste(const Selection(2, 4, 2, 4), 'x\n');
        expect(editor.text.getValue(), 'one\nx\n  two');
        expect(editor.selection, const Selection(3, 4, 3, 4));
        expect(ranges.single, const Range(2, 1, 3, 1));
        ranges.clear();
        // Not in place of a selection, nor without the wish, nor for several lines
        paste(const Selection(3, 3, 3, 5), 'y\n');
        expect(ranges.single, const Range(3, 3, 4, 1));
        ranges.clear();
        paste(const Selection(1, 2, 1, 2), 'z\n', pasteOnNewLine: false);
        expect(ranges.single, const Range(1, 2, 2, 1));
        ranges.clear();
        paste(const Selection(1, 2, 1, 2), 'z\nz');
        expect(ranges.single, const Range(1, 2, 2, 2));
      },
    );

    test('a read-only text has no line that was pasted', () {
      final editor = create('abc')
        ..updateOptions(EditorOptions(readOnly: true));
      final ranges = <Range>[];
      editor
        ..onDidPaste.listen((event) => ranges.add(event.range))
        ..position = const Position(1, 2)
        ..paste('x\n', pasteOnNewLine: true);
      expect(ranges, [const Range(1, 2, 1, 2)]);
    });

    test('no text is said to be pasted into another one', () {
      final editor = create('abc');
      final next = createText('');
      var pasted = 0;
      editor
        ..onDidChangeContent.listen((_) => editor.setText(next))
        ..onDidPaste.listen((_) => pasted++)
        ..paste('x', pasteOnNewLine: false);
      expect(editor.text, next);
      expect(pasted, 0);
    });

    test('edits put the cursors where they are told and can be undone', () {
      final editor = create('abc');
      editor.edit([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'xy'),
      ], selections: (_) => const [Selection(1, 2, 1, 3)]);
      expect(editor.selection, const Selection(1, 2, 1, 3));
      editor.pushUndoStop();
      editor.edit([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'z'),
      ]);
      editor.runCommand('undo');
      expect(editor.text.getValue(), 'xyabc');
      editor.updateOptions(EditorOptions(readOnly: true));
      expect(
        editor.edit([
          const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'z'),
        ]),
        isFalse,
      );
      var attempts = 0;
      editor.onDidAttemptReadOnlyEdit.listen((_) => attempts++);
      editor.type('q');
      expect(attempts, 1);
      expect(editor.text.getValue(), 'xyabc');
    });

    test('goes back to where it was', () {
      final editor = create('line\n' * 100)
        ..configuration.environment = const EditorEnvironment(
          width: 300,
          height: 190,
        );
      final text = editor.text;
      editor
        ..selections = const [Selection(50, 1, 50, 3), Selection(60, 2, 60, 2)]
        ..scrollTo(top: 805);
      final state = editor.saveViewState();
      editor
        ..setText(createText('other'))
        ..setText(text);
      expect(editor.scrollTop, 0);
      expect(editor.selections, const [Selection(1, 1, 1, 1)]);
      editor.restoreViewState(state);
      expect(editor.scrollTop, 805);
      expect(editor.selections, state.selections);
      expect(editor.visibleRanges.single.startLineNumber, 44);
    });

    test('a listener that changes the text is heard after the others', () {
      final editor = create('');
      var isFirst = true;
      editor.onDidChangeContent.listen((_) {
        if (isFirst) {
          isFirst = false;
          editor.viewModel.type('b', 'test');
        }
      });
      final calls = listen(editor);
      editor.viewModel.type('a', 'test');
      // The two changes of the cursors are one, as in upstream.
      expect(calls, [
        'contentchange(a, 0, 0)',
        'cursorchange(1, 3)',
        'contentchange(b, 1, 0)',
      ]);
      expect(editor.text.getValue(), 'ab');
    });

    test('what is typed goes on in the text that a listener has left', () {
      final editor = create(''), other = create(null);
      final text = editor.text;
      final next = createText('next');
      other.setText(text);
      text.onDidChangeContent.listen((_) => editor.setText(next));
      editor.type('(xyz)');
      expect(text.getValue(), '(xyz)');
      expect(next.getValue(), 'next');
      expect(editor.text, next);
      // Nothing of the editor is left there.
      other.setText(null);
      expect(text.getAllDecorations(), isEmpty);
    });

    test('also over several lines, for several cursors and composed', () {
      String result(String value, void Function(CodeEditor editor) change) {
        final editor = create(value, EditorOptions(wordWrap: .on));
        final text = editor.text;
        text.onDidChangeContent.listen(
          (_) => editor.setText(createText('next')),
        );
        change(editor);
        expect(text.getAllDecorations(), isEmpty);
        return text.getValue();
      }

      expect(result('abc', (it) => it.type('x\ny\nz')), 'x\ny\nzabc');
      expect(
        result(
          'a\nb',
          (it) => it
            ..selections = const [Selection(1, 2, 1, 2), Selection(2, 2, 2, 2)]
            ..type('x\ny'),
        ),
        'ax\ny\nbx\ny',
      );
      expect(
        result(
          'abc',
          (it) => it
            ..startComposition()
            ..compositionType(
              'x',
              replacePrevCharCount: 0,
              replaceNextCharCount: 0,
              positionDelta: 0,
            ),
        ),
        'xabc',
      );
    });

    test('the empty text does not count for the options', () {
      final editor = create(null)
        ..onDidChangeOptions.listen((_) => fail('No option has changed'));
      editor.text.setValue('\n' * 200000);
    });

    test('without an open text the options stay as they were', () {
      final editor = create(
        'a\n' * 500,
        EditorOptions.fromJson(const {
          'minimap': {'size': 'fit'},
        }),
      );
      editor.configuration.environment = const EditorEnvironment(
        width: 600,
        height: 300,
      );
      final layout = editor.getOption(.layoutInfo);
      editor
        ..onDidChangeOptions.listen((_) => fail('No option has changed'))
        ..setText(null);
      expect(editor.getOption(.layoutInfo), layout);
    });

    test('long lines are wrapped for a screen reader', () {
      final options = EditorOptions(accessibilitySupport: .enabled);
      bool isWrapped(CodeEditor editor) =>
          editor.getOption(.layoutInfo).isViewportWrapping;
      expect(isWrapped(create('short', options)), isFalse);
      final editor = create('x' * 20000, options);
      expect(isWrapped(editor), isTrue);
      editor.setText(createText('short'));
      expect(isWrapped(editor), isFalse);
    });

    test('it has no size before a view gives it one', () {
      final EditorEnvironment(:width, :height) = create('one')
          .configuration
          .environment;
      expect((width, height), (0, 0));
    });

    test('a text that was left in its edit does not count for the options', () {
      final long = services.createText('a\n' * 99999);
      final short = services.createText('a');
      addTearDown(long.dispose);
      addTearDown(short.dispose);
      final editor = create(null)..setText(short);
      int width() =>
          editor.configuration.options.get(.layoutInfo).lineNumbersWidth;
      final expected = width();
      editor.setText(long);
      expect(width(), greaterThan(expected));
      editor.onDidChangeContentSize.listen((_) => editor.setText(short));
      long.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
      ]);
      expect(editor.text, short);
      expect(width(), expected);
    });

    test('a listener cannot show a text again that is about to go', () {
      final editor = create('one');
      final text = editor.text;
      final errors = <Object>[];
      editor.onDidChangeText.listen((event) {
        if (event.newText == null) {
          try {
            editor.setText(event.oldText);
          } on BugIndicatingError catch (error) {
            errors.add(error);
          }
        }
      });
      text.dispose();
      expect(errors, hasLength(1));
      expect(editor.hasOpenText, isFalse);
      editor
        ..type('x')
        ..setText(createText('two'))
        ..type('x');
      expect(editor.text.getValue(), 'xtwo');
    });

    test('a text that is about to go is not shown', () {
      final editor = create('one');
      final next = createText('two');
      final shown = <Object?>[];
      next.onWillDispose.listen((_) {
        expect(next.isDisposing, isTrue);
        expect(next.isDisposed, isFalse);
        expect(() => editor.setText(next), throwsA(isA<BugIndicatingError>()));
      });
      editor
        ..onDidChangeText.listen((event) => shown.add(event.newText))
        ..onWillChangeText.listen((_) => next.dispose())
        ..setText(next);
      expect(shown, [null]);
      expect(editor.hasOpenText, isFalse);
    });

    test('after its end it changes nothing in the text', () {
      final editor = create('one')..type('x');
      final text = editor.text;
      editor
        ..startComposition()
        ..dispose();
      for (final id in ['undo', 'redo', 'cursorRight', 'deleteRight']) {
        expect(editor.runCommand(id).status, CommandStatus.disabled);
      }
      expect(editor.hasOpenText, isFalse);
      expect(editor.isComposing, isFalse);
      expect(
        editor.edit([
          const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x'),
        ]),
        isFalse,
      );
      expect(
        editor.changeDecorations(
          (accessor) => accessor.addDecoration(
            const Range(1, 1, 1, 2),
            ModelDecorationOptions(description: 'test'),
          ),
        ),
        isNull,
      );
      editor
        ..type('x')
        ..paste('x', pasteOnNewLine: false)
        ..compositionType(
          'x',
          replacePrevCharCount: 0,
          replaceNextCharCount: 0,
          positionDelta: 0,
        )
        ..cut()
        ..executeCommands('test', [
          const ReplaceCommand(Range(1, 1, 1, 1), 'x'),
        ]);
      expect(text.getValue(), 'xone');
      expect(text.getAllDecorations(), isEmpty);
    });

    test('after its end cursors leave nothing in the text', () {
      const two = [Selection(1, 1, 1, 2), Selection(2, 1, 2, 2)];
      for (final (name, select) in <(String, void Function(CodeEditor))>[
        ('selections', (editor) => editor.selections = two),
        (
          'saved state',
          (editor) => editor.restoreViewState(
            EditorViewState(
              selections: two,
              view: editor.viewModel.saveState(),
            ),
          ),
        ),
        (
          'edit',
          (editor) => editor
            ..selections = two
            ..type('('),
        ),
      ]) {
        final editor = create('abc\ndef');
        final text = editor.text;
        editor.onDidDispose.listen((_) => select(editor));
        editor.dispose();
        expect(text.getAllDecorations(), isEmpty, reason: name);
        select(editor);
        expect(text.getAllDecorations(), isEmpty, reason: name);
      }
    });

    test('cursors of a text that was left leave nothing in it', () {
      final editor = create('abc\ndef');
      final text = editor.text;
      final old = editor.viewModel;
      editor.setText(createText('other'));
      old.setSelections('test', const [
        Selection(1, 1, 1, 2),
        Selection(2, 1, 2, 2),
      ], .notSet);
      expect(text.getAllDecorations(), isEmpty);
    });

    test('an editor can end while it tells what was typed', () {
      final printed = <String>[];
      runZoned(
        () {
          for (final change in <void Function(CodeEditor)>[
            (editor) => editor.type('x'),
            (editor) => editor.paste('x', pasteOnNewLine: false),
          ]) {
            final editor = create('one');
            editor.text.onDidChangeContent.listen((_) => editor.dispose());
            change(editor);
            expect(editor.isDisposed, isTrue);
            // Nothing comes, and nothing has to be let go of.
            editor.onDidPaste.listen((_) {});
          }
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => printed.add(line),
        ),
      );
      expect(printed, isEmpty);
    });

    test('a text that goes when the composition ends is not announced', () {
      final editor = create('one');
      final old = editor.text;
      final next = createText('two');
      final log = <Object?>[];
      editor
        ..startComposition()
        ..onDidChangeComposition.listen((_) => next.dispose())
        ..onWillChangeText.listen(
          (event) => log.add((event.oldText, event.newText)),
        )
        ..onDidChangeText.listen(
          (event) => log.add((event.oldText, event.newText)),
        )
        ..setText(next);
      expect(log, [(old, null), (old, null)]);
      expect(editor.hasOpenText, isFalse);
    });

    test('a text can be asked for again while it is let go of', () {
      final editor = create('a')..startComposition();
      final text = editor.text;
      var hasAsked = false;
      editor.onDidChangeComposition.listen((_) {
        editor.setText(text);
        hasAsked = text.isDisposing;
      });
      text.dispose();
      expect(hasAsked, isTrue);
      expect(editor.hasOpenText, isFalse);
    });

    test('a text that is shown when the composition ends comes only once', () {
      final editor = create('one');
      final next = createText('two');
      var announced = 0;
      editor
        ..startComposition()
        ..onDidChangeComposition.listen((_) => editor.setText(next))
        ..onWillChangeText.listen((_) => announced++)
        ..setText(next);
      expect(editor.text, next);
      expect(announced, 1);
    });

    test('the bottom of a wrapped line is the top of the next one', () {
      final editor = create(
        'abcdefgh\na',
        EditorOptions.fromJson(const {
          'wordWrap': 'wordWrapColumn',
          'wordWrapColumn': 4,
        }),
      );
      expect(
        editor.getBottomForLineNumber(1),
        editor.getTopForPosition(const Position(2, 1)),
      );
      expect(editor.getTopForPosition(const Position(1, 8)), greaterThan(0));
    });

    test('an edit says whether it could be made', () {
      const edits = [SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x')];
      final editor = create('one');
      expect(editor.edit(edits), isTrue);
      editor.updateOptions(EditorOptions(readOnly: true));
      expect(editor.edit(edits), isFalse);
      expect(editor.text.getValue(), 'xone');
    });

    test('who hears of the size of the text can scroll an editor', () {
      for (final listensToOther in [true, false]) {
        final editor = create('x\n' * 200);
        final other = create(null)..setText(editor.text);
        for (final it in [editor, other]) {
          it.configuration.environment = const EditorEnvironment(
            width: 300,
            height: 100,
          );
        }
        other
          ..scrollTo(top: 400)
          ..viewModel.setViewport(
            other.viewModel.viewLayout.getLinesViewportData().startLineNumber,
          );
        // Without a listener it stays at its line, one line further down.
        final before = other.scrollTop;
        (listensToOther ? other : editor).onDidChangeContentSize.listen(
          (_) => other.scrollTo(top: 1000),
        );
        editor.text.applyEdits(const [
          SingleEditOperation(range: Range(1, 1, 1, 1), text: 'new\n'),
        ]);
        expect(before, 400);
        expect(other.scrollTop, 1000, reason: '$listensToOther');
      }
    });

    test('who hears of the size of the text can wrap it anew', () {
      final editor = create(
        'aaaa bbbb cccc dddd\n' * 200,
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 12),
      );
      editor.configuration.environment = const EditorEnvironment(
        width: 300,
        height: 100,
      );
      final CodeEditor(:viewModel) = editor;
      final converter = viewModel.coordinatesConverter;
      final line = converter
          .convertModelPositionToViewPosition(const Position(50, 1))
          .lineNumber;
      editor.scrollTo(
        top: viewModel.viewLayout
            .getVerticalOffsetForLineNumber(line)
            .toDouble(),
      );
      viewModel.setViewport(line);
      editor.onDidChangeContentSize.listen(
        (_) => editor.updateOptions(EditorOptions(wordWrapColumn: 6)),
      );
      editor.text.applyEdits(const [
        SingleEditOperation(range: Range(201, 1, 201, 1), text: 'new\n'),
      ]);
      final top = viewModel.viewLayout.getLinesViewportData().startLineNumber;
      expect(
        converter
            .convertViewPositionToModelPosition(Position(top, 1))
            .lineNumber,
        50,
      );
    });

    test('the size of the text is told before the options that follow', () {
      final editor = create('x\n' * 98, EditorOptions(lineNumbersMinChars: 1));
      final log = <String>[];
      editor
        ..onDidChangeContentSize.listen((_) => log.add('size'))
        ..onDidChangeOptions.listen((_) => log.add('options'))
        ..text.applyEdits(const [
          SingleEditOperation(range: Range(1, 1, 1, 1), text: 'new\n'),
        ]);
      expect(log, ['size', 'options']);
    });

    test('who hears of an edit can replace the whole text', () {
      for (final event in ['size', 'content', 'cursor']) {
        final editor = create('one\ntwo');
        final other = create(null)..setText(editor.text);
        editor
          ..viewModel.hasFocus = true
          ..type('q\n');
        var hasReplaced = false;
        void replace(_) {
          if (!hasReplaced) {
            hasReplaced = true;
            editor.text.setValue('new');
          }
        }

        switch (event) {
          case 'size':
            editor.onDidChangeContentSize.listen(replace);
          case 'content':
            editor.onDidChangeContent.listen(replace);
          case 'cursor':
            editor.onDidChangeCursor.listen(replace);
        }
        final versions = <int>[];
        other.onDidChangeContent.listen((event) {
          versions.add(event.versionId);
        });
        editor.text.undo();
        expect(hasReplaced, isTrue);
        expect(versions, [
          editor.text.versionId - 1,
          editor.text.versionId,
        ], reason: event);
        expect(other.selection, const Selection(1, 1, 1, 1));
      }
    });

    test('an edit within another one comes to all editors in order', () {
      for (final event in ['size', 'content', 'cursor', 'scroll']) {
        for (final how in ['type', 'undo', 'other types']) {
          final editor = create('a\nb');
          final text = editor.text;
          final other = create(null)..setText(text);
          var copy = '';
          final versions = [
            for (final editor in [editor, other]) (editor, <int>[]),
          ];
          var hasEdited = false;
          void edit(_) {
            if (!hasEdited) {
              hasEdited = true;
              text.applyEdits(const [
                SingleEditOperation(range: Range(1, 1, 1, 1), text: 'new\n'),
              ]);
            }
          }

          if (how == 'undo') {
            editor.type('1\n2');
          }
          copy = text.getValue();
          text.onDidChangeContent.listen((event) {
            for (final change in event.changes) {
              copy = copy.replaceRange(
                change.rangeOffset,
                change.rangeOffset + change.rangeLength,
                change.text,
              );
            }
          });
          for (final (editor, heard) in versions) {
            editor.onDidChangeContent.listen((event) {
              heard.add(event.versionId);
            });
          }
          switch (event) {
            case 'size':
              editor.onDidChangeContentSize.listen(edit);
            case 'content':
              editor.onDidChangeContent.listen(edit);
            case 'cursor':
              editor.onDidChangeCursor.listen(edit);
            case 'scroll':
              editor.onDidScroll.listen(edit);
          }
          switch (how) {
            case 'type':
              editor.type('q\n');
            case 'undo':
              text.undo();
            case 'other types':
              other.type('q\n');
          }

          final reason = '$event, $how';
          expect(hasEdited, isTrue, reason: reason);
          expect(copy, text.getValue(), reason: reason);
          for (final (editor, heard) in versions) {
            expect(heard, [...heard]..sort(), reason: reason);
            expect(heard.last, text.versionId, reason: reason);
            final CodeEditor(:viewModel) = editor;
            expect(
              [
                for (var line = 1; line <= viewModel.lineCount; line++)
                  viewModel.getLineContent(line),
              ].join('\n'),
              text.getValue(),
              reason: reason,
            );
          }
        }
      }
    });

    test('whoever hears of an edit within another one can close the text', () {
      final editor = create('');
      var isTyping = false;
      create(null)
        ..setText(editor.text)
        ..onDidChangeDecorations.listen((_) {
          if (!isTyping) {
            isTyping = true;
            editor.type('\n');
          }
        })
        ..onDidChangeCursor.listen((_) => editor.text.dispose());
      editor.type('(');
      expect(isTyping, isTrue);
      expect(editor.hasOpenText, isFalse);
    });

    test('an edit is silent only about a text that is gone', () {
      final errors = expectReportedErrors();
      void paste(void Function(ITextModel text) act) {
        final editor = create('a')
          ..setSelections(const [
            Selection(1, 1, 1, 1),
            Selection(1, 2, 1, 2),
          ], source: 'test');
        editor.viewModel.paste(
          'x',
          source: 'keyboard',
          pasteOnNewLine: false,
          multicursorText: _Copied(() => act(editor.text)),
        );
      }

      final error = BugIndicatingError('Another one');
      paste((_) => throw error);
      paste((text) {
        text.dispose();
        throw error;
      });
      expect(errors, [same(error), same(error)]);
      errors.clear();
      paste(
        (text) => text
          ..dispose()
          ..getValue(),
      );
      expect(errors, isEmpty);
    });

    test(
      'whoever hears that lines are folded can close or change the text',
      () {
        for (final next in [null, createText('next')]) {
          for (final disposes in [true, false]) {
            final editor = create('a\nb\nc');
            final text = editor.text;
            final other = create(null)..setText(text);
            var hasHeard = false;
            other.onDidChangeDecorations.listen((_) {
              if (!hasHeard) {
                hasHeard = true;
                editor.setText(next);
                if (disposes) {
                  text.dispose();
                }
              }
            });
            editor.viewModel.setHiddenAreas(const [Range(2, 1, 2, 1)]);
            expect(hasHeard, isTrue);
            if (!disposes) {
              // That of the cursor of the other one.
              expect(text.getAllDecorations(), hasLength(1));
            }
          }
        }
      },
    );

    test('whoever hears of a composition can do anything with its text', () {
      final moments = <String, void Function(CodeEditor, void Function())>{
        'it begins or ends': (editor, act) =>
            editor.onDidChangeComposition.listen((_) => act()),
        'the text has changed': (editor, act) =>
            editor.text.onDidChangeContent.listen((_) => act()),
        'the editor follows': (editor, act) =>
            editor.onDidChangeContent.listen((_) => act()),
        'the cursors move': (editor, act) =>
            editor.onDidChangeCursor.listen((_) => act()),
      };
      final acts = <String, void Function(CodeEditor)>{
        'disposes of the text': (editor) => editor.text.dispose(),
        'closes it': (editor) => editor.setText(null),
        'shows another one': (editor) => editor.setText(createText('next')),
        'ends the editor': (editor) => editor.dispose(),
        'ends the composition': (editor) => editor.endComposition(),
      };
      for (final MapEntry(key: moment, value: listen) in moments.entries) {
        for (final MapEntry(key: what, value: act) in acts.entries) {
          // The second one hears of the end of the composition.
          for (final skipped in [0, 1]) {
            final editor = create('one\nab')
              ..setSelections(const [Selection(2, 3, 2, 3)], source: 'test');
            var heard = 0;
            var hasActed = false;
            listen(editor, () {
              if (!hasActed && heard++ == skipped) {
                hasActed = true;
                act(editor);
              }
            });
            final reason = '$what when $moment, after $skipped';
            editor
              ..startComposition()
              ..compositionType(
                'â',
                replacePrevCharCount: 2,
                replaceNextCharCount: 0,
                positionDelta: 0,
              )
              ..endComposition();
            expect(editor.isComposing, isFalse, reason: reason);
            expect(
              hasActed,
              skipped == 0 || moment == 'it begins or ends',
              reason: reason,
            );
            if (what == 'ends the editor' && hasActed) {
              continue;
            }
            hasActed = true;
            editor
              ..setText(createText('ab'))
              ..type('x');
            expect(editor.text.getValue(), 'xab', reason: reason);
          }
        }
      }
    });

    test('only an editor that gets the focus becomes the active one', () {
      final first = create('one'), second = create('two');
      first.viewModel.hasFocus = true;
      second.viewModel.hasFocus = true;
      second.viewModel.hasFocus = false;
      first.viewModel.hasFocus = false;
      expect(services.activeEditor, second);
    });

    test('the events of its texts are in the order of what is shown', () {
      final editor = create('a', EditorOptions(lineNumbersMinChars: 1));
      final a = editor.text;
      final b = createText('b\n' * 100), c = createText('c');
      final names = {a: 'a', b: 'b', c: 'c'};
      final log = <String>[];
      var isFirst = true;
      editor
        ..onDidChangeOptions.listen((_) {
          if (isFirst) {
            isFirst = false;
            editor.setText(c);
          }
        })
        ..onDidChangeText.listen(
          (event) => log.add('${names[event.oldText]} ${names[event.newText]}'),
        )
        ..setText(b);
      expect(log, ['a b', 'b c']);
      expect(editor.text, c);
      expect(b.isAttachedToEditor, isFalse);

      // The one before the change is told at once, and may lead elsewhere.
      log.clear();
      isFirst = true;
      editor.onWillChangeText.listen((_) {
        if (isFirst) {
          isFirst = false;
          editor.setText(b);
        }
      });
      isFirst = true;
      editor.setText(a);
      expect(log, ['c b', 'b a']);
      isFirst = true;
      log.clear();
      editor.setText(b);
      expect(log, ['a b']);
    });

    test('a step to undo can go on', () {
      final editor = create('');
      void insert(String text) => editor.edit([
        SingleEditOperation(range: const Range(1, 1, 1, 1), text: text),
      ]);
      insert('a');
      editor.pushUndoStop();
      insert('b');
      editor
        ..pushUndoStop()
        ..popUndoStop();
      insert('c');
      expect(editor.text.getValue(), 'cba');
      editor.runCommand('undo');
      expect(editor.text.getValue(), 'a');
      editor.runCommand('undo');
      expect(editor.text.getValue(), '');
    });

    test('asks the view to scroll to a place', () {
      final editor = create('one\ntwo\nthree')
        ..viewModel.setHiddenAreas([const Range(1, 1, 1, 1)]);
      final view = _View();
      editor.viewModel.addViewEventHandler(view);
      editor
        ..reveal(const Range(2, 2, 9, 9))
        ..reveal(
          const Range(3, 1, 3, 2),
          place: .center,
          horizontally: false,
          scrollType: .immediate,
        )
        ..revealLines(2, 3, place: .top);
      expect(view.asked, [
        (
          const Range(1, 2, 2, 6),
          VerticalRevealType.simple,
          true,
          ScrollType.smooth,
        ),
        (
          const Range(2, 1, 2, 2),
          VerticalRevealType.center,
          false,
          ScrollType.immediate,
        ),
        (
          const Range(1, 1, 2, 1),
          VerticalRevealType.top,
          false,
          ScrollType.smooth,
        ),
      ]);
    });

    test('knows the space behind a line', () {
      final editor = create('one\ntwo\nthree');
      final bottom = editor.getBottomForLineNumber(2);
      editor.viewModel.changeWhitespace(
        (accessor) =>
            accessor.insertWhitespace(2, ordinal: 0, height: 30, minWidth: 0),
      );
      expect(editor.getBottomForLineNumber(2), bottom);
      expect(
        editor.getBottomForLineNumber(2, includeViewZones: true),
        bottom + 30,
      );
    });

    test('a small one within something else keeps its size in a zoom', () {
      create(null, EditorOptions(fontSize: 10));
      final small = CodeEditor(
        services,
        options: EditorOptions(fontSize: 12),
        isSimpleWidget: true,
      );
      addTearDown(small.dispose);
      addTearDown(() => editorZoom.level = 0);
      font.asked.clear();
      editorZoom.level = 5;
      expect(font.asked, [15, 12]);
    });

    test('pastes a text for each cursor, and a block as one', () {
      final editor = create('a\nb')
        ..selections = const [Selection(1, 1, 1, 1), Selection(2, 1, 2, 1)]
        ..paste('1\n2', pasteOnNewLine: false, multicursorText: ['1', '2']);
      expect(editor.text.getValue(), '1a\n2b');

      // By the lines of the text alone each cursor would get all of it.
      editor
        ..setText(createText('a\nb'))
        ..selections = const [Selection(1, 1, 1, 1), Selection(2, 1, 2, 1)]
        ..paste(
          '1\n2\n3',
          pasteOnNewLine: false,
          multicursorText: ['1\n2', '3'],
        );
      expect(editor.text.getValue(), '1\n2a\n3b');

      editor
        ..setText(createText('a\nb'))
        ..paste('1\n2', pasteOnNewLine: false, isBlock: true);
      expect(editor.text.getValue(), '1a\n2b');
      editor
        ..setText(createText('a\nb'))
        ..paste('1\n2', pasteOnNewLine: false);
      expect(editor.text.getValue(), '1\n2a\nb');
    });

    test('tells of what happens to the text and the view', () {
      final registration = tokenizationRegistry.register(
        'words',
        TestTokenizationSupport(
          (line, state) => (tokens: const [0, 1 << 15], endState: state),
        ),
      );
      addTearDown(registration.dispose);
      services.languages.registerLanguage(
        const LanguageExtensionPoint(id: 'words'),
      );
      final editor = create('one\ntwo');
      final log = <String>[];
      editor
        ..onDidChangeTokens.listen((_) => log.add('tokens'))
        ..onDidChangeLineHeight.listen((_) => log.add('line height'))
        ..onDidChangeFont.listen((_) => log.add('font'))
        ..onDidChangeViewZones.listen((_) => log.add('view zones'))
        ..onDidChangeWidgetFocus.listen((hasFocus) => log.add('$hasFocus'));
      List<String> take() {
        final taken = [...log];
        log.clear();
        return taken;
      }

      editor.text
        ..setLanguage('words')
        ..tokenization.forceTokenization(1);
      expect(take(), contains('tokens'));
      for (final (name, options) in [
        ('line height', ModelDecorationOptions(description: '', lineHeight: 2)),
        ('font', ModelDecorationOptions(description: '', fontSize: '2em')),
      ]) {
        editor.changeDecorations(
          (accessor) =>
              accessor.addDecoration(const Range(1, 1, 1, 2), options),
        );
        expect(take(), [name]);
      }
      editor.viewModel.changeWhitespace(
        (accessor) =>
            accessor.insertWhitespace(1, ordinal: 0, height: 9, minWidth: 0),
      );
      expect(take(), ['view zones']);
      editor.viewModel.hasWidgetFocus = true;
      expect(take(), ['true']);
      editor.setText(createText('another'));
      expect(editor.hasWidgetFocus, isTrue);
      editor.setText(null);
      expect(editor.hasWidgetFocus, isTrue);
      expect(take(), isEmpty);
      editor.viewModel.hasWidgetFocus = false;
      expect(take(), ['false']);
    });

    test('has the colors at once where it comes back to', () {
      final registration = tokenizationRegistry.register(
        'words',
        TestTokenizationSupport(
          (line, state) => (tokens: const [0, 1 << 15], endState: state),
        ),
      );
      addTearDown(registration.dispose);
      services.languages.registerLanguage(
        const LanguageExtensionPoint(id: 'words'),
      );
      final editor = create('line\n' * 100)
        ..configuration.environment = const EditorEnvironment(
          width: 300,
          height: 190,
        );
      final text = editor.text..setLanguage('words');
      final state = editor.saveViewState();
      expect(text.tokenization.hasAccurateTokensForLine(3), isFalse);
      editor.restoreViewState(state);
      expect(text.tokenization.hasAccurateTokensForLine(3), isTrue);
    });
  });
}
