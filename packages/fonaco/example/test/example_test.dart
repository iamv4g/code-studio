import 'package:donaco/donaco.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';
import 'package:fonaco_example/main.dart';

import '../../test/support/test_system.dart';

void main() {
  setUpAll(initializePlatform);
  tearDown(() => editorZoom.level = 0);

  List<CodeEditor> editors(WidgetTester tester) => [
    for (final view in tester.widgetList<CodeEditorView>(
      find.byType(CodeEditorView),
    ))
      view.editor,
  ];

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
  }

  testWidgets('every button does what it says', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    final [first] = editors(tester);
    final small = first.text;
    expect(first.hasTextFocus, isTrue);
    first
      ..selections = [const Selection(4, 1, 4, 1)]
      ..type('x');
    await tester.pump();

    await press(tester, 'Long lines');
    expect(first.text, isNot(small));
    expect(first.text.lineCount, 100);
    await press(tester, 'Wrap');
    expect(first.getOption(.wordWrap), EditorWordWrap.on);
    await press(tester, 'Dark');
    expect(first.services.themes.colorTheme.type, EditorColorScheme.light);
    final size = first.getOption(.fontInfo).fontSize;
    await press(tester, 'A+');
    expect(first.getOption(.fontInfo).fontSize, greaterThan(size));

    await press(tester, 'Small');
    expect(first.text, small);
    expect(first.selections, [const Selection(4, 2, 4, 2)]);
    expect(small.getLineContent(4), startsWith('x'));

    await press(tester, 'Split');
    final [_, second] = editors(tester);
    expect(second.text, small);
    second.type('y');
    expect(small.getLineContent(1), startsWith('y'));
    await press(tester, 'Split');
    expect(second.isDisposed, isTrue);
    expect(editors(tester), [first]);
    await tester.pumpWidget(const SizedBox());
    expect(first.isDisposed, isTrue);
    expect(small.isDisposed, isTrue);
  });

  testWidgets('code has colors, and other ones in the light', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    // The grammars are read, and the lines wait for a pause.
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final [editor] = editors(tester);

    /// The color and the language at [word], which is in the text once.
    (String, String) at(String word) {
      final text = editor.text;
      final offset = text.getValue().indexOf(word);
      final Position(:lineNumber, :column) = text.getPositionAt(offset);
      text.tokenization.forceTokenization(lineNumber);
      final tokens = text.tokenization.getLineTokens(lineNumber);
      final index = tokens.findTokenIndexAtOffset(column - 1);
      final color =
          tokenizationRegistry.colorMap![tokens.getForeground(index).value];
      return (color.formatHex(), tokens.getLanguageId(index));
    }

    expect(at('final greeting'), ('#88b8f0', 'dart'));
    expect(at("'Xin"), ('#e0a890', 'dart'));
    expect(at('SELECT'), ('#88b8f0', 'sql'));
    expect(at('-- the last'), ('#7f9f7f', 'sql'));

    await press(tester, 'Dark');
    expect(at('final greeting'), ('#1050c0', 'dart'));
    expect(at('SELECT'), ('#1050c0', 'sql'));

    await tester.pumpWidget(const SizedBox());
    expect(tokenizationRegistry.get('dart'), isNull);
  });

  testWidgets(
    'the menu reaches the editor',
    variant: SystemVariant.only(TargetPlatform.macOS),
    (tester) async {
      Map<String, Object?>? menus;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.menu,
        (call) async {
          if (call.method == 'Menu.setMenus') {
            menus = (call.arguments as Map).cast();
          }
          return null;
        },
      );
      Object? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          switch (call.method) {
            case 'Clipboard.setData':
              copied = (call.arguments as Map)['text'];
            case 'Clipboard.getData':
              return {'text': copied};
            case 'Clipboard.hasStrings':
              return {'value': true};
          }
          return null;
        },
      );
      await tester.pumpWidget(const ExampleApp());
      final [editor] = editors(tester);
      final before = editor.text.getValue();
      editor.type('x');

      Iterable<Map<Object?, Object?>> itemsOf(Object? item) sync* {
        if (item case {'children': final List<Object?> children}) {
          yield* children.expand(itemsOf);
        }
        if (item is Map<Object?, Object?>) {
          yield item;
        }
      }

      Future<void> choose(String label) async {
        final item = [
          for (final menu in menus!.values.first! as List<Object?>)
            ...itemsOf(menu),
        ].singleWhere((it) => it['label'] == label);
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.menu.name,
          SystemChannels.menu.codec.encodeMethodCall(
            MethodCall('Menu.selectedCallback', item['id']),
          ),
          (_) {},
        );
      }

      await choose('Undo');
      expect(editor.text.getValue(), before);
      await choose('Redo');
      expect(editor.text.getValue(), 'x$before');
      await choose('Select All');
      expect(editor.selections.single, isNot(const Selection(1, 2, 1, 2)));

      editor.selection = const Selection(1, 1, 1, 2);
      await choose('Copy');
      expect(copied, 'x');
      await choose('Cut');
      expect(editor.text.getValue(), before);
      await choose('Paste');
      expect(editor.text.getValue(), 'x$before');

      // While a text field has the focus, all is for it.
      final EditableText(:controller) = tester.widget(
        find.byType(EditableText),
      );
      await tester.tap(find.byType(EditableText));
      await tester.pump();
      expect(editor.hasTextFocus, isFalse);
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 2,
      );
      await choose('Copy');
      await tester.pump();
      expect(copied, 'a ');
      await choose('Select All');
      expect(controller.selection.textInside(controller.text), 'a text field');
      await choose('Cut');
      await tester.pump(const Duration(seconds: 1));
      expect(copied, 'a text field');
      expect(controller.text, isEmpty);
      await choose('Paste');
      await tester.pump(const Duration(seconds: 1));
      expect(controller.text, 'a text field');
      await choose('Undo');
      await tester.pump(const Duration(seconds: 1));
      expect(controller.text, isEmpty);
      await choose('Redo');
      await tester.pump(const Duration(seconds: 1));
      expect(controller.text, 'a text field');
      expect(editor.text.getValue(), 'x$before');

      // Without any focus it is for the editor that had it last.
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      editor.selection = const Selection(1, 1, 1, 2);
      await choose('Copy');
      expect(copied, 'x');

      // Also when that one was closed.
      await press(tester, 'Split');
      final [_, second] = editors(tester);
      await tester.tap(find.byType(CodeEditorView).last);
      await tester.pump(const Duration(seconds: 1));
      expect(second.hasTextFocus, isTrue);
      await press(tester, 'Split');
      editor.selection = const Selection(1, 1, 1, 1);
      await choose('Select All');
      expect(editor.selections.single, isNot(const Selection(1, 1, 1, 1)));
      expect(tester.takeException(), isNull);
    },
  );
}
