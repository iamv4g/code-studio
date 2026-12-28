import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model/view_model_decoration.dart';
import 'package:donaco/view.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../view_model/test_view_model.dart';

/// The scenario `marginDecorations` compares the lanes and the signs with upstream,
/// also after edits and undo.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  ModelDeltaDecoration sign(
    int first, {
    int? last,
    GlyphMarginLane lane = .center,
    String className = 'sign',
    int zIndex = 0,
    bool isPersistent = false,
  }) => ModelDeltaDecoration(
    range: Range(first, 1, last ?? first, 1),
    options: ModelDecorationOptions(
      description: 'test',
      glyphMarginClassName: className,
      glyphMargin: ModelDecorationGlyphMarginOptions(
        position: lane,
        persistLane: isPersistent,
      ),
      zIndex: zIndex,
    ),
  );

  void withLines(
    int count,
    void Function(ViewModel viewModel, TextModel model, GlyphLanes lanes) body,
  ) => testViewModel(
    [for (var i = 1; i <= count; i++) '$i'],
    EditorOptions(),
    (viewModel, model, _) => body(viewModel, model, GlyphLanes(viewModel)),
  );

  void change(TextModel model, String id, ModelDecorationOptions options) =>
      model.changeDecorations(
        (accessor) => accessor.changeDecorationOptions(id, options),
      );

  List<GlyphMarginLane> lanesAt(ViewModel viewModel, int line) =>
      viewModel.glyphLanes.getLanesAtLine(line);

  /// How often [find] looked through the decorations in view.
  var looks = 0;

  /// The signs in view, each line with the place of the lane and the classes.
  Map<int, List<(int, String)>> find(ViewModel viewModel) {
    final layout = viewModel.viewLayout;
    final viewport = _CountingViewport(
      selections: const [],
      lines: layout.getLinesViewportData(),
      whitespaces: layout.getWhitespaceViewportData(),
      viewModel: viewModel,
    );
    final glyphs = viewport.findGlyphs(viewModel);
    looks = viewport.looks;
    return {
      for (final MapEntry(:key, :value) in glyphs.entries)
        key: [
          for (final Glyph(:laneIndex, :className) in value)
            (laneIndex, className),
        ],
    };
  }

  group('the lanes', () {
    test('are as many as the line with the most needs', () {
      withLines(9, (viewModel, model, lanes) {
        expect(lanes.update(), 1);
        expect(lanesAt(viewModel, 2), [GlyphMarginLane.center]);

        model.deltaDecorations([], [
          sign(2, lane: .right),
          sign(2, lane: .left),
          sign(4),
        ]);
        expect(lanes.update(), 2);
        expect(lanesAt(viewModel, 2), [
          GlyphMarginLane.left,
          GlyphMarginLane.right,
        ]);
        expect(lanesAt(viewModel, 4), [GlyphMarginLane.center]);
      });
    });

    test('that all lines have count also above their sign', () {
      withLines(9, (viewModel, model, lanes) {
        model.deltaDecorations([], [
          sign(2, lane: .right),
          sign(6, lane: .left, isPersistent: true),
        ]);
        expect(lanes.update(), 2);
        expect(lanesAt(viewModel, 2), [
          GlyphMarginLane.left,
          GlyphMarginLane.right,
        ]);
      });
    });

    test('follow a sign that an edit moves, removes or brings back', () {
      withLines(9, (viewModel, model, lanes) {
        const both = [GlyphMarginLane.left, GlyphMarginLane.right];
        const none = [GlyphMarginLane.center];
        final ids = model.deltaDecorations([], [
          sign(3, lane: .left),
          sign(3, lane: .right),
        ]);
        lanes.update();

        model
          ..pushStackElement()
          ..pushEditOperations([], [
            const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'a\nb\n'),
          ], (_) => null)
          ..pushStackElement();
        expect(lanes.update(), 2);
        expect(lanesAt(viewModel, 3), none);
        expect(lanesAt(viewModel, 5), both);

        model.undo();
        lanes.update();
        expect(lanesAt(viewModel, 3), both);
        expect(lanesAt(viewModel, 5), none);

        // Joining two lines, without a new one
        model.applyEdits([
          const SingleEditOperation(range: Range(1, 1, 2, 1), text: ''),
        ]);
        lanes.update();
        expect(lanesAt(viewModel, 2), both);

        change(model, ids[1], sign(1).options);
        lanes.update();
        expect(lanesAt(viewModel, 2), [
          GlyphMarginLane.left,
          GlyphMarginLane.center,
        ]);

        model.deltaDecorations(ids, []);
        expect(lanes.update(), 1);
        expect(lanesAt(viewModel, 2), none);
      });
    });

    test('are gone with the text', () {
      withLines(9, (viewModel, model, lanes) {
        model.deltaDecorations([], [
          sign(3, lane: .left),
          sign(3, lane: .right),
        ]);
        expect(lanes.update(), 2);
        model.setValue('new');
        expect(lanes.update(), 1);
      });
    });
  });

  group('the lanes are only found again', () {
    test('when a sign comes, goes, changes or gets another line', () {
      withLines(9, (viewModel, model, _) {
        var last = model.marginDecorationsVersion;
        bool hasChanged() => last != (last = model.marginDecorationsVersion);
        void insert(String text) => model.applyEdits([
          SingleEditOperation(range: const Range(1, 1, 1, 1), text: text),
        ]);
        ModelDeltaDecoration other() => ModelDeltaDecoration(
          range: const Range(1, 1, 5, 1),
          options: ModelDecorationOptions(description: 'test', className: 'a'),
        );

        // Without a sign never
        insert('a');
        insert('\n');
        final others = model.deltaDecorations([], [other()]);
        change(model, others[0], other().options);
        model.deltaDecorations(others, []);
        expect(hasChanged(), isFalse);

        final ids = model.deltaDecorations([], [sign(3)]);
        expect(hasChanged(), isTrue);
        insert('a');
        expect(hasChanged(), isFalse);
        insert('\n');
        expect(hasChanged(), isTrue);
        model.applyEdits([
          const SingleEditOperation(range: Range(1, 1, 2, 1), text: ''),
        ]);
        expect(hasChanged(), isTrue);
        change(model, ids[0], sign(3, lane: .left).options);
        expect(hasChanged(), isTrue);

        expect(model.getAllMarginDecorations(), hasLength(1));

        // One that loses its sign, after which none is left
        change(model, ids[0], other().options);
        expect(hasChanged(), isTrue);
        insert('\n');
        expect(hasChanged(), isFalse);
        expect(model.getAllMarginDecorations(), isEmpty);

        // And one that gets it
        change(model, ids[0], sign(3).options);
        expect(hasChanged(), isTrue);
        expect(model.getAllMarginDecorations(), hasLength(1));
        model.deltaDecorations(ids, []);
        expect(hasChanged(), isTrue);
        insert('\n');
        expect(hasChanged(), isFalse);
      });
    });
  });

  test('a sign is still found when another one has gone', () {
    withLines(9, (viewModel, model, lanes) {
      final ids = model.deltaDecorations([], [
        sign(2, lane: .left),
        sign(3, lane: .left),
      ]);
      model.deltaDecorations([ids[0]], []);
      lanes.update();
      expect(lanesAt(viewModel, 2), [GlyphMarginLane.center]);
      expect(lanesAt(viewModel, 3), [GlyphMarginLane.left]);
    });
  });

  group('of the signs in a line', () {
    test('each has the place of its lane', () {
      withLines(9, (viewModel, model, lanes) {
        model.deltaDecorations([], [
          sign(2, lane: .right, className: 'r'),
          sign(2, lane: .left, className: 'l'),
          sign(3, lane: .right, className: 'r'),
          sign(4, className: 'c'),
        ]);
        lanes.update();
        expect(find(viewModel), {
          2: [(0, 'l'), (1, 'r')],
          3: [(0, 'r')],
          4: [(0, 'c')],
        });
      });
    });

    test('those with the highest zIndex are seen, together', () {
      withLines(9, (viewModel, model, lanes) {
        model.deltaDecorations([], [
          sign(2, className: 'low'),
          sign(2, className: 'z', zIndex: 1),
          sign(2, className: 'a', zIndex: 1),
          sign(2, className: 'z', zIndex: 1),
          sign(2, className: 'under', zIndex: -1),
        ]);
        lanes.update();
        expect(find(viewModel), {
          2: [(0, 'a z')],
        });
      });
    });

    test('nothing is looked for among others without a sign', () {
      withLines(9, (viewModel, model, lanes) {
        final ids = model.deltaDecorations([], [
          for (var line = 1; line < 9; line++)
            ModelDeltaDecoration(
              range: Range(line, 1, line, 2),
              options: ModelDecorationOptions(description: 'a', className: 'a'),
            ),
        ]);
        lanes.update();
        expect(find(viewModel), isEmpty);
        expect(looks, 0);
        model.deltaDecorations([ids[0]], [sign(1)]);
        lanes.update();
        expect(find(viewModel).keys, [1]);
        expect(looks, 1);
      });
    });

    test('one over several lines is in each that is in view', () {
      withLines(200, (viewModel, model, lanes) {
        model.deltaDecorations([], [sign(1, last: 200)]);
        lanes.update();
        final layout = viewModel.viewLayout
          ..setScrollPosition(.immediate, scrollTop: 1000);
        final PartialViewLinesViewportData(:startLineNumber, :endLineNumber) =
            layout.getLinesViewportData();
        expect(startLineNumber, greaterThan(1));
        expect(endLineNumber, lessThan(200));
        expect(find(viewModel).keys, [
          for (var i = startLineNumber; i <= endLineNumber; i++) i,
        ]);
      });
    });
  });
}

class _CountingViewport({
  required super.selections,
  required super.lines,
  required super.whitespaces,
  required super.viewModel,
}) extends ViewportData {
  int looks = 0;

  @override
  List<ViewModelDecoration> getDecorationsInViewport() {
    looks++;
    return super.getDecorationsInViewport();
  }
}
