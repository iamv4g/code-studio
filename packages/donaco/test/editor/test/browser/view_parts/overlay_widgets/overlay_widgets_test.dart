import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../test_code_editor.dart';

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  group('OverlayWidgets', () {
    test('one asks for no width and has no place if nobody says so', () {
      final widget = OverlayWidget();
      expect(widget.minContentWidth, 0);
      expect(widget.place, isNull);
    });

    test('has the text at least as wide as the widest wants it', () {
      withTestCodeEditor('one', (editor) {
        final layout = editor.viewModel.viewLayout..maxLineWidth = 50;
        final before = layout.scrollWidth;
        final widgets = OverlayWidgets();
        final narrow = OverlayWidget(minContentWidth: before + 100.0);
        final wide = OverlayWidget(minContentWidth: before + 200.0);
        widgets
          ..add(narrow)
          ..add(wide);
        expect(layout.scrollWidth, before);
        widgets.attachTo(editor.viewModel);
        expect(layout.scrollWidth, before + 200);
        wide.minContentWidth = before + 300.0;
        expect(layout.scrollWidth, before + 300);
        widgets.remove(wide);
        expect(layout.scrollWidth, before + 100);
        narrow.minContentWidth = 0;
        expect(layout.scrollWidth, before);
        widgets.dispose();
      });
    });

    group('placeAll', () {
      /// The corners in an editor that is 600 pixels wide and 400 high.
      List<(double, double)> place(
        List<(OverlayWidgetPlace, double, double)> widgets, {
        EditorMinimapOptions? minimap,
        void Function(EditorLayoutInfo layoutInfo)? onLayout,
      }) {
        late List<(double, double)> result;
        withTestCodeEditor(
          'one',
          options: EditorOptions(
            minimap: minimap ?? const EditorMinimapOptions(enabled: false),
          ),
          (editor) {
            editor.configuration.environment = const EditorEnvironment(
              width: 600,
              height: 400,
            );
            final layoutInfo = editor.configuration.options.get(.layoutInfo);
            onLayout?.call(layoutInfo);
            result = [
              for (final (:left, :top) in OverlayWidgets.placeAll([
                for (final (place, width, height) in widgets)
                  (place: place, width: width, height: height),
              ], layoutInfo))
                (left, top),
            ];
          },
        );
        return result;
      }

      test('has each corner', () {
        late double scrollbar;
        late double height;
        final places = place(
          const [
            (.corner(.topRight), 100, 30),
            (.corner(.bottomRight), 100, 30),
            (.corner(.topCenter), 100, 30),
            (.at(left: 12.5, top: 7), 100, 30),
          ],
          onLayout: (it) {
            scrollbar = it.verticalScrollbarWidth.toDouble();
            height = it.horizontalScrollbarHeight.toDouble();
          },
        );
        expect(scrollbar, greaterThan(0));
        expect(height, greaterThan(0));
        expect(places, [
          (500 - 2 * scrollbar, 0),
          (500 - 2 * scrollbar, 370 - 2 * height),
          ((600 - scrollbar - 100) / 2, 0),
          (12.5, 7),
        ]);
      });

      test('has the stack of a corner from its edge, by the ordinals', () {
        final [last, first, alone, second, below, above] = place(const [
          (.corner(.topRight, stackOrdinal: 3), 10, 30),
          (.corner(.topRight, stackOrdinal: 0), 40, 20),
          (.corner(.topRight), 10, 15),
          (.corner(.topRight, stackOrdinal: 0), 10, 5),
          (.corner(.bottomRight, stackOrdinal: 1), 10, 30),
          (.corner(.bottomRight, stackOrdinal: 2), 10, 40),
        ]);
        expect([first.$2, second.$2, last.$2, alone.$2], [0, 20, 25, 0]);
        expect(below.$2 - above.$2, 40);
        // All end at the same side.
        expect(first.$1 + 40, last.$1 + 10);
      });

      test('keeps the order of those with the same ordinal', () {
        final places = place([
          for (var i = 0; i < 100; i++)
            (const .corner(.topCenter, stackOrdinal: 1), 10, 2),
        ]);
        expect(
          [for (final (_, top) in places) top],
          [for (var i = 0; i < 100; i++) 2.0 * i],
        );
      });

      test('stands beside a minimap', () {
        const widgets = [
          (OverlayWidgetPlace.corner(.topRight), 100.0, 30.0),
          (OverlayWidgetPlace.corner(.topCenter), 100.0, 30.0),
        ];
        for (final side in MinimapSide.values) {
          late EditorLayoutInfo layoutInfo;
          final [right, center] = place(
            widgets,
            minimap: EditorMinimapOptions(enabled: true, side: side),
            onLayout: (it) => layoutInfo = it,
          );
          final EditorLayoutInfo(:minimap, :verticalScrollbarWidth) =
              layoutInfo;
          final EditorMinimapLayoutInfo(:minimapLeft, :minimapWidth) = minimap;
          expect(minimapWidth, greaterThan(0));
          expect(
            right.$1,
            600 - 2 * verticalScrollbarWidth - minimapWidth - 100,
          );
          // In the middle of what is left
          final (start, end) = side == .left
              ? (minimapWidth, 600 - verticalScrollbarWidth)
              : (0, minimapLeft);
          expect(center.$1 - start, end - (center.$1 + 100));
        }
      });
    });

    test('a place is equal to one with the same values', () {
      const OverlayWidgetPlace corner = .corner(.topRight, stackOrdinal: 1);
      const OverlayWidgetPlace offset = .at(left: 1, top: 2);
      // ignore: prefer_const_constructors
      final same = OverlayWidgetCorner(.topRight, stackOrdinal: 1);
      // ignore: prefer_const_constructors
      final sameOffset = OverlayWidgetOffset(left: 1, top: 2);
      expect((same, sameOffset), (corner, offset));
      expect(
        (same.hashCode, sameOffset.hashCode),
        (corner.hashCode, offset.hashCode),
      );
      for (final other in const <OverlayWidgetPlace>[
        .corner(.topRight),
        .corner(.bottomRight, stackOrdinal: 1),
        .at(left: 1, top: 3),
        .at(left: 2, top: 2),
      ]) {
        expect(other, isNot(corner));
        expect(other, isNot(offset));
      }
    });
  });
}
