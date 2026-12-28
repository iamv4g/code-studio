import 'dart:math' as math;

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

  late GlyphMarginWidgets widgets;

  void withLines(
    int count,
    void Function(ViewModel viewModel, TextModel model, GlyphLanes lanes) body,
  ) => testViewModel([for (var i = 1; i <= count; i++) '$i'], EditorOptions(), (
    viewModel,
    model,
    _,
  ) {
    widgets = GlyphMarginWidgets()..attachTo(viewModel);
    body(viewModel, model, GlyphLanes(viewModel, widgets));
    widgets.dispose();
  });

  void change(TextModel model, String id, ModelDecorationOptions options) =>
      model.changeDecorations(
        (accessor) => accessor.changeDecorationOptions(id, options),
      );

  List<GlyphMarginLane> lanesAt(ViewModel viewModel, int line) =>
      viewModel.glyphLanes.getLanesAtLine(line);

  /// How often [find] looked through the decorations in view.
  var looks = 0;

  /// The line and the lane of each widget that [find] has found, by its content.
  var widgetsInView = <Object?, (int, int)>{};

  /// The signs in view, each line with the place of the lane and the classes.
  Map<int, List<(int, String)>> find(ViewModel viewModel) {
    final layout = viewModel.viewLayout;
    final viewport = _CountingViewport(
      selections: const [],
      lines: layout.getLinesViewportData(),
      whitespaces: layout.getWhitespaceViewportData(),
      viewModel: viewModel,
    );
    final (:signs, widgets: inView) = viewport.findGlyphs(viewModel, widgets);
    widgetsInView = {
      for (final GlyphWidgetInView(:widget, :lineNumber, :laneIndex) in inView)
        widget.content: (lineNumber, laneIndex),
    };
    looks = viewport.looks;
    return {
      for (final MapEntry(:key, :value) in signs.entries)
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

  group('a widget', () {
    GlyphMarginWidget add(
      String name,
      int line, {
      int? last,
      GlyphMarginLane lane = .center,
      int zIndex = 0,
    }) {
      final widget = GlyphMarginWidget(
        lineNumber: line,
        endLineNumber: last,
        lane: lane,
        zIndex: zIndex,
        content: name,
      );
      widgets.add(widget);
      return widget;
    }

    test('takes a lane, and gives it back', () {
      withLines(9, (viewModel, model, lanes) {
        model.deltaDecorations([], [sign(2)]);
        final widget = add('a', 2, last: 3, lane: .right);
        expect(lanes.update(), 2);
        expect(lanesAt(viewModel, 2), [
          GlyphMarginLane.center,
          GlyphMarginLane.right,
        ]);
        expect(lanesAt(viewModel, 3), [GlyphMarginLane.right]);
        expect(lanesAt(viewModel, 4), [GlyphMarginLane.center]);
        expect(find(viewModel), {
          2: [(0, 'sign')],
        });
        expect(widgetsInView, {'a': (2, 1)});

        widget.lane = .left;
        lanes.update();
        find(viewModel);
        expect(widgetsInView, {'a': (2, 0)});

        widget.moveTo(9);
        expect(lanes.update(), 1);
        expect(lanesAt(viewModel, 9), [GlyphMarginLane.left]);

        widgets.remove(widget);
        lanes.update();
        expect(lanesAt(viewModel, 9), [GlyphMarginLane.center]);
        find(viewModel);
        expect(widgetsInView, isEmpty);
      });
    });

    test('is seen with the highest zIndex of its lane, or with that of the '
        'signs', () {
      withLines(9, (viewModel, model, lanes) {
        model.deltaDecorations([], [
          sign(2, className: 'low'),
          sign(2, className: 'high', zIndex: 2),
        ]);
        final first = add('first', 2, zIndex: 1);
        final second = add('second', 2, zIndex: 1);
        void expectSeen(String name) {
          lanes.update();
          final signs = find(viewModel);
          expect(
            {
              ...widgetsInView.keys,
              for (final (_, className) in signs[2] ?? const []) className,
            },
            {name},
          );
        }

        expectSeen('high');
        first.zIndex = 2;
        expectSeen('first');
        second.zIndex = 2;
        expectSeen('first');
        second.zIndex = 3;
        expectSeen('second');
        widgets.remove(second);
        expectSeen('first');
      });
    });

    test('is beside the first of its lines that is in view', () {
      withLines(200, (viewModel, model, lanes) {
        add('one', 3);
        add('many', 3, last: 150, lane: .left);
        lanes.update();
        find(viewModel);
        expect(widgetsInView, {'one': (3, 1), 'many': (3, 0)});
        final layout = viewModel.viewLayout
          ..setScrollPosition(.immediate, scrollTop: 1000);
        final first = layout.getLinesViewportData().startLineNumber;
        expect(first, greaterThan(3));
        find(viewModel);
        expect(widgetsInView, {'many': (first, 0)});
        layout.setScrollPosition(.immediate, scrollTop: 100000);
        find(viewModel);
        expect(widgetsInView, isEmpty);
        final last = layout.getLinesViewportData().endLineNumber;
        add('last', last);
        lanes.update();
        find(viewModel);
        expect(widgetsInView, {'last': (last, 0)});
      });
    });

    test('is not beside a line that is folded away', () {
      withLines(9, (viewModel, model, lanes) {
        final widget = add('a', 3, last: 4);
        lanes.update();
        viewModel.setHiddenAreas([const Range(3, 1, 3, 1)]);
        find(viewModel);
        expect(widgetsInView, {'a': (3, 0)});
        expect(widgets.findLineOf(widget), 3);
        viewModel.setHiddenAreas([const Range(3, 1, 4, 1)]);
        find(viewModel);
        expect(widgetsInView, isEmpty);
        expect(widgets.findLineOf(widget), isNull);
      });
    });

    test(
      'goes on behind lines that are folded away at the start or the end',
      () {
        withLines(9, (viewModel, _, _) {
          int? find(int first, int last) => widgets.findLineOf(
            GlyphMarginWidget(lineNumber: first, endLineNumber: last),
          );
          viewModel.setHiddenAreas([
            const Range(1, 1, 3, 1),
            const Range(7, 1, 9, 1),
          ]);
          expect(find(1, 3), isNull);
          expect(find(1, 4), 1);
          expect(find(2, 9), 1);
          expect(find(6, 9), 3);
          expect(find(7, 9), isNull);
        });
      },
    );

    for (final hasInjected in [false, true]) {
      test(
        'has the first line that a look at each line finds, also with wrapped '
        'lines${hasInjected ? ' and rows of injected text' : ''}',
        () {
          const lineCount = 6;
          testViewModel(
            // The second and the last one have several rows, and the second row of the
            // last begins behind its first letter.
            ['1', 'a bbbbbbbb cccccccc', '3', '4', '5', '\u3042bbbbbbbb'],
            EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 8),
            (viewModel, model, _) {
              widgets = GlyphMarginWidgets()..attachTo(viewModel);
              const injected = InjectedTextOptions(
                content: ' aaaaaaa bbbbbbb ',
              );
              if (hasInjected) {
                model.deltaDecorations([], [
                  for (final (line, column, isBefore) in const [
                    (1, 2, false),
                    (3, 1, true),
                    (4, 2, false),
                    (5, 1, true),
                    (6, 1, true),
                  ])
                    ModelDeltaDecoration(
                      range: Range(line, column, line, column),
                      options: ModelDecorationOptions(
                        description: 'test',
                        showIfCollapsed: true,
                        before: isBefore ? injected : null,
                        after: isBefore ? null : injected,
                      ),
                    ),
                ]);
              }
              final converter = viewModel.coordinatesConverter;
              for (final hidden in const [
                <Range>[],
                [Range(1, 1, 1, 1)],
                [Range(2, 1, 3, 1)],
                [Range(3, 1, 4, 1), Range(6, 1, 6, 1)],
                [Range(4, 1, 5, 1)],
                [Range(1, 1, 2, 1), Range(5, 1, 6, 1)],
              ]) {
                viewModel.setHiddenAreas(hidden);
                // The line of the text of each row
                final lines = [
                  for (var row = 1; row <= viewModel.lineCount; row++)
                    converter
                        .convertViewPositionToModelPosition(Position(row, 1))
                        .lineNumber,
                ];
                if (hidden.isEmpty) {
                  expect(lines, hasLength(hasInjected ? 24 : lineCount + 4));
                }
                for (var first = 1; first <= lineCount; first++) {
                  // Several lines begin behind an injected text at their start.
                  final begin = lines.contains(first)
                      ? converter
                            .convertModelPositionToViewPosition(
                              Position(first, 1),
                              affinity: .right,
                            )
                            .lineNumber
                      : 1;
                  for (var last = first; last <= lineCount; last++) {
                    final widget = GlyphMarginWidget(
                      lineNumber: first,
                      endLineNumber: last,
                    );
                    // The last one counts only where it begins.
                    final rows = [
                      for (final (index, line) in lines.indexed)
                        if (line >= first &&
                            line <= last &&
                            (line < last || lines.indexOf(line) == index) &&
                            (first == last || index + 1 >= begin))
                          index + 1,
                    ];
                    for (var start = 1; start <= lines.length; start++) {
                      expect(
                        widgets.findLineOf(widget, startLineNumber: start),
                        rows.where((row) => row >= start).firstOrNull,
                        reason: '$hidden, $first to $last from $start',
                      );
                    }
                  }
                }
              }
              widgets.dispose();
            },
          );
        },
      );
    }

    test('stays on the line that its owner says after the line was put behind '
        'another', () {
      withLines(3, (viewModel, model, lanes) {
        final widget = add('a', 2);
        void edit(Range range, String text) =>
            model.applyEdits([SingleEditOperation(range: range, text: text)]);
        edit(const Range(1, 2, 2, 1), '');
        expect(widget.lineNumber, 1);
        var told = 0;
        final listener = widgets.onDidChange.listen((_) => told++);
        widget.moveTo(1);
        expect(told, 0);
        listener.dispose();
        edit(const Range(1, 1, 1, 1), 'xy');
        edit(const Range(1, 2, 1, 2), '\n');
        expect(widget.lineNumber, 1);
      });
    });

    test('of several lines stands beside the row of a sign on them, when an injected '
        'text fills the first rows', () {
      testViewModel(
        ['1', '2', '3', '4'],
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 8),
        (viewModel, model, _) {
          widgets = GlyphMarginWidgets()..attachTo(viewModel);
          final lanes = GlyphLanes(viewModel, widgets);
          final ids = model.deltaDecorations([], [
            ModelDeltaDecoration(
              range: const Range(2, 1, 2, 1),
              options: ModelDecorationOptions(
                description: 'test',
                showIfCollapsed: true,
                before: const InjectedTextOptions(content: 'aaaaaaa bbbbbbb '),
              ),
            ),
          ]);
          expect(viewModel.lineCount, 6);
          for (final (last, row) in const [(2, 2), (3, 4), (4, 4)]) {
            final widget = add('a', 2, last: last, lane: .left);
            final signs = model.deltaDecorations([], [sign(2, last: last)]);
            lanes.update();
            final signsInView = find(viewModel);
            expect(widgetsInView, {'a': (row, 0)}, reason: '$last');
            // A single line has its first row, as upstream. A sign on it has not.
            expect(signsInView.keys.reduce(math.min), 4, reason: '$last');
            widgets.remove(widget);
            model.deltaDecorations(signs, const []);
          }
          model.deltaDecorations(ids, const []);
          widgets.dispose();
        },
      );
    });

    test('has no line without a text', () {
      withLines(9, (viewModel, model, lanes) {
        final widget = add('a', 3);
        expect(widgets.findLineOf(widget), 3);
        widgets.attachTo(null);
        expect(widgets.findLineOf(widget), isNull);
      });
    });

    test('follows the text, also with its lanes', () {
      withLines(9, (viewModel, model, lanes) {
        final widget = add('a', 3, last: 4, lane: .left);
        void edit(Range range, String text) =>
            model.applyEdits([SingleEditOperation(range: range, text: text)]);
        lanes.update();
        edit(const Range(1, 1, 1, 1), '\n');
        expect([widget.lineNumber, widget.endLineNumber], [4, 5]);
        lanes.update();
        expect(lanesAt(viewModel, 3), [GlyphMarginLane.center]);
        expect(lanesAt(viewModel, 5), [GlyphMarginLane.left]);
        // A line more between its own
        edit(const Range(4, 2, 4, 2), '\n');
        expect([widget.lineNumber, widget.endLineNumber], [4, 6]);
        edit(const Range(2, 1, 7, 1), '');
        // None of its lines is left, and it has the one in their place.
        expect([widget.lineNumber, widget.endLineNumber], [2, 2]);
        model.setValue('x');
        expect([widget.lineNumber, widget.endLineNumber], [1, 1]);
        expect(lanes.update(), 1);
        expect(lanesAt(viewModel, 1), [GlyphMarginLane.left]);
      });
    });

    test('of one line stays with that one when it is split', () {
      withLines(9, (viewModel, model, lanes) {
        final widget = add('a', 3);
        final other = add('b', 7, last: 7);
        void edit(Range range, String text) =>
            model.applyEdits([SingleEditOperation(range: range, text: text)]);
        edit(const Range(7, 1, 7, 1), 'x\n\n');
        edit(const Range(3, 1, 3, 1), 'x\n\n');
        expect([widget.lineNumber, widget.endLineNumber], [3, 3]);
        expect([other.lineNumber, other.endLineNumber], [9, 11]);
        // An empty line comes in front of its text, and goes.
        edit(const Range(3, 1, 3, 1), '\n');
        edit(const Range(3, 1, 4, 1), '');
        expect([widget.lineNumber, widget.endLineNumber], [3, 3]);
        // It can get several, and one again.
        widget.moveTo(3, endLineNumber: 3);
        edit(const Range(3, 1, 3, 1), 'x\n');
        expect(widget.endLineNumber, 4);
        widget.moveTo(3);
        edit(const Range(3, 1, 3, 1), 'x\n');
        expect(widget.endLineNumber, 3);
      });
    });

    test('has the lines that are left of its own', () {
      withLines(9, (viewModel, model, lanes) {
        final widget = add('a', 4, last: 6);
        final other = add('b', 4);
        model.applyEdits([
          const SingleEditOperation(range: Range(3, 1, 5, 1), text: ''),
        ]);
        expect([widget.lineNumber, widget.endLineNumber], [3, 4]);
        expect(other.lineNumber, 3);
      });
    });

    // The lines have one letter each. In the order: what is deleted, the text in its
    // place, the lines of a widget that had those from 4 to 6, and that of one in line 4.
    for (final (range, text, several, one)
        in const <(Range, String, (int, int), int)>[
          // From above, with whole lines and into them
          (Range(3, 1, 5, 1), '', (3, 4), 3),
          (Range(3, 1, 6, 1), '', (3, 3), 3),
          (Range(3, 2, 5, 1), '', (3, 4), 3),
          (Range(3, 2, 4, 1), '', (3, 5), 3),
          // From below
          (Range(6, 1, 8, 1), '', (4, 5), 4),
          (Range(5, 1, 8, 1), '', (4, 4), 4),
          (Range(5, 2, 7, 1), '', (4, 5), 4),
          (Range(4, 2, 9, 2), '', (4, 4), 4),
          // In the middle
          (Range(5, 1, 6, 1), '', (4, 5), 4),
          (Range(4, 2, 6, 1), '', (4, 4), 4),
          (Range(4, 1, 5, 1), '', (4, 5), 4),
          // All of them, and then it is the line in their place
          (Range(4, 1, 7, 1), '', (4, 4), 4),
          (Range(2, 1, 8, 1), '', (2, 2), 2),
          (Range(3, 2, 6, 2), '', (3, 3), 3),
          (Range(3, 2, 9, 2), '', (3, 3), 3),
          (Range(4, 1, 9, 2), '', (4, 4), 4),
          // Other lines come in their place.
          (Range(4, 1, 7, 1), 'x\ny\n', (4, 5), 4),
          (Range(4, 1, 6, 2), 'x', (4, 4), 4),
          (Range(3, 1, 5, 1), 'x\n', (4, 5), 4),
        ]) {
      test(
        'has the right lines after $range is "${text.replaceAll('\n', r'\n')}"',
        () {
          withLines(9, (viewModel, model, lanes) {
            final widget = add('a', 4, last: 6);
            final other = add('b', 4);
            model.applyEdits([SingleEditOperation(range: range, text: text)]);
            expect((widget.lineNumber, widget.endLineNumber), several);
            expect((other.lineNumber, other.endLineNumber), (one, one));
          });
        },
      );
    }

    test('has all of a last line that is new or was changed meanwhile', () {
      withLines(2, (viewModel, model, lanes) {
        final widget = add('a', 1, last: 1);
        void split() {
          final end = model.getLineMaxColumn(1) - 1;
          model.applyEdits([
            SingleEditOperation(range: Range(1, end, 1, end), text: '\n'),
          ]);
        }

        model.setValue('longer\nb');
        split();
        expect(widget.endLineNumber, 2);
        widgets.remove(widget);
        model.setValue('longer than before\nb');
        widget.moveTo(1, endLineNumber: 1);
        widgets.add(widget);
        split();
        expect(widget.endLineNumber, 2);
        widget
          ..moveTo(1, endLineNumber: 1)
          ..moveTo(1, endLineNumber: 1);
        model.applyEdits([
          const SingleEditOperation(range: Range(2, 1, 2, 1), text: '\n'),
        ]);
        expect(widget.endLineNumber, 1);
      });
    });

    test('makes no letter look for the lanes, but each other line', () {
      withLines(9, (viewModel, model, lanes) {
        add('a', 3, last: 4, lane: .left);
        void insert(int line, String text) => model.applyEdits([
          SingleEditOperation(range: Range(line, 1, line, 1), text: text),
        ]);

        /// Whether the lanes are found again after others were set.
        bool findsAgain() {
          viewModel.glyphLanes.reset(20);
          lanes.update();
          return viewModel.glyphLanes
              .getLanesAtLine(4)
              .contains(GlyphMarginLane.left);
        }

        lanes.update();
        for (final line in [1, 3, 4, 9]) {
          insert(line, 'x');
          expect(findsAgain(), isFalse);
        }
        insert(9, '\n');
        expect(findsAgain(), isFalse);
        insert(4, '\n');
        expect(findsAgain(), isTrue);
        insert(1, '\n');
        expect(findsAgain(), isTrue);
      });
    });

    test('has the zIndex of a sign if none is given', () {
      expect(
        GlyphMarginWidget(lineNumber: 1).zIndex,
        ModelDecorationOptions(description: 'test').zIndex,
      );
    });

    test('tells of each change of its own', () {
      withLines(9, (viewModel, model, lanes) {
        final widget = add('a', 3);
        var told = 0;
        final listener = widgets.onDidChange.listen((_) => told++);
        widget
          ..moveTo(3)
          ..lane = .center
          ..zIndex = 0;
        expect(told, 0);
        widget
          ..moveTo(3, endLineNumber: 5)
          ..lane = .left
          ..zIndex = 1;
        expect(told, 3);
        listener.dispose();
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
