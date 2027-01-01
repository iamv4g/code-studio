@TestOn('vm')
library;

import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';
import 'package:fonaco/src/editor/contrib/find/browser/find_box_button.dart';
import 'package:fonaco/src/editor/contrib/find/browser/find_box_field.dart';
import 'package:fonaco/src/editor/contrib/find/browser/find_box_icons.dart';
import 'package:fonaco/src/platform/colors.dart';

import '../../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../../support/linux_recordings.dart';
import '../../../../../support/test_font.dart';
import '../../../../../support/test_input.dart';
import '../../../../../support/test_system.dart';

final _change = RegExp(
  r'(?:(\d+)-(\d+)|none)="([^"]*)"@(\d+)(?:~(\d+)-(\d+))?',
);

const _kEnter = KeyDownEvent(
  physicalKey: .enter,
  logicalKey: .enter,
  timeStamp: .zero,
);

/// Never finds anything.
class const _EndlessSearcher() implements IExpressionSearcher, IRunningSearch {
  @override
  IRunningSearch start(ExpressionSearch search) => this;

  @override
  Future<FoundPlaces?> get result => Completer<FoundPlaces?>().future;

  @override
  void stop() {}
}

void main() {
  setUpAll(loadTestFont);

  late CodeEditor editor;
  late TestThemeService themes;
  late Future<void> Function({
    double? otherWidth,
    CodeEditor? other,
    bool isGone,
    double letterSpacing,
  })
  showView;
  final textFocus = FocusNode();
  tearDownAll(textFocus.dispose);

  FindController controller() => FindController.of(editor)!;
  FindBox box() => controller().box!;
  Finder button(FindBoxButton it) => find.byKey(ValueKey(it));
  Finder field(FindField it) => find.byWidgetPredicate(
    (widget) =>
        widget is EditableText && widget.focusNode.debugLabel == it.name,
  );
  EditableText fieldOf(WidgetTester tester, FindField it) =>
      tester.widget(field(it));

  /// Lines of 24 pixels, letters of 12.
  Future<void> show(
    WidgetTester tester,
    String text, {
    double width = 800,
    EditorFindOptions find = const EditorFindOptions(
      seedSearchStringFromSelection: .never,
    ),
    Widget? Function(BuildContext, FindBox)? findBoxBuilder,
    Widget? Function(BuildContext, FindOptionsHint)? findOptionsHintBuilder,
    AccessibilitySupport? accessibilitySupport,
    List<KeyBinding> keyBindings = const [],
    IExpressionSearcher? expressionSearcher,
  }) async {
    initializePlatform();
    addTearDown(() => operatingSystem = .linux);
    final fonts = SystemFontMeasurements();
    themes = TestThemeService(DefaultColorTheme(colorRegistry, .dark));
    final services = EditorServices(
      fontMeasurements: fonts,
      themes: themes,
      scheduleAtNextAnimationFrame: scheduleAtNextFrame,
      clipboard: TestClipboard(),
      expressionSearcher: expressionSearcher,
      keyBindings: [...EditorServices.defaultKeyBindings, ...keyBindings],
    );
    final model = services.createText(text);
    editor = CodeEditor(
      services,
      text: model,
      options: EditorOptions(
        fontFamily: kTestFontFamily,
        fontSize: 20,
        lineHeight: 24,
        minimap: const EditorMinimapOptions(enabled: false),
        // Else what is in the first lines goes to the middle anyway.
        stickyScroll: const EditorStickyScrollOptions(enabled: false),
        find: find,
        accessibilitySupport: accessibilitySupport,
      ),
    );
    // A test can show one after the other.
    final (ownEditor, ownThemes) = (editor, themes);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      ownEditor.dispose();
      model.dispose();
      services.dispose();
      ownThemes.dispose();
      fonts.dispose();
    });
    showView =
        ({
          double? otherWidth,
          CodeEditor? other,
          bool isGone = false,
          double letterSpacing = 0,
        }) => tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (_, _) => DefaultTextStyle(
              style: TextStyle(
                fontFamily: kTestFontFamily,
                letterSpacing: letterSpacing,
              ),
              child: Align(
                alignment: .topLeft,
                child: SizedBox(
                  width: otherWidth ?? width,
                  height: 480,
                  child: isGone
                      ? const SizedBox()
                      : CodeEditorView(
                          editor: other ?? editor,
                          autofocus: true,
                          focusNode: textFocus,
                          findBoxBuilder: findBoxBuilder,
                          findOptionsHintBuilder: findOptionsHintBuilder,
                        ),
                ),
              ),
            ),
          ),
        );
    await showView();
    await tester.pump();
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey? held,
  }) async {
    if (held != null) await tester.sendKeyDownEvent(held);
    await tester.sendKeyEvent(key);
    if (held != null) await tester.sendKeyUpEvent(held);
    await tester.pump();
    await tester.pump();
  }

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: .mouse);
    await tester.pump();
  }

  LogicalKeyboardKey ctrlCmd() => operatingSystem == .macintosh
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;

  Future<void> open(WidgetTester tester, {bool withReplace = false}) async {
    (withReplace ? FindCommands.findAndReplace : FindCommands.find).execute(
      editor,
      null,
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String text) async {
    tester.testTextInput.enterText(text);
    await tester.pump();
    await tester.pump();
  }

  final lines = [for (var i = 1; i <= 100; i++) 'foo $i'].join('\n');

  testWidgets('takes the keyboard, and gives it back', (tester) async {
    await show(tester, 'foo bar foo');
    expect(textFocus.hasPrimaryFocus, isTrue);
    await press(tester, LogicalKeyboardKey.keyF, held: ctrlCmd());
    expect(fieldOf(tester, .find).focusNode.hasFocus, isTrue);
    expect(controller().focusedField, FindField.find);
    expect(editor.hasWidgetFocus, isTrue);

    await type(tester, 'foo');
    expect(find.text('1 of 2'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('2 of 2'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.enter, held: .shiftLeft);
    expect(find.text('1 of 2'), findsOneWidget);
    expect(fieldOf(tester, .find).controller.text, 'foo');

    await press(tester, LogicalKeyboardKey.arrowDown, held: ctrlCmd());
    expect(textFocus.hasPrimaryFocus, isTrue);
    expect(controller().focusedField, isNull);

    // Once more: all of it is selected.
    await press(tester, LogicalKeyboardKey.keyF, held: ctrlCmd());
    final TextEditingController(:selection) = fieldOf(tester, .find).controller;
    expect((selection.start, selection.end), (0, 3));

    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(FindBoxView), findsNothing);
    expect(textFocus.hasPrimaryFocus, isTrue);
    expect(controller().box, isNull);
  }, variant: SystemVariant.desktop());

  testWidgets('goes with Tab through all of it', (tester) async {
    await show(tester, 'foo foo');
    await open(tester, withReplace: true);
    controller().state.change(searchString: 'foo', moveCursor: true);
    await tester.pump();
    fieldOf(tester, .find).focusNode.requestFocus();
    await tester.pump();
    final seen = <String?>[];
    while (!textFocus.hasPrimaryFocus && seen.length < 20) {
      seen.add(FocusManager.instance.primaryFocus!.debugLabel);
      await press(tester, LogicalKeyboardKey.tab);
    }
    expect(seen, [
      ...['find', 'replace', 'matchCase', 'wholeWord', 'regex'],
      ...['preserveCase', 'previous', 'next', 'inSelection', 'close'],
      ...['replace', 'replaceAll'],
    ]);

    fieldOf(tester, .replace).focusNode.requestFocus();
    await tester.pump();
    await press(tester, LogicalKeyboardKey.tab, held: .shiftLeft);
    expect(fieldOf(tester, .find).focusNode.hasFocus, isTrue);
    await press(tester, LogicalKeyboardKey.tab, held: .shiftLeft);
    await press(tester, LogicalKeyboardKey.space);
    expect(box().showsReplace, isFalse);
    await press(tester, LogicalKeyboardKey.tab, held: .shiftLeft);
    expect(textFocus.hasPrimaryFocus, isTrue);
  });

  testWidgets('puts a line break into a field with Ctrl+Enter', (tester) async {
    await show(tester, 'a\nb a\nb');
    await open(tester);
    await type(tester, 'a');
    final low = tester.getSize(find.byType(FindBoxView)).height;
    await press(tester, LogicalKeyboardKey.enter, held: .controlLeft);
    expect(controller().state.searchString, 'a\n');
    expect(box().count, '1 of 2');
    expect(tester.getSize(find.byType(FindBoxView)).height, low + 19);
    // The room above the text has grown too.
    expect(editor.getTopForPosition(const Position(1, 1)), low + 19);
  });

  testWidgets('shows what was typed before with the keys up and down', (
    tester,
  ) async {
    await show(tester, 'foo');
    await open(tester);
    await type(tester, 'a');
    await tester.pump(const Duration(milliseconds: 500));
    await type(tester, 'b');
    await tester.pump(const Duration(milliseconds: 500));
    String text() => fieldOf(tester, .find).controller.text;
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect((text(), box().state.searchString), ('a', 'a'));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(text(), 'b');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(text(), '');
    expect(find.text('Find (⇅ for history)'), findsOneWidget);

    await type(tester, 'x\ny');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(text(), 'x\ny');
    await press(tester, LogicalKeyboardKey.arrowUp, held: .altLeft);
    expect(text(), 'b');
  });

  testWidgets('leaves an input method its keys', (tester) async {
    await show(tester, 'tiếng tieng tiếng');
    await open(tester);
    void compose(String text) => tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: .collapsed(offset: text.length),
        composing: TextRange(start: 0, end: text.length),
      ),
    );
    compose('tie');
    await tester.pump();
    await tester.pump();
    // Each step is searched for, and the composition goes on.
    expect(controller().state.searchString, 'tie');
    expect(
      fieldOf(tester, .find).controller.value.composing,
      const TextRange(start: 0, end: 3),
    );
    expect(box().count, '1 of 1');
    compose('tiế');
    await tester.pump();
    await tester.pump();
    final before = editor.selection;
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(editor.selection, before);
    expect(controller().state.searchString, 'tiế');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: 'tiếng', selection: .collapsed(offset: 5)),
    );
    await tester.pump();
    await tester.pump();
    expect(box().count, '1 of 2');
  }, variant: const SystemVariant({.macOS, .linux}));

  // macOS replaces the word before the cursor and composes nothing.
  testWidgets('takes a word of Telex on macOS', (tester) async {
    await show(tester, 'duong đường');
    await open(tester);
    tester.testTextInput.log.clear();
    for (final text in [
      'd',
      'đ',
      'đu',
      'đuo',
      'đươ',
      'đươn',
      'đương',
      'đường',
    ]) {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: .collapsed(offset: text.length),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(controller().state.searchString, text);
    }
    expect(box().count, '1 of 1');
    expect(editor.selection, const Selection(1, 7, 1, 12));
    expect(
      tester.testTextInput.log.map((call) => call.method),
      isNot(contains('TextInput.setEditingState')),
    );
  }, variant: SystemVariant.only(.macOS));

  for (final (
        :name,
        :from,
        :text,
        :selectionStart,
        :selectionEnd,
        :log,
        expected: _,
      )
      in kLinuxRecordings) {
    // These follow a change that the engine does not tell.
    if (log.contains('gone') || log.contains('ALL') || log.contains('!')) {
      continue;
    }
    testWidgets('takes what $name of ${from.join(', ')} types', (tester) async {
      await show(tester, 'x');
      await open(tester);
      await type(tester, text);
      var value = TextEditingValue(
        text: text,
        selection: TextSelection(
          baseOffset: selectionStart,
          extentOffset: selectionEnd,
        ),
      );
      tester.testTextInput.updateEditingValue(value);
      await tester.pump();
      tester.testTextInput.log.clear();
      for (final turn in log.split(' | ')) {
        for (final change in _change.allMatches(turn)) {
          final [start, end, replacement, cursor, composedFrom, composedTo] =
              change.groups([1, 2, 3, 4, 5, 6]);
          value = TextEditingValue(
            text: start == null
                ? value.text
                : value.text.replaceRange(
                    .parse(start),
                    .parse(end!),
                    replacement!,
                  ),
            selection: .collapsed(offset: .parse(cursor!)),
            composing: composedFrom == null
                ? .empty
                : TextRange(
                    start: .parse(composedFrom),
                    end: .parse(composedTo!),
                  ),
          );
          tester.testTextInput.updateEditingValue(value);
        }
        await tester.pump();
        await tester.pump();
        expect(fieldOf(tester, .find).controller.value, value);
        expect(controller().state.searchString, value.text);
      }
      // That would stop the input method.
      expect(
        tester.testTextInput.log.map((call) => call.method),
        isNot(contains('TextInput.setEditingState')),
      );
    }, variant: SystemVariant.only(.linux));
  }

  testWidgets('has buttons', (tester) async {
    await show(tester, 'foo Foo');
    await open(tester);
    await type(tester, 'foo');
    await click(tester, button(.matchCase));
    await tester.pump();
    await tester.pump();
    expect(find.text('1 of 1'), findsOneWidget);
    // The user goes on typing.
    expect(fieldOf(tester, .find).focusNode.hasFocus, isTrue);
    await click(tester, button(.toggleReplace));
    await tester.pump();
    await tester.pump();
    expect(field(.replace), findsOneWidget);
    await click(tester, button(.preserveCase));
    await tester.pump();
    expect(fieldOf(tester, .replace).focusNode.hasFocus, isTrue);
    await type(tester, 'bar');
    await click(tester, button(.matchCase));
    await tester.pump();
    await click(tester, button(.replaceAll));
    await tester.pump();
    expect(editor.text.getValue(), 'bar Bar');
    await click(tester, button(.close));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FindBoxView), findsNothing);
    expect(textFocus.hasPrimaryFocus, isTrue);
  });

  testWidgets('names a button when the mouse stays over it', (tester) async {
    await show(tester, 'foo');
    await open(tester);
    final mouse = await tester.createGesture(kind: .mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(button(.close)));
    await tester.pump();
    final name = box().labelOfButton(.close);
    expect(find.text(name), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(name), findsOneWidget);
    await mouse.moveTo(const Offset(5, 400));
    await tester.pump();
    expect(find.text(name), findsNothing);
  });

  testWidgets('says what is wrong with an expression, in the field', (
    tester,
  ) async {
    await show(tester, 'foo');
    await open(tester);
    await type(tester, '(');
    await click(tester, button(.regex));
    await tester.pump();
    await tester.pump();
    final fault = find.textContaining('Invalid regular expression: ');
    expect(fault, findsOneWidget);
    editor.focus();
    await tester.pump();
    await tester.pump();
    expect(fault, findsNothing);
  });

  testWidgets('says that it searches, and that it gives up', (tester) async {
    await show(tester, 'foo', expressionSearcher: const _EndlessSearcher());
    await open(tester);
    await type(tester, '(a+)+b');
    await click(tester, button(.regex));
    expect(find.text('Searching...'), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.text('Searching...'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.text('Searching...'), findsNothing);
    expect(find.text('This expression takes too long.'), findsOneWidget);
  });

  testWidgets('leaves the text where it is, with room above it', (
    tester,
  ) async {
    await show(tester, lines);
    editor.scrollTo(top: 240);
    await tester.pump();
    await open(tester);
    final height = tester.getSize(find.byType(FindBoxView)).height;
    expect(height, 37);
    expect(editor.getTopForPosition(const Position(1, 1)), 37);
    expect(editor.scrollTop, 277);
    await click(tester, button(.toggleReplace));
    await tester.pump();
    await tester.pump();
    expect(tester.getSize(find.byType(FindBoxView)).height, 66);
    expect(editor.scrollTop, 306);
    await press(tester, LogicalKeyboardKey.escape);
    expect(editor.scrollTop, 240);
  });

  testWidgets('does not cover what it finds', (tester) async {
    final wide = [for (var i = 1; i <= 100; i++) '${' ' * 40}foo $i']
        .join('\n');
    await show(tester, wide);
    editor.scrollTo(top: 240);
    editor.position = const Position(11, 41);
    await tester.pump();
    await open(tester);
    // The cursor stood under it.
    expect(editor.scrollTop, 240);
    editor.scrollTo(top: 24.0 * 20 + 37);
    editor.setSelections([const Selection(21, 1, 21, 1)], reason: .explicit);
    await tester.pump();
    await type(tester, 'foo');
    expect(editor.selection, const Selection(21, 41, 21, 44));
    await tester.pump();
    expect(editor.scrollTop, 24 * 20);

    // Beside it there is room.
    editor.setSelections([const Selection(21, 1, 21, 1)], reason: .explicit);
    editor.scrollTo(top: 24.0 * 20 + 37);
    await type(tester, ' ');
    await tester.pump();
    expect(editor.scrollTop, 24 * 20 + 37);
  });

  testWidgets('does not cover the only match when it is asked for again', (
    tester,
  ) async {
    final wide = [
      for (var i = 1; i <= 100; i++) '${' ' * 40}${i == 21 ? 'foo' : 'x'}',
    ].join('\n');
    await show(tester, wide);
    await open(tester);
    await type(tester, 'foo');
    await tester.pump();
    for (final command in [
      FindCommands.nextMatch,
      FindCommands.previousMatch,
    ]) {
      // The user may scroll it under the box.
      editor.scrollTo(top: 24.0 * 20 + 37);
      await tester.pump();
      await tester.pump();
      expect(editor.scrollTop, 24 * 20 + 37);
      command.execute(editor, null);
      await tester.pump();
      await tester.pump();
      expect(editor.selection, const Selection(21, 41, 21, 44));
      expect(editor.scrollTop, 24 * 20);
    }
  });

  testWidgets('is as wide as there is room', (tester) async {
    Future<double> widthIn(double width) async {
      await show(tester, 'foo', width: width);
      await open(tester);
      final result = tester.getSize(find.byType(FindBoxView)).width;
      expect(tester.takeException(), isNull);
      return result;
    }

    expect(await widthIn(800), 419);
    expect(find.byType(BoxButton), findsNWidgets(8));
    expect(find.text('No results'), findsOneWidget);
    expect(await widthIn(440), lessThanOrEqualTo(419));
    expect(find.text('No results'), findsNothing);
    expect(await widthIn(370), 257);
    expect(await widthIn(300), 170);
    expect(button(.next), findsNothing);
  });

  testWidgets('can be made wider', (tester) async {
    await show(tester, 'foo');
    await open(tester);
    Size size() => tester.getSize(find.byType(FindBoxView));
    Offset edge() =>
        tester.getTopLeft(find.byType(FindBoxView)) + const Offset(1, 20);
    Future<void> drag(double distance) async {
      final mouse = await tester.startGesture(edge(), kind: .mouse);
      await mouse.moveBy(const Offset(-1, 0));
      await mouse.moveBy(Offset(1 - distance, 0));
      await mouse.up();
      await tester.pump();
    }

    await drag(900);
    expect(size().width, 800 - 28 - 15);
    await drag(-900);
    expect(size().width, 419);
    await drag(100);
    expect(size().width, 519);
    final wide = size().width;
    await click(tester, button(.close));
    await tester.pump();
    await open(tester);
    expect(size().width, wide);
    await tester.tapAt(edge(), kind: .mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(edge(), kind: .mouse);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(size().width, 419);
  });

  testWidgets('keeps the keyboard when something in it is clicked', (
    tester,
  ) async {
    await show(tester, 'foo foo foo\nfoo');
    await open(tester);
    await type(tester, 'foo');
    await click(tester, find.text('1 of 4'));
    expect(fieldOf(tester, .find).focusNode.hasFocus, isTrue);

    editor.focus();
    await tester.pump();
    await click(tester, button(.next));
    expect(textFocus.hasPrimaryFocus, isFalse);
    expect(editor.hasWidgetFocus, isTrue);
    expect(box().count, '2 of 4');
    await press(tester, LogicalKeyboardKey.enter);
    expect(box().count, '3 of 4');
    expect(editor.text.getValue(), 'foo foo foo\nfoo');

    for (final it in [
      FindBoxButton.inSelection,
      FindBoxButton.toggleReplace,
      FindBoxButton.replaceAll,
    ]) {
      await click(tester, button(it));
      expect(editor.hasWidgetFocus, isTrue, reason: it.name);
      expect(textFocus.hasPrimaryFocus, isFalse, reason: it.name);
    }
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(FindBoxView), findsNothing);
    expect(textFocus.hasPrimaryFocus, isTrue);
  }, variant: SystemVariant.desktop());

  testWidgets('leaves the keyboard on a toggle that was used with it', (
    tester,
  ) async {
    await show(tester, 'foo');
    await open(tester);
    await press(tester, LogicalKeyboardKey.tab);
    await press(tester, LogicalKeyboardKey.space);
    expect(controller().state.matchCase, isTrue);
    expect(FocusManager.instance.primaryFocus!.debugLabel, 'matchCase');
  });

  testWidgets('leaves the keyboard on a toggle for a screen reader', (
    tester,
  ) async {
    await show(tester, 'foo', accessibilitySupport: .enabled);
    await open(tester);
    await click(tester, button(.matchCase));
    expect(controller().state.matchCase, isTrue);
    expect(FocusManager.instance.primaryFocus!.debugLabel, 'matchCase');
  });

  testWidgets('leaves the keyboard on a button that is switched off', (
    tester,
  ) async {
    await show(
      tester,
      'foo foo',
      find: const EditorFindOptions(
        seedSearchStringFromSelection: .never,
        loop: false,
      ),
    );
    await open(tester);
    await type(tester, 'foo');
    await click(tester, button(.next));
    expect(box().isEnabled(.next), isFalse);
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.enter);
    expect(controller().state.isRegex, isFalse);
    expect(FocusManager.instance.primaryFocus!.debugLabel, 'next');
  });

  group('A field that is gone leaves Enter to the text:', () {
    void testGone(String name, Future<void> Function(WidgetTester) hide) =>
        testWidgets(name, (tester) async {
          await show(tester, 'foo foo');
          await open(tester);
          await type(tester, 'foo');
          expect(controller().focusedField, FindField.find);
          await hide(tester);
          await tester.pump();
          expect(controller().focusedField, isNull);
          textFocus.requestFocus();
          await tester.pump();
          editor.position = const Position(1, 8);
          await press(tester, LogicalKeyboardKey.enter);
          expect(editor.selection, const Selection(1, 8, 1, 8));
        }, variant: SystemVariant.only(.linux));

    testGone('another editor', (tester) async {
      final other = CodeEditor(editor.services);
      await showView(other: other);
      await showView();
      other.dispose();
    });
    testGone('the view removed', (tester) async {
      await showView(isGone: true);
      await showView();
    });
    testGone('without a text', (tester) async {
      final text = editor.text;
      editor.setText(null);
      await tester.pump();
      await tester.pump();
      editor.setText(text);
      await tester.pump();
    });
    testGone('without room', (tester) async {
      await showView(otherWidth: 30);
      await tester.pump();
      await tester.pump();
      await showView();
    });
  });

  testWidgets('has a command of the application for Ctrl+Enter', (
    tester,
  ) async {
    var runs = 0;
    await show(
      tester,
      'foo',
      keyBindings: [
        KeyBinding(
          _TestCommand(() => runs++),
          const [.new(.enter, ctrlCmd: true)],
          mac: const [.new(.enter, winCtrl: true)],
          weight: 0,
          whileInWidget: true,
        ),
      ],
    );
    await open(tester);
    await type(tester, 'a');
    await press(tester, LogicalKeyboardKey.enter, held: .controlLeft);
    expect((runs, controller().state.searchString), (1, 'a'));
  }, variant: const SystemVariant({.macOS, .linux}));

  testWidgets('forgets the name of a button that goes', (tester) async {
    await show(tester, 'foo', width: 800);
    await open(tester);
    final mouse = await tester.createGesture(kind: .mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(button(.next)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final name = find.text(box().labelOfButton(.next));
    expect(name, findsOneWidget);
    await showView(otherWidth: 300);
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(button(.next), findsNothing);
    expect(name, findsNothing);
  });

  testWidgets('can be another one, or none', (tester) async {
    await show(tester, 'foo', findBoxBuilder: (_, box) => null);
    await open(tester);
    expect(find.byType(FindBoxView), findsNothing);
    expect(textFocus.hasPrimaryFocus, isTrue);
    expect(editor.zones.isEmpty, isTrue);
  });

  testWidgets('can stand in something else of the application', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(
      tester,
      'foo',
      findBoxBuilder: (_, box) =>
          Semantics(container: true, label: 'Tools', child: FindBoxView(box)),
    );
    await open(tester);
    expect(find.semantics.byLabel('Tools'), findsOne);
    expect(find.semantics.byLabel(FindBox.label), findsOne);
    semantics.dispose();
  });

  testWidgets('covers nothing when it stands beside the editor', (
    tester,
  ) async {
    await show(tester, lines, findBoxBuilder: (_, box) => null);
    editor.scrollTo(top: 240);
    editor.position = const Position(11, 1);
    await tester.pump();
    await open(tester);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => DefaultTextStyle(
          style: const TextStyle(fontFamily: kTestFontFamily),
          child: Column(
            children: [
              FindBoxView(box()),
              Expanded(
                child: CodeEditorView(
                  editor: editor,
                  findBoxBuilder: (_, box) => null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(editor.scrollTop, 240 + 37);
  });

  testWidgets('shows how it searches while the box is closed', (tester) async {
    await show(tester, 'foo');
    controller().toggleRegex();
    await tester.pump();
    expect(find.byType(BoxButton), findsNWidgets(3));
    // A finger, which does not stay over it.
    await tester.tap(find.byType(BoxButton).first);
    await tester.pump();
    expect(controller().state.matchCase, isTrue);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(BoxButton), findsNothing);
  });

  testWidgets('can show that in another way, or not', (tester) async {
    await show(tester, 'foo', findOptionsHintBuilder: (_, hint) => null);
    controller().toggleRegex();
    await tester.pump();
    expect(find.byType(BoxButton), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('tells a screen reader what it has', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, 'foo foo');
    await open(tester);
    await type(tester, 'foo');
    expect(
      find.semantics.byLabel('Find / Replace').evaluate().single.rect.size,
      tester.getSize(find.byType(FindBoxView)),
    );
    expect(
      tester.getSemantics(field(.find)),
      isSemantics(
        label: 'Find',
        value: 'foo',
        isTextField: true,
        isFocused: true,
      ),
    );
    expect(
      tester.getSemantics(button(.next)),
      isSemantics(
        label: 'Next Match (Enter)',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(button(.regex)),
      isSemantics(hasToggledState: true, isToggled: false),
    );
    semantics.dispose();
  });

  /// Where [finder] is in the box.
  Rect placeOf(WidgetTester tester, Finder finder) => tester
      .getRect(finder)
      .shift(-tester.getTopLeft(find.byType(FindBoxView)));

  Finder around(Finder finder, Type type) =>
      find.ancestor(of: finder, matching: find.byType(type)).first;

  testWidgets('has all in its place', (tester) async {
    await show(tester, 'foo foo');
    await open(tester, withReplace: true);
    Map<FindBoxButton, Rect> buttons() => {
      for (final it in FindBoxButton.values)
        if (button(it).evaluate().isNotEmpty) it: placeOf(tester, button(it)),
    };
    double widthOf(String text) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: tester.widget<Text>(find.text(text)).style,
        ),
        textDirection: .ltr,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width.ceilToDouble();
    }

    // The field gets what the count leaves. Its text is not as wide on each system: it
    // takes 72 pixels on macOS and 73 on Linux.
    final end = 309 - widthOf('No results');
    expect(end, inInclusiveRange(236, 237));
    final above = <FindBoxButton, Rect>{
      .toggleReplace: const .fromLTWH(0, 4, 18, 62),
      .matchCase: .fromLTWH(end - 66, 10.5, 20, 20),
      .wholeWord: .fromLTWH(end - 44, 10.5, 20, 20),
      .regex: .fromLTWH(end - 22, 10.5, 20, 20),
      .previous: const .fromLTWH(318, 8, 22, 22),
      .next: const .fromLTWH(343, 8, 22, 22),
      .inSelection: const .fromLTWH(368, 8, 22, 22),
      .close: const .fromLTWH(393, 9, 22, 22),
    };
    final beside = <FindBoxButton, Rect>{
      .preserveCase: .fromLTWH(end - 22, 39.5, 20, 20),
      .replace: .fromLTWH(end + 3, 37, 22, 22),
      .replaceAll: .fromLTWH(end + 28, 37, 22, 22),
    };
    expect(buttons(), {...above, ...beside});
    final fields = find.byType(BoxField);
    expect(placeOf(tester, fields.first), Rect.fromLTRB(26, 8, end, 33));
    expect(placeOf(tester, fields.last), Rect.fromLTRB(26, 37, end, 62));
    expect(tester.widget<BoxField>(fields.first).coveredWidth, 66);
    expect(tester.widget<BoxField>(fields.last).coveredWidth, 22);
    expect(
      placeOf(
        tester,
        find.byWidgetPredicate(
          (it) =>
              it is MouseRegion &&
              it.cursor == SystemMouseCursors.resizeLeftRight,
        ),
      ),
      const Rect.fromLTWH(0, 4, 3, 62),
    );

    // As wide as the text needs it, and it does not go back for a shorter one.
    await type(tester, 'fooo');
    final count = tester.widget<Text>(find.text('No results'));
    expect((count.style!.fontSize, count.style!.height), (12, 23 / 12));
    expect((count.maxLines, count.softWrap), (1, false));
    expect(
      count.style!.color,
      themes.colorTheme.getColor(kErrorForeground)!.toUi(),
    );
    final place = placeOf(tester, find.text('No results'));
    expect(place.topLeft, Offset(end + 5, 10));
    // With 2 pixels before it.
    expect(place.width, widthOf('No results') + 3 - 2);
    await type(tester, 'foo');
    expect(placeOf(tester, find.text('1 of 2')).size, Size(place.width, 23));
    expect(
      tester.widget<Text>(find.text('1 of 2')).style!.color,
      themes.colorTheme.getColor(kEditorWidgetForeground)!.toUi(),
    );
  });

  testWidgets('has room for a count of a few letters', (tester) async {
    await show(tester, 'foo foo');
    await showView(letterSpacing: -2);
    await open(tester);
    // Of 69 pixels the first two stay free.
    expect(placeOf(tester, find.text('No results')).width, 67);
  });

  testWidgets('says what is wrong right below the field', (tester) async {
    await show(tester, 'foo');
    await open(tester, withReplace: true);
    Iterable<bool> faults() => tester
        .widgetList<BoxField>(find.byType(BoxField))
        .map((it) => it.hasFault);
    expect(faults(), [false, false]);
    controller().state.change(isRegex: true, moveCursor: false);
    for (final (text, height) in [
      ('(', 25.0),
      ('(\n', 44.0),
      ('(${'\n' * 9}', 120.0),
    ]) {
      await type(tester, text);
      expect(faults(), [true, false]);
      final field = placeOf(tester, find.byType(BoxField).first);
      expect(field.height, height);
      final fault = find.textContaining('Invalid regular expression: ');
      final panel = placeOf(tester, around(fault, DecoratedBox));
      expect(panel.topLeft, field.bottomLeft);
      expect(panel.width, field.width);
      expect(placeOf(tester, fault), panel.deflate(5));
      final style = tester.widget<Text>(fault).style!;
      expect((style.fontSize, style.height), (12, 17 / 12));
    }
  });

  testWidgets('has the name of a button below it, until the mouse goes', (
    tester,
  ) async {
    await show(tester, 'foo');
    await open(tester);
    final mouse = await tester.createGesture(kind: .mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(button(.close)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // Also when the box is built again.
    for (var i = 0; i < 3; i++) {
      await showView();
      await tester.pump();
    }
    final name = find.text(box().labelOfButton(.close));
    final panel = placeOf(tester, around(name, DecoratedBox));
    final close = placeOf(tester, button(.close));
    expect(panel.topRight, close.bottomRight + const Offset(0, 4));
    final place = placeOf(tester, name);
    expect(
      place,
      Rect.fromLTRB(
        panel.left + 8,
        panel.top + 4,
        panel.right - 8,
        panel.bottom - 4,
      ),
    );
    expect(tester.widget<Text>(name).style!.fontSize, 12);
    final decoration =
        tester.widget<DecoratedBox>(around(name, DecoratedBox)).decoration
            as BoxDecoration;
    expect(decoration.borderRadius, const BorderRadius.all(.circular(8)));
    expect(decoration.boxShadow!.single.blurRadius, 8);
    // A long one gets several lines.
    expect(
      tester
          .widget<ConstrainedBox>(around(name, ConstrainedBox))
          .constraints
          .maxWidth,
      300,
    );
  });

  testWidgets('has what there is room for', (tester) async {
    await show(tester, 'foo', width: 1000);
    // The count takes 69 pixels.
    await showView(letterSpacing: -2);
    await open(tester, withReplace: true);
    Future<(double, bool, bool)> at(double width) async {
      await showView(otherWidth: width, letterSpacing: -2);
      await tester.pump();
      await tester.pump();
      final [first, second] = [...find.byType(BoxField).evaluate()];
      expect(first.size!.width, second.size!.width);
      return (
        tester.getSize(find.byType(FindBoxView)).width,
        find.text(box().count).evaluate().isNotEmpty,
        button(.next).evaluate().isNotEmpty,
      );
    }

    // 28 pixels beside the box are not for it.
    expect(await at(1000), (419, true, true));
    expect(await at(28 + 420), (405, true, true));
    expect(await at(28 + 419), (404, false, true));
    expect(await at(28 + 351), (336, false, true));
    expect(await at(28 + 350), (257, false, true));
    expect(await at(28 + 301), (257, false, true));
    expect(await at(28 + 300), (170, false, false));

    controller().boxWidth = 600;
    expect(await at(1000), (600, true, true));
    expect(await at(28 + 15 + 500), (500, true, true));
    expect(await at(28 + 419), (404, false, true));

    // Nor is the minimap.
    controller().boxWidth = null;
    editor.updateOptions(
      EditorOptions(minimap: const EditorMinimapOptions(enabled: true)),
    );
    final (width, _, _) = await at(460);
    final minimap = editor.getOption(.layoutInfo).minimap.minimapWidth;
    expect(minimap, greaterThan(20));
    expect(width, 460 - 28 - 15 - minimap);
  });

  testWidgets('has no place without room for the text', (tester) async {
    await show(tester, 'foo');
    await open(tester);
    final seen = <double, bool>{};
    for (var width = 60.0; width < 250; width++) {
      await showView(otherWidth: width);
      await tester.pump();
      final room = editor.getOption(.layoutInfo).contentWidth.toDouble();
      seen[room] = find.byType(BoxField).evaluate().isNotEmpty;
      tester.takeException();
    }
    expect((seen[0], seen[1], seen[2]), (false, true, true));
  });

  testWidgets('takes only its own keys', (tester) async {
    await show(tester, 'foo');
    await open(tester, withReplace: true);
    const held = {
      'ctrl': LogicalKeyboardKey.controlLeft,
      'meta': LogicalKeyboardKey.metaLeft,
      'alt': LogicalKeyboardKey.altLeft,
      'shift': LogicalKeyboardKey.shiftLeft,
    };

    /// With which of the keys above [key] is not left to others.
    Future<Set<String>> takes(
      PhysicalKeyboardKey physical,
      FindField field,
    ) async {
      final taken = <String>{};
      for (var bits = 0; bits < 16; bits++) {
        final names = [
          for (final (i, name) in held.keys.indexed)
            if (bits & 1 << i != 0) name,
        ];
        fieldOf(tester, field).controller.text = 'a';
        final node = fieldOf(tester, field).focusNode..requestFocus();
        await tester.pump();
        for (final name in names) {
          await tester.sendKeyDownEvent(held[name]!);
        }
        final result = node.onKeyEvent!(
          node,
          KeyDownEvent(
            physicalKey: physical,
            logicalKey: switch (physical) {
              .enter => LogicalKeyboardKey.enter,
              .tab => LogicalKeyboardKey.tab,
              .arrowUp => LogicalKeyboardKey.arrowUp,
              _ => LogicalKeyboardKey.arrowDown,
            },
            timeStamp: .zero,
          ),
        );
        if (result == .handled) taken.add(names.join('+'));
        for (final name in names) {
          await tester.sendKeyUpEvent(held[name]!);
        }
        await tester.pump();
      }
      return taken;
    }

    final isMac = operatingSystem == .macintosh;
    for (final field in FindField.values) {
      expect(await takes(.enter, field), {'ctrl'});
      expect(await takes(.tab, field), {'', 'shift'});
      expect(await takes(.arrowUp, field), {'', 'alt'});
      expect(await takes(.arrowDown, field), {
        '',
        'alt',
        if (isMac) 'meta' else 'ctrl',
      });
    }

    // One of the buttons.
    for (final (names, goesOn) in [
      (<String>[], true),
      (['ctrl'], false),
      (['meta'], false),
      (['alt'], false),
    ]) {
      fieldOf(tester, .replace).focusNode.requestFocus();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.tab);
      expect(FocusManager.instance.primaryFocus!.debugLabel, 'matchCase');
      for (final name in names) {
        await tester.sendKeyDownEvent(held[name]!);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      for (final name in names) {
        await tester.sendKeyUpEvent(held[name]!);
      }
      expect(
        FocusManager.instance.primaryFocus!.debugLabel,
        goesOn ? 'wholeWord' : 'matchCase',
        reason: '$names',
      );
    }
  }, variant: const SystemVariant({.macOS, .linux}));

  testWidgets('searches with Enter for what was typed', (tester) async {
    await show(
      tester,
      'foo foo',
      find: const EditorFindOptions(
        seedSearchStringFromSelection: .never,
        findOnType: false,
      ),
    );
    await open(tester, withReplace: true);
    await type(tester, 'foo');
    String searched() => controller().state.searchString;
    expect(searched(), '');
    for (final held in [
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      final node = fieldOf(tester, .find).focusNode;
      await tester.sendKeyDownEvent(held);
      node.onKeyEvent!(node, _kEnter);
      await tester.sendKeyUpEvent(held);
      expect(searched(), '');
    }
    final other = fieldOf(tester, .replace).focusNode;
    other.onKeyEvent!(other, _kEnter);
    expect(searched(), '');
    await press(tester, LogicalKeyboardKey.enter);
    expect(searched(), 'foo');
  });

  testWidgets('leaves the keys up and down to several lines', (tester) async {
    await show(tester, 'foo');
    await open(tester);
    await type(tester, 'before');
    await tester.pump(const Duration(milliseconds: 500));
    for (final (key, place, goes) in [
      (LogicalKeyboardKey.arrowUp, 0, true),
      (LogicalKeyboardKey.arrowUp, 1, false),
      (LogicalKeyboardKey.arrowDown, 2, false),
      (LogicalKeyboardKey.arrowDown, 3, true),
    ]) {
      await type(tester, 'x\ny');
      fieldOf(tester, .find).controller.selection = .collapsed(offset: place);
      await press(tester, key);
      expect(
        fieldOf(tester, .find).controller.text != 'x\ny',
        goes,
        reason: '$key at $place',
      );
    }
  });

  testWidgets('goes with Tab only to what can be used', (tester) async {
    await show(tester, 'foo foo', width: 300);
    await open(tester);
    Future<List<String?>> walk() async {
      final seen = <String?>[];
      while (!textFocus.hasPrimaryFocus && seen.length < 20) {
        seen.add(FocusManager.instance.primaryFocus!.debugLabel);
        await press(tester, LogicalKeyboardKey.tab);
      }
      return seen;
    }

    expect(await walk(), ['find', 'close']);
    await showView(otherWidth: 800);
    await tester.pump();
    fieldOf(tester, .find).focusNode.requestFocus();
    await tester.pump();
    // Without a match there is no next one.
    expect(await walk(), [
      ...['find', 'matchCase', 'wholeWord', 'regex', 'close'],
    ]);
    controller().state.change(searchString: 'foo', moveCursor: true);
    await tester.pump();
    await tester.pump();
    await click(tester, button(.next));
    await tester.pump();
    // The one that has the keyboard is switched off, and it goes on from there.
    controller().state.change(searchString: 'none', moveCursor: false);
    await tester.pump();
    await tester.pump();
    expect(box().isEnabled(.next), isFalse);
    expect((await walk()).take(2), ['next', 'inSelection']);
  });

  testWidgets('lights up what a command has switched', (tester) async {
    await show(tester, 'foo');
    await open(tester, withReplace: true);
    Finder light() =>
        find.byWidgetPredicate((it) => it is TweenAnimationBuilder<double>);
    Color color() => tester
        .widget<ColoredBox>(
          find.descendant(of: light(), matching: find.byType(ColoredBox)).first,
        )
        .color;
    expect(light(), findsNothing);
    for (final (scheme, lit) in [
      (EditorColorScheme.dark, const Color(0x70FFFFFF)),
      (EditorColorScheme.highContrastDark, const Color(0x70FFFFFF)),
      (EditorColorScheme.light, const Color(0xCCFDFF00)),
      (EditorColorScheme.highContrastLight, const Color(0xCCFDFF00)),
    ]) {
      themes.setTheme(DefaultColorTheme(colorRegistry, scheme));
      await tester.pump();
      controller().highlightFindOptions();
      await tester.pump();
      await tester.pump();
      // Behind the toggles of the first field, and for a tenth of a second.
      expect(light(), findsOneWidget);
      expect(
        find.descendant(of: light(), matching: button(.regex)),
        findsOneWidget,
      );
      expect(color(), lit);
      await tester.pump(const Duration(milliseconds: 99));
      expect(color().a, inExclusiveRange(0, 0.02));
      await tester.pump(const Duration(milliseconds: 1));
      expect(color().a, 0);
    }
  });

  testWidgets('is made wider in many small steps', (tester) async {
    await show(tester, 'foo');
    await open(tester);
    final mouse = await tester.startGesture(
      tester.getTopLeft(find.byType(FindBoxView)) + const Offset(1, 20),
      kind: .mouse,
    );
    for (var i = 0; i < 10; i++) {
      await mouse.moveBy(const Offset(-7, 0));
      await tester.pump();
    }
    await mouse.up();
    await tester.pump();
    expect(tester.getSize(find.byType(FindBoxView)).width, 419 + 70);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('moves the text only when it would cover what is asked for', (
    tester,
  ) async {
    final wide = [
      for (var i = 1; i <= 100; i++)
        switch (i) {
          21 => 'long${' ' * 60}end',
          _ => '${' ' * 40}foo $i',
        },
    ].join('\n');
    await show(tester, wide);

    /// Opens the box with the cursor in line 11, where the text begins at [top].
    Future<double> openAt(double top) async {
      editor.scrollTo(top: top);
      editor.position = const Position(11, 41);
      await tester.pump();
      await open(tester);
      final result = editor.scrollTop.toDouble();
      await press(tester, LogicalKeyboardKey.escape);
      return result;
    }

    // Line 11 goes from 240 to 264, and the box is 37 pixels high.
    expect(await openAt(240 - 37), 240);
    expect(await openAt(240 - 36), 204);
    expect(await openAt(240), 240);
    expect(await openAt(263), 263);
    expect(await openAt(264), 264 + 37);

    // The box that is there already takes the text with it, also over the cursor.
    editor.scrollTo(top: 240 - 60);
    await tester.pump();
    await open(tester);
    expect(editor.scrollTop, 240 - 60 + 37);
    editor.scrollTo(top: 240 + 37);
    await click(tester, button(.toggleReplace));
    await tester.pump();
    await tester.pump();
    expect(editor.scrollTop, 240 + 66);
    await click(tester, button(.toggleReplace));
    await tester.pump();
    await tester.pump();

    /// Goes to the match in line 21, which is [below] the upper side of the view.
    Future<double> goTo(double below, {double width = 800}) async {
      await showView(otherWidth: width);
      editor.setSelections([const Selection(20, 1, 20, 1)], reason: .explicit);
      editor.scrollTo(top: 24.0 * 20 + 37 - below);
      await tester.pump();
      FindCommands.nextMatch.execute(editor, null);
      await tester.pump();
      await tester.pump();
      expect(editor.selection.startLineNumber, 21);
      return 24.0 * 20 + 37 - editor.scrollTop;
    }

    fieldOf(tester, .find).focusNode.requestFocus();
    await tester.pump();
    await type(tester, 'long${' ' * 60}end');
    // It begins beside the box and ends under it.
    expect(await goTo(0), 37);
    expect(await goTo(36), 37);
    expect(await goTo(37), 37);
    expect(await goTo(200), 200);
    await type(tester, 'long');
    expect(await goTo(0), 0);
    final right = editor.getOption(.layoutInfo).contentLeft + 4 * 12;
    expect(tester.getTopLeft(find.byType(FindBoxView)).dx, greaterThan(right));
    // It ends where the box begins, and a pixel further.
    final beside = 800 - tester.getTopLeft(find.byType(FindBoxView)).dx + right;
    expect(await goTo(0, width: beside), 0);
    expect(await goTo(0, width: beside - 1), 37);
  });

  testWidgets('shows how it searches, and stays under the mouse', (
    tester,
  ) async {
    await show(tester, 'foo');
    controller().toggleRegex();
    await tester.pump();
    Iterable<bool> areOn() => tester
        .widgetList<BoxButton>(find.byType(BoxButton))
        .map((it) => it.state.isOn(it.button));
    expect(areOn(), [false, false, true]);
    final view = find.byType(FindOptionsHintView);
    final panel = find.descendant(of: view, matching: find.byType(Row));
    final corner = tester.getTopLeft(view);
    expect(tester.getTopLeft(panel) - corner, const Offset(0, 10));
    expect(tester.getSize(panel), const Size(3 * 24, 24));
    expect(
      tester.getTopLeft(find.byType(BoxButton).first) - corner,
      const Offset(2, 12),
    );
    expect(tester.getSize(find.byType(BoxButton).first), const Size(20, 20));

    final icons = find.byType(FindBoxIcon);
    Color color() => tester.widget<FindBoxIcon>(icons.first).color;
    final off = color();
    final mouse = await tester.createGesture(kind: .mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(panel));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(view, findsOneWidget);
    controller().state.change(matchCase: true, moveCursor: false);
    await tester.pump();
    await tester.pump();
    expect(areOn(), [true, false, true]);
    expect(color(), isNot(off));
    await mouse.moveTo(const Offset(5, 400));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(BoxButton), findsNothing);
  });

  testWidgets('follows the theme', (tester) async {
    await show(tester, 'foo');
    await open(tester);
    Color? color() => fieldOf(tester, .find).style.color;
    final dark = color();
    themes.setTheme(DefaultColorTheme(colorRegistry, .light));
    await tester.pump();
    await tester.pump();
    expect(color(), isNot(dark));
  });
}

class const _TestCommand(final void Function() _run)
    extends SimpleEditorCommand {
  this : super('test');

  @override
  void run(ICommandEditor editor, void arguments, String source) => _run();
}
