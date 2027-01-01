@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/contrib/find/browser/find_box_button.dart';
import 'package:fonaco/src/editor/contrib/find/browser/find_box_icons.dart';

import '../../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';

void main() {
  /// Each color is another one.
  final theme = TestColorTheme({
    kInputActiveOptionForeground.id: '#010101',
    kInputActiveOptionBackground.id: '#020202',
    kInputActiveOptionBorder.id: '#030303',
    kInputActiveOptionHoverBackground.id: '#040404',
    kEditorWidgetForeground.id: '#050505',
    kDisabledForeground.id: '#060606',
    kToolbarHoverBackground.id: '#070707',
    kFocusBorder.id: '#080808',
  });

  late List<(FindBoxButton, bool)> pressed;
  late List<KeyEvent> left;

  Future<void> show(
    WidgetTester tester,
    FindBoxButton button, {
    IColorTheme? otherTheme,
    bool isEnabled = true,
    bool isOn = false,
    FocusNode? focusNode,
    void Function(BuildContext?, String)? onHint,
  }) async {
    pressed = [];
    left = [];
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: Focus(
          onKeyEvent: (_, event) {
            left.add(event);
            return .handled;
          },
          child: Align(
            alignment: .topLeft,
            child: Semantics(
              container: true,
              label: 'around',
              child: BoxButton(
                button,
                focusNode: focusNode,
                onHint: onHint,
                state: (
                  theme: otherTheme ?? theme,
                  iconBuilder: null,
                  isEnabled: (_) => isEnabled,
                  isOn: (_) => isOn,
                  labelOf: (it) => 'The ${it.name}',
                  press: (it, {required withKey}) => pressed.add((it, withKey)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The colors of the sign, of what is behind it and of its frame.
  (String, String?, String?) look(WidgetTester tester) {
    String? name(Color? color) =>
        color?.toARGB32().toRadixString(16).substring(6);
    final box =
        tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: find.byType(BoxButton),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as BoxDecoration;
    expect(box.borderRadius, const BorderRadius.all(.circular(4)));
    final border = box.border as Border?;
    if (border != null) expect(border.isUniform, isTrue);
    return (
      name(tester.widget<FindBoxIcon>(find.byType(FindBoxIcon)).color)!,
      name(box.color),
      name(border?.top.color),
    );
  }

  Future<TestGesture> hover(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: .mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(300, 300));
    await mouse.moveTo(tester.getCenter(find.byType(BoxButton)));
    await tester.pump();
    return mouse;
  }

  FocusNode createNode() {
    final node = FocusNode();
    addTearDown(node.dispose);
    return node;
  }

  testWidgets('has the colors of what it is', (tester) async {
    await show(tester, .regex);
    expect(tester.getSize(find.byType(BoxButton)), const Size(22, 22));
    expect(look(tester), ('05', null, null));
    await show(tester, .regex, isOn: true);
    expect(look(tester), ('01', '02', '03'));
    await show(tester, .regex, isEnabled: false);
    expect(look(tester), ('06', null, null));
    // One that only does something, or opens something, is not lit.
    await show(tester, .toggleReplace, isOn: true);
    expect(look(tester), ('05', null, null));

    await show(tester, .close, otherTheme: TestColorTheme());
    expect(
      tester.widget<FindBoxIcon>(find.byType(FindBoxIcon)).color,
      const Color(0xFF808080),
    );
  });

  testWidgets('is lit under the mouse if it can do something', (tester) async {
    await show(tester, .close);
    final mouse = await hover(tester);
    expect(look(tester), ('05', '07', null));
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
    );
    await show(tester, .regex);
    expect(look(tester), ('05', '04', null));
    await show(tester, .regex, isOn: true);
    expect(look(tester), ('01', '02', '03'));
    await show(tester, .regex, isEnabled: false);
    await tester.pump();
    expect(look(tester), ('06', null, null));
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.basic,
    );
    await show(tester, .regex);
    await mouse.moveTo(const Offset(300, 300));
    await tester.pump();
    expect(look(tester), ('05', null, null));
  });

  testWidgets('is told of after the mouse was half a second over it', (
    tester,
  ) async {
    final hints = <String?>[];
    await show(
      tester,
      .close,
      onHint: (context, label) => hints.add(context == null ? null : label),
    );
    final mouse = await hover(tester);
    await tester.pump(const Duration(milliseconds: 499));
    expect(hints, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(hints, ['The close']);
    await mouse.moveTo(const Offset(300, 300));
    await tester.pump();
    expect(hints, ['The close', null]);
    await tester.pump(const Duration(seconds: 1));
    expect(hints, hasLength(2));
  });

  testWidgets('is pressed with Enter and Space, and leaves the other keys', (
    tester,
  ) async {
    final node = createNode();
    await show(tester, .next, focusNode: node);
    node.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(look(tester), ('05', null, '08'));
    for (final (i, key) in [
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.space,
    ].indexed) {
      await tester.sendKeyDownEvent(key);
      await tester.sendKeyRepeatEvent(key);
      expect(pressed, List.filled(i + 1, (FindBoxButton.next, true)));
      await tester.sendKeyUpEvent(key);
      expect(pressed, hasLength(i + 1));
    }
    left.clear();
    pressed.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    expect(left, hasLength(2));
    // With another key held down it is for somebody else.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    left.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    expect(left, hasLength(1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(pressed, isEmpty);
  });

  testWidgets('is pressed with the mouse if it can do something', (
    tester,
  ) async {
    final node = createNode();
    await show(tester, .next, focusNode: node);
    // Also beside the sign.
    await tester.tapAt(const Offset(1, 1), kind: .mouse);
    await tester.pump();
    expect(pressed, [(FindBoxButton.next, false)]);
    expect(node.hasFocus, isTrue);

    // The one that has the keyboard keeps it when it is switched off.
    await show(tester, .next, focusNode: node, isEnabled: false);
    await tester.pump();
    expect(node.hasFocus, isTrue);
    node.unfocus();
    await tester.pump();
    await tester.pump();
    await tester.tapAt(const Offset(1, 1), kind: .mouse);
    node.requestFocus();
    await tester.pump();
    expect(pressed, isEmpty);
    expect(node.hasFocus, isFalse);
  });

  testWidgets('tells a screen reader what it is', (tester) async {
    final semantics = tester.ensureSemantics();
    SemanticsData data() =>
        tester.getSemantics(find.byType(FindBoxIcon)).getSemanticsData();
    for (final button in FindBoxButton.values) {
      final isToggle = const {
        ...{FindBoxButton.matchCase, FindBoxButton.wholeWord},
        ...{FindBoxButton.regex, FindBoxButton.preserveCase},
        FindBoxButton.inSelection,
      }.contains(button);
      for (final isOn in [false, true]) {
        await show(tester, button, isOn: isOn);
        final it = data();
        expect(it.label, 'The ${button.name}');
        expect(it.flagsCollection.isButton, isTrue);
        expect(it.flagsCollection.isEnabled, Tristate.isTrue);
        expect(
          it.flagsCollection.isToggled,
          !isToggle
              ? Tristate.none
              : isOn
              ? Tristate.isTrue
              : Tristate.isFalse,
        );
        expect(
          it.flagsCollection.isExpanded,
          button != .toggleReplace
              ? Tristate.none
              : isOn
              ? Tristate.isTrue
              : Tristate.isFalse,
        );
      }
    }
    final node = tester.getSemantics(find.byType(FindBoxIcon));
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(
        type: .tap,
        nodeId: node.id,
        viewId: tester.view.viewId,
      ),
    );
    expect(pressed, [(FindBoxButton.values.last, false)]);
    await show(tester, .close, isEnabled: false);
    expect(data().flagsCollection.isEnabled, Tristate.isFalse);
    expect(data().hasAction(.tap), isFalse);
    semantics.dispose();
  });
}
