import 'dart:ui';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/fonaco.dart';

class _OtherWindow(TestFlutterView view) extends TestFlutterView {
  this
    : super(
        view: view,
        platformDispatcher: view.platformDispatcher,
        display: view.display,
      );

  @override
  int get viewId => 7;

  // The engine knows only the one of the test.
  @override
  void render(Scene scene, {Size? size}) {}

  @override
  void updateSemantics(SemanticsUpdate update) {}
}

void main() {
  testWidgets('a screen reader says it when it is free', (tester) async {
    announceToScreenReader('Removed secondary cursors');
    expect(tester.takeAnnouncements(), [
      isAccessibilityAnnouncement(
        'Removed secondary cursors',
        textDirection: TextDirection.ltr,
        assertiveness: Assertiveness.polite,
      ),
    ]);
  });

  testWidgets('it is said in the window with the focus', (tester) async {
    final other = _OtherWindow(tester.view);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final sent = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        sent.add(message);
        return null;
      },
    );
    await tester.pumpWidget(
      wrapWithView: false,
      ViewCollection(
        views: [
          View(view: tester.view, child: const SizedBox()),
          View(
            view: other,
            child: Focus(focusNode: focus, child: const SizedBox()),
          ),
        ],
      ),
    );
    focus.requestFocus();
    await tester.pump();
    announceToScreenReader('x');
    expect(sent.single, containsPair('data', containsPair('viewId', 7)));
  });

  testWidgets('nothing is sent while the semantics are off', (tester) async {
    announceToScreenReader('x');
    expect(tester.takeAnnouncements(), isEmpty);
  }, semanticsEnabled: false);
}
