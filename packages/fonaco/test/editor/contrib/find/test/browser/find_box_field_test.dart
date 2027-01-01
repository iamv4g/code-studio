@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/contrib/find/browser/find_box_field.dart';

import '../../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';

void main() {
  /// Each color is another one.
  final theme = TestColorTheme({
    kInputForeground.id: '#010101',
    kInputBackground.id: '#020202',
    kInputBorder.id: '#030303',
    kInputPlaceholderForeground.id: '#040404',
    kInputValidationErrorBorder.id: '#050505',
    kFocusBorder.id: '#060606',
    kEditorSelectionBackground.id: '#070707',
  });

  late TextEditingController text;
  late FocusNode node;
  setUp(() {
    text = TextEditingController();
    node = FocusNode();
    addTearDown(text.dispose);
    addTearDown(node.dispose);
  });

  Future<void> show(
    WidgetTester tester, {
    IColorTheme? otherTheme,
    bool? hasFault,
  }) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: Directionality(
          textDirection: .ltr,
          child: Align(
            alignment: .topLeft,
            child: SizedBox(
              width: 200,
              child: hasFault == null
                  ? BoxField(
                      text: text,
                      focusNode: node,
                      onChanged: (_) {},
                      theme: otherTheme ?? theme,
                      placeholder: 'Find something',
                      label: 'Find',
                    )
                  : BoxField(
                      text: text,
                      focusNode: node,
                      onChanged: (_) {},
                      theme: otherTheme ?? theme,
                      placeholder: 'Find something',
                      label: 'Find',
                      hasFault: hasFault,
                      coveredWidth: 60,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  EditableText editable(WidgetTester tester) =>
      tester.widget(find.byType(EditableText));

  Container container(WidgetTester tester) =>
      tester.widget(find.byType(Container));

  /// The color of its frame.
  Color? frame(WidgetTester tester) {
    final decoration = container(tester).foregroundDecoration! as BoxDecoration;
    expect(decoration.borderRadius, const BorderRadius.all(.circular(4)));
    return (decoration.border as Border?)?.top.color;
  }

  testWidgets('is as high as its lines, but not for ever', (tester) async {
    text.text = 'a';
    await show(tester);
    double height() => tester.getSize(find.byType(BoxField)).height;
    expect(height(), 25);
    text.text = 'a\nb';
    await tester.pump();
    expect(height(), 2 * 19 + 6);
    text.text = 'a\n' * 20;
    await tester.pump();
    expect(height(), BoxField.maxHeight);
    expect(container(tester).padding, const EdgeInsets.fromLTRB(7, 3, 3, 3));
  });

  testWidgets('leaves out what is covered at its side', (tester) async {
    await show(tester, hasFault: true);
    expect(container(tester).padding, const EdgeInsets.fromLTRB(7, 3, 63, 3));
  });

  testWidgets('says in its frame how it is', (tester) async {
    await show(tester);
    expect(frame(tester), const Color(0xFF030303));
    node.requestFocus();
    await tester.pump();
    await show(tester);
    expect(frame(tester), const Color(0xFF060606));
    await show(tester, hasFault: true);
    expect(frame(tester), const Color(0xFF050505));
    await show(tester, otherTheme: TestColorTheme());
    expect(frame(tester), isNull);
  });

  testWidgets('has the colors of the theme, and is not corrected', (
    tester,
  ) async {
    await show(tester);
    final it = editable(tester);
    expect((it.style.fontSize, it.style.height), (13, 19 / 13));
    expect(it.strutStyle.forceStrutHeight, isTrue);
    expect(it.style.color, const Color(0xFF010101));
    expect(it.cursorColor, const Color(0xFF010101));
    expect(it.selectionColor, const Color(0xFF070707));
    expect(it.cursorWidth, 1);
    expect((it.autocorrect, it.enableSuggestions), (false, false));
    final box =
        tester
                .widget<DecoratedBox>(
                  find
                      .descendant(
                        of: find.byType(BoxField),
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .decoration
            as BoxDecoration;
    expect(box.color, const Color(0xFF020202));
    expect(box.borderRadius, const BorderRadius.all(.circular(4)));
    await show(tester, otherTheme: TestColorTheme());
    expect(editable(tester).cursorColor, const Color(0xFF808080));
  });

  testWidgets('says what it is for while it is empty', (tester) async {
    await show(tester);
    final hint = tester.widget<Text>(find.text('Find something'));
    expect(hint.style!.color, const Color(0xFF040404));
    // In one line, also where it has no room.
    expect((hint.maxLines, hint.softWrap), (1, false));
    text.text = 'a';
    await show(tester);
    expect(find.text('Find something'), findsNothing);
  });

  testWidgets('selects with the mouse, once', (tester) async {
    text.text = 'foo bar';
    await show(tester);
    final delegate = tester.state(
      find.byType(BoxField),
    ) as TextSelectionGestureDetectorBuilderDelegate;
    expect(delegate.forcePressEnabled, isFalse);
    // Else the text would hear the mouse a second time.
    expect(editable(tester).rendererIgnoresPointer, isTrue);
    final start = tester.getTopLeft(find.byType(EditableText));
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(start + const Offset(5, 9), kind: .mouse);
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(node.hasFocus, isTrue);
    expect(text.selection.textInside(text.text), 'foo');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('leaves out a carriage return', (tester) async {
    await show(tester);
    node.requestFocus();
    await tester.pump();
    tester.testTextInput.enterText('a\r\nb');
    await tester.pump();
    expect(text.text, 'a\nb');
    expect(editable(tester).keyboardType, TextInputType.multiline);
  });
}
