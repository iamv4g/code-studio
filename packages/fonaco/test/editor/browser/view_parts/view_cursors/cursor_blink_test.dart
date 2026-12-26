import 'package:donaco/donaco.dart';
import 'package:flutter/animation.dart' show Curves;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_cursors/cursor_blink.dart';

void main() {
  late int now;
  late int changes;
  void Function()? frame;
  late CursorBlink blink;

  void create(CursorBlinking style) {
    // Any start will do.
    now = 12345;
    changes = 0;
    frame = null;
    blink = CursorBlink(
      scheduleAtNextAnimationFrame: (callback) {
        expectSync(frame, isNull);
        frame = callback;
        return toDisposable(() => frame = null);
      },
      now: () => now,
      onChange: () => changes++,
    );
    expect(blink.visibility, 1);
    blink.restart(style);
  }

  /// Lets the time pass, with a frame at its end if one is wanted.
  Future<void> pass(WidgetTester tester, int milliseconds) async {
    now += milliseconds;
    await tester.pump(Duration(milliseconds: milliseconds));
    final callback = frame;
    frame = null;
    callback?.call();
  }

  group('CursorBlink', () {
    // From when to when it goes, as in the CSS of upstream
    for (final (style, from, to) in const [
      (CursorBlinking.smooth, 100, 300),
      (CursorBlinking.phase, 100, 450),
      (CursorBlinking.expand, 100, 400),
    ]) {
      testWidgets('goes as upstream with ${style.name}', (tester) async {
        create(style);
        await pass(tester, 499);
        expect((blink.visibility, frame), (1, null));
        await pass(tester, 1);
        for (var elapsed = 0; elapsed < 2100; elapsed++) {
          final time = elapsed % 1000;
          final position = time < 500 ? time : 1000 - time;
          expect(
            blink.visibility,
            position <= from
                ? 1
                : position >= to
                ? 0
                : closeTo(
                    1 -
                        Curves.easeInOut.transform(
                          (position - from) / (to - from),
                        ),
                    1e-9,
                  ),
            reason: '$elapsed',
          );
          // It needs a frame only while it goes.
          expect(
            frame != null,
            from <= position && position <= to,
            reason: '$elapsed',
          );
          await pass(tester, 1);
        }
        // At each step it is something else.
        expect(changes, inInclusiveRange(4 * (to - from) - 8, 4 * (to - from)));
        blink.dispose();
      });
    }

    testWidgets('comes and goes without a frame with blink', (tester) async {
      create(.blink);
      for (var i = 1; i <= 50; i++) {
        await pass(tester, 499);
        expect((blink.visibility, changes), (i.isOdd ? 1 : 0, i - 1));
        await pass(tester, 1);
        expect((blink.visibility, changes), (i.isOdd ? 0 : 1, i));
      }
      expect(frame, isNull);
      blink.dispose();
    });

    testWidgets('tells that it is there again', (tester) async {
      for (final style in CursorBlinking.values.where((it) => it != .solid)) {
        create(style);
        blink.restart(style);
        expect(changes, 0);
        await pass(tester, 500);
        await pass(tester, 100);
        await pass(tester, 375);
        expect(blink.visibility, 0, reason: style.name);
        changes = 0;
        blink.restart(style);
        expect((blink.visibility, changes), (1, 1), reason: style.name);
        blink.dispose();
      }
    });

    testWidgets('can be late', (tester) async {
      create(.smooth);
      await pass(tester, 500 + 100);
      expect(frame, isNotNull);
      // Between two frames it can be gone and there again.
      for (final (time, visibility) in const [(350, 0), (620, 0), (970, 1)]) {
        now = 12345 + 500 + time;
        blink
          ..restart(.smooth)
          ..dispose();
        expect(blink.visibility, 1);
        create(.smooth);
        now = 12345 + 500 + time;
        await tester.pump(const Duration(milliseconds: 500));
        expect(blink.visibility, visibility);
        expectSync(frame, isNull);
        blink.dispose();
      }
    });

    testWidgets('ends after 10 seconds', (tester) async {
      create(.smooth);
      now += 500 + 9250;
      await tester.pump(const Duration(milliseconds: 500));
      expect(frame, isNotNull);
      expect(blink.visibility, inExclusiveRange(0, 1));
      blink.dispose();

      create(.smooth);
      now += 500 + 10000;
      // A timer that is left would fail the test.
      await tester.pump(const Duration(milliseconds: 500));
      expect((blink.visibility, frame), (1, null));

      // It is there also when it was gone before.
      create(.smooth);
      await pass(tester, 500);
      await pass(tester, 100);
      await pass(tester, 250);
      expect(blink.visibility, 0);
      now += 10000;
      await tester.pump(const Duration(milliseconds: 1000));
      expect((blink.visibility, frame), (1, null));
    });

    testWidgets('does nothing any more after its end', (tester) async {
      for (final style in CursorBlinking.values) {
        create(style);
        blink.dispose();
        await pass(tester, 3000);
        expect((changes, frame), (0, null));
      }
    });
  });
}
