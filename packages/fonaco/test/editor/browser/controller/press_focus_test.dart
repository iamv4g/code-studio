import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';

import '../../../support/plain_editor.dart';

/// The systems of a desk. In a browser they are what it runs on.
final _systems = TargetPlatformVariant.desktop();

/// What a `TextField` of Flutter is made of: the part that ends the focus with a press
/// outside of it, and a tap that gives it the focus. It is built
/// again with each change of the focus, or it hears only of the first press outside.
class const _Field({
  required final FocusNode node,
  required final TextEditingController controller,
  final TapRegionCallback? onTapOutside,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: node.requestFocus,
    child: ListenableBuilder(
      listenable: node,
      builder: (_, _) => EditableText(
        controller: controller,
        focusNode: node,
        style: const TextStyle(fontSize: 20),
        cursorColor: const Color(0xff000000),
        backgroundCursorColor: const Color(0xff000000),
        onTapOutside: onTapOutside,
      ),
    ),
  );
}

/// An editor beside a text field of Flutter. This also runs in Chrome.
void main() {
  late PlainEditors editors;
  late CodeEditor editor;

  /// The first field, and what it hears.
  late FocusNode field;
  late TextEditingController fieldText;
  final log = <String>[];

  setUp(() {
    editors = PlainEditors();
    editor = editors.create('one two\nthree');
    field = FocusNode();
    fieldText = TextEditingController();
    log.clear();
    addTearDown(() {
      field.dispose();
      fieldText.dispose();
    });
  });

  /// The field above [views], as an application shows them.
  Future<void> show(
    WidgetTester tester,
    List<Widget> views, {
    TapRegionCallback? onTapOutside,
  }) async {
    final before = operatingSystem;
    operatingSystem = switch (defaultTargetPlatform) {
      .macOS || .iOS => .macintosh,
      .windows => .windows,
      _ => .linux,
    };
    addTearDown(() => operatingSystem = before);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        builder: (_, _) => Overlay.wrap(
          child: Column(
            crossAxisAlignment: .start,
            children: [
              SizedBox(
                width: 300,
                child: _Field(
                  key: const ValueKey('field'),
                  node: field,
                  controller: fieldText,
                  onTapOutside: onTapOutside,
                ),
              ),
              for (final view in views)
                SizedBox(width: 400, height: 150, child: view),
              const Text('elsewhere'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    field.addListener(() => log.add('field ${field.hasFocus}'));
  }

  Widget fieldFor(FocusNode node, String name) {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    return _Field(key: ValueKey(name), node: node, controller: controller);
  }

  Future<void> click(
    WidgetTester tester,
    Offset place, {
    int buttons = kPrimaryButton,
    PointerDeviceKind kind = .mouse,
  }) async {
    await tester.tapAt(place, kind: kind, buttons: buttons);
    // For the text input, and so that the next click is no double click.
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> clickField(WidgetTester tester) async {
    await click(tester, tester.getCenter(find.byKey(const ValueKey('field'))));
    expect(field.hasFocus, isTrue);
    log.clear();
  }

  /// Where the first line of [editor] is empty.
  Offset placeIn(WidgetTester tester, CodeEditor editor) =>
      tester.getTopLeft(
        find.byWidgetPredicate(
          (widget) => widget is CodeEditorView && widget.editor == editor,
        ),
      ) +
      const Offset(250, 10);

  /// Types [letter] as the system does: into what is connected with it. That is the
  /// editor with [before] in its field, or else the text field.
  Future<void> type(
    WidgetTester tester,
    String letter, {
    String? before,
    TextSelection? selection,
  }) async {
    final old = TextEditingValue(
      text: before ?? fieldText.text,
      selection:
          selection ??
          .collapsed(offset: before?.length ?? fieldText.text.length),
    );
    final start = old.selection.start;
    final value = TextEditingValue(
      text: old.text.replaceRange(start, old.selection.end, letter),
      selection: .collapsed(offset: start + letter.length),
    );
    final hasDeltas =
        tester.testTextInput.setClientArgs!['enableDeltaModel'] as bool;
    expect(hasDeltas, before != null && !kIsWeb);
    final (method, argument) = hasDeltas
        ? (
            'TextInputClient.updateEditingStateWithDeltas',
            {
              'deltas': [
                {
                  'oldText': old.text,
                  'deltaText': letter,
                  'deltaStart': start,
                  'deltaEnd': old.selection.end,
                  'selectionBase': value.selection.baseOffset,
                  'selectionExtent': value.selection.extentOffset,
                  'composingBase': -1,
                  'composingExtent': -1,
                },
              ],
            },
          )
        : ('TextInputClient.updateEditingState', value.toJSON());
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      // In a test -1 is the one that is connected.
      SystemChannels.textInput.codec.encodeMethodCall(
        MethodCall(method, [-1, argument]),
      ),
      (_) {},
    );
    // The tokens of what was typed come later.
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('one click moves the focus from a field to the editor and back', (
    tester,
  ) async {
    await show(tester, [CodeEditorView(editor: editor)]);
    editor.onDidChangeTextFocus.listen((has) => log.add('editor $has'));
    await clickField(tester);
    await type(tester, 'a');
    expect(fieldText.text, 'a');

    await click(tester, placeIn(tester, editor));
    expect(log, ['field false', 'editor true']);
    expect(editor.position, const Position(1, 8));
    await type(tester, 'b', before: 'one two');
    expect(editor.text.getValue(), 'one twob\nthree');

    await clickField(tester);
    expect(editor.hasTextFocus, isFalse);
    await type(tester, 'c');
    expect(fieldText.text, 'ac');

    await click(tester, placeIn(tester, editor));
    await type(tester, 'd', before: 'one twob');
    expect(editor.text.getValue(), 'one twobd\nthree');
    expect(fieldText.text, 'ac');
  }, variant: _systems);

  testWidgets('a drag that begins in the editor selects, and a letter takes '
      'the place', (tester) async {
    await show(tester, [CodeEditorView(editor: editor)]);
    await clickField(tester);
    final start = placeIn(tester, editor);
    final mouse = await tester.startGesture(start, kind: .mouse);
    await tester.pump();
    // Before the button is let go.
    expect(editor.hasTextFocus, isTrue);
    await mouse.moveTo(start - const Offset(400, 0));
    await tester.pump();
    await mouse.up();
    await tester.pump(const Duration(seconds: 1));
    expect(log, ['field false']);
    expect(editor.selection, const Selection(1, 8, 1, 1));
    await type(
      tester,
      'x',
      before: 'one two',
      selection: const TextSelection(baseOffset: 0, extentOffset: 7),
    );
    expect(editor.text.getValue(), 'x\nthree');
    expect(fieldText.text, isEmpty);
  }, variant: _systems);

  testWidgets(
    'the right button ends the focus of the field and gives the editor '
    'none, as before',
    (tester) async {
      await show(tester, [CodeEditorView(editor: editor)]);
      await clickField(tester);
      await click(tester, placeIn(tester, editor), buttons: kSecondaryButton);
      expect(log, ['field false']);
      expect(editor.hasTextFocus, isFalse);
      // The left one does then.
      await click(tester, placeIn(tester, editor));
      expect(editor.hasTextFocus, isTrue);
    },
    variant: _systems,
  );

  testWidgets('the middle button moves the focus with one click', (
    tester,
  ) async {
    await show(tester, [CodeEditorView(editor: editor)]);
    await clickField(tester);
    await click(tester, placeIn(tester, editor), buttons: kMiddleMouseButton);
    expect(log, ['field false']);
    expect(editor.hasTextFocus, isTrue);
  }, variant: _systems);

  testWidgets('a finger and a pen move the focus with one tap', (tester) async {
    await show(tester, [CodeEditorView(editor: editor)]);
    for (final kind in [
      PointerDeviceKind.touch,
      PointerDeviceKind.stylus,
      PointerDeviceKind.invertedStylus,
    ]) {
      await clickField(tester);
      await click(tester, placeIn(tester, editor), kind: kind);
      expect(editor.hasTextFocus, isTrue, reason: '$kind');
      expect(log, ['field false'], reason: '$kind');
    }
  }, variant: TargetPlatformVariant.all());

  testWidgets('one click moves the focus between two editors and a field', (
    tester,
  ) async {
    final other = editors.create('four');
    await show(tester, [
      CodeEditorView(editor: editor),
      CodeEditorView(editor: other),
    ]);
    editor.onDidChangeTextFocus.listen((has) => log.add('first $has'));
    other.onDidChangeTextFocus.listen((has) => log.add('second $has'));
    await clickField(tester);
    await click(tester, placeIn(tester, other));
    await click(tester, placeIn(tester, editor));
    expect(log, [
      'field false', 'second true', //
      'second false', 'first true',
    ]);
    await type(tester, 'a', before: 'one two');
    expect(
      (editor.text.getValue(), other.text.getValue(), fieldText.text),
      ('one twoa\nthree', 'four', ''),
    );
    await clickField(tester);
    expect((editor.hasTextFocus, other.hasTextFocus), (false, false));
    await click(tester, placeIn(tester, editor));
    expect(editors.services.focusedEditor, editor);
    expect(log, ['field false', 'first true']);
  }, variant: _systems);

  testWidgets('a click elsewhere ends the focus as before', (tester) async {
    await show(tester, [CodeEditorView(editor: editor)]);
    await clickField(tester);
    await click(tester, tester.getCenter(find.text('elsewhere')));
    expect(log, ['field false']);
    expect(editor.hasTextFocus, isFalse);
    // The editor keeps its own.
    await click(tester, placeIn(tester, editor));
    await click(tester, tester.getCenter(find.text('elsewhere')));
    expect(editor.hasTextFocus, isTrue);
  }, variant: _systems);

  group('a field with an own onTapOutside', () {
    for (final (name, end) in [
      ('that does nothing', () {}),
      (
        'that ends what has the focus',
        () => FocusManager.instance.primaryFocus!.unfocus(),
      ),
    ]) {
      testWidgets('$name hears of the click, and the editor gets the focus', (
        tester,
      ) async {
        await show(
          tester,
          [CodeEditorView(editor: editor)],
          onTapOutside: (_) {
            log.add('outside');
            end();
          },
        );
        await clickField(tester);
        await click(tester, placeIn(tester, editor));
        expect(log, ['outside', 'field false']);
        await type(tester, 'a', before: 'one two');
        expect(editor.text.getValue(), 'one twoa\nthree');
      }, variant: _systems);
    }

    testWidgets('keeps the focus if it asks for it again', (tester) async {
      await show(tester, [
        CodeEditorView(editor: editor),
      ], onTapOutside: (_) => field.requestFocus());
      await clickField(tester);
      await click(tester, placeIn(tester, editor));
      expect(log, isEmpty);
      expect((field.hasFocus, editor.hasTextFocus), (true, false));
    }, variant: _systems);

    testWidgets('can give the focus to something else', (tester) async {
      final other = FocusNode();
      addTearDown(other.dispose);
      await show(tester, [
        CodeEditorView(editor: editor),
        Focus(focusNode: other, child: const SizedBox()),
      ], onTapOutside: (_) => other.requestFocus());
      await clickField(tester);
      await click(tester, placeIn(tester, editor));
      expect(log, ['field false']);
      expect((other.hasPrimaryFocus, editor.hasTextFocus), (true, false));
    }, variant: _systems);
  });

  testWidgets('an application can give the focus to a scope', (tester) async {
    final panel = FocusScopeNode();
    addTearDown(panel.dispose);
    await show(tester, [
      CodeEditorView(editor: editor),
      FocusScope(node: panel, child: const SizedBox()),
    ], onTapOutside: (_) => panel.requestFocus());
    await clickField(tester);
    await click(tester, placeIn(tester, editor));
    expect((panel.hasPrimaryFocus, editor.hasTextFocus), (true, false));
  }, variant: _systems);

  testWidgets('an application can keep the focus when the field loses it', (
    tester,
  ) async {
    final other = FocusNode();
    addTearDown(other.dispose);
    await show(tester, [
      CodeEditorView(editor: editor),
      Focus(focusNode: other, child: const SizedBox()),
    ]);
    for (final node in [field, other]) {
      await clickField(tester);
      void keep() {
        if (!field.hasFocus) {
          field.removeListener(keep);
          node.requestFocus();
        }
      }

      field.addListener(keep);
      await click(tester, placeIn(tester, editor));
      expect((node.hasPrimaryFocus, editor.hasTextFocus), (true, false));
    }
  }, variant: _systems);

  testWidgets('a field in a scope of its own gives the focus to the editor', (
    tester,
  ) async {
    final inner = FocusNode();
    addTearDown(inner.dispose);
    await show(tester, [
      FocusScope(child: fieldFor(inner, 'inner')),
      CodeEditorView(editor: editor),
    ]);
    await click(tester, tester.getCenter(find.byKey(const ValueKey('inner'))));
    expect(inner.hasFocus, isTrue);
    await click(tester, placeIn(tester, editor));
    expect((inner.hasFocus, editor.hasTextFocus), (false, true));
  }, variant: _systems);

  testWidgets('an editor that may not have the focus gets none', (
    tester,
  ) async {
    final node = FocusNode(canRequestFocus: false);
    addTearDown(node.dispose);
    await show(tester, [CodeEditorView(editor: editor, focusNode: node)]);
    await clickField(tester);
    await click(tester, placeIn(tester, editor));
    expect((field.hasFocus, editor.hasTextFocus), (false, false));
  }, variant: _systems);

  testWidgets('a screen reader moves the focus with one tap', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, [CodeEditorView(editor: editor)]);
    await clickField(tester);
    tester.semantics.tap(
      find.semantics.byPredicate(
        (node) =>
            node.flagsCollection.isTextField &&
            node.flagsCollection.isMultiline,
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect((field.hasFocus, editor.hasTextFocus), (false, true));
    semantics.dispose();
  }, variant: _systems);

  group('a field in a widget of the editor', () {
    final inner = <String, FocusNode>{};

    setUp(() {
      for (final name in ['content', 'overlay', 'zone']) {
        final node = inner[name] = FocusNode();
        addTearDown(node.dispose);
      }
    });

    Widget fieldNamed(Object? name) => SizedBox(
      width: 100,
      height: 40,
      child: fieldFor(inner[name]!, '$name'),
    );

    Future<void> showWithWidgets(WidgetTester tester) async {
      editor.text.setValue('one two\n\n\n\n\n');
      editor
        ..zones.changeZones(
          (change) => change.add(
            ViewZone(
              afterLineNumber: 1,
              height: const .pixels(48),
              content: 'zone',
            ),
          ),
        )
        ..contentWidgets.add(
          ContentWidget(
            position: const ContentWidgetPosition(
              Position(2, 1),
              preference: .below,
            ),
            content: 'content',
          ),
        )
        ..overlayWidgets.add(
          OverlayWidget(place: const .corner(.topRight), content: 'overlay'),
        );
      await show(tester, [
        CodeEditorView(
          editor: editor,
          zoneBuilder: (_, zone) => fieldNamed(zone.content),
          contentWidgetBuilder: (_, widget) => fieldNamed(widget.content),
          overlayWidgetBuilder: (_, widget) => fieldNamed(widget.content),
        ),
      ]);
    }

    testWidgets('has the focus with one click, and gives it back with one', (
      tester,
    ) async {
      await showWithWidgets(tester);
      for (final MapEntry(key: name, value: node) in inner.entries) {
        await clickField(tester);
        final place = tester.getCenter(find.byKey(ValueKey(name)));
        await click(tester, place);
        expect(
          (field.hasFocus, node.hasFocus, editor.hasTextFocus),
          (false, true, false),
          reason: name,
        );
        expect(editor.hasWidgetFocus, isTrue, reason: name);
        final heard = <String>[];
        final listeners = [
          editor.onDidChangeWidgetFocus.listen(
            (has) => heard.add('widget $has'),
          ),
          editor.onDidChangeTextFocus.listen((has) => heard.add('text $has')),
        ];
        await click(tester, placeIn(tester, editor));
        // The editor as a whole has kept it.
        expect(heard, ['text true'], reason: name);
        expect(node.hasFocus, isFalse, reason: name);
        for (final it in listeners) {
          it.dispose();
        }
        await click(tester, place);
        expect(
          (node.hasFocus, editor.hasTextFocus),
          (true, false),
          reason: name,
        );
      }
    }, variant: _systems);
  });

  testWidgets('a click into a widget that gives the text the focus does so', (
    tester,
  ) async {
    editor.contentWidgets.add(
      ContentWidget(
        position: const ContentWidgetPosition(
          Position(2, 1),
          preference: .below,
        ),
        content: 'widget',
        focusesText: true,
      ),
    );
    await show(tester, [
      CodeEditorView(
        editor: editor,
        contentWidgetBuilder: (_, widget) => const Text('widget'),
      ),
    ]);
    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      await clickField(tester);
      await click(tester, tester.getCenter(find.text('widget')), kind: kind);
      expect(log, ['field false'], reason: '$kind');
      expect(editor.hasTextFocus, isTrue, reason: '$kind');
    }
  }, variant: _systems);
}
