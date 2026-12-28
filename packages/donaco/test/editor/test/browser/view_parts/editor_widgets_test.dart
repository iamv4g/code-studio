import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  group('EditorWidgets', () {
    late OverlayWidgets widgets;
    late int count;
    late IDisposable listener;

    setUp(() {
      count = 0;
      widgets = OverlayWidgets();
      listener = widgets.onDidChange.listen((_) => count++);
    });
    tearDown(() {
      listener.dispose();
      widgets.dispose();
    });

    test('one stays in the editor if nobody says so', () {
      expect(OverlayWidget().overflowsEditor, isFalse);
      expect(ContentWidget().overflowsEditor, isFalse);
    });

    test('keeps the order in which they were added', () {
      expect(widgets.isEmpty, isTrue);
      final all = [for (var i = 0; i < 3; i++) OverlayWidget(content: i)];
      all.forEach(widgets.add);
      expect(widgets.all, all);
      expect(widgets.isEmpty, isFalse);
      widgets
        ..remove(all[0])
        ..add(all[0]);
      expect([for (final widget in widgets.all) widget.content], [1, 2, 0]);
    });

    test('tells of each change once, and of nothing else', () {
      final widget = OverlayWidget(place: const .corner(.topRight));
      widget.place = const .corner(.topCenter);
      expect(count, 0);
      widgets.add(widget);
      expect(count, 1);
      widget.place = const .corner(.topRight);
      expect(count, 2);
      widget.place = const .corner(.topRight);
      expect(count, 2);
      widgets.remove(widget);
      expect(count, 3);
      widgets.remove(widget);
      widget.place = null;
      expect(count, 3);
    });

    test('a widget is in one editor only', () {
      final widget = OverlayWidget();
      final other = OverlayWidgets();
      widgets.add(widget);
      expect(() => widgets.add(widget), throwsStateError);
      expect(() => other.add(widget), throwsStateError);
      expect(other.contains(widget), isFalse);
      other.remove(widget);
      expect(widgets.contains(widget), isTrue);
      widgets.remove(widget);
      expect(widgets.contains(widget), isFalse);
      other.add(widget);
      expect(other.contains(widget), isTrue);
      other.dispose();
    });

    test('lets go of its widgets at its end', () {
      final widget = OverlayWidget();
      widgets
        ..add(widget)
        ..dispose();
      expect(widgets.all, isEmpty);
      final other = OverlayWidgets()..add(widget);
      expect(other.contains(widget), isTrue);
      other.dispose();
      // An owner that ends later does not have to ask.
      widgets.add(widget);
      expect(widgets.contains(widget), isFalse);
      widgets.remove(widget);
      expect(widgets.all, isEmpty);
      expect(count, 1);
    });
  });
}
