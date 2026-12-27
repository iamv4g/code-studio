import 'package:donaco/donaco.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';
import 'package:fonaco_example/main.dart';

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

  testWidgets(
    'the menu reaches the editor',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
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
    },
  );
}
