import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/mouse_handler.dart';
import 'package:donaco/src/editor/browser/controller/mouse_target.dart';
import 'package:donaco/src/editor/browser/view/view_controller.dart';
import 'package:donaco/src/editor/browser/view/view_user_input_events.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../../../../platform/theme/test/common/test_theme_service.dart';
import '../test_code_editor.dart';

const _kCharacterWidth = 10.0;

/// Every character is ten pixels wide.
class const _Text(final ViewContext _context) implements IPaintedText {
  @override
  Iterable<PaintedCursor> get cursors => const [];

  @override
  ({double left, double right})? getExtentOfLine(int lineNumber) => (
    left: 0,
    right:
        (_context.viewModel.getLineMaxColumn(lineNumber) - 1) *
        _kCharacterWidth,
  );

  @override
  int? getLeftOf(Position position) =>
      ((position.column - 1) * _kCharacterWidth).round();

  @override
  int? getColumnAt(int lineNumber, double left) =>
      ((left / _kCharacterWidth).round() + 1).clamp(
        1,
        _context.viewModel.getLineMaxColumn(lineNumber),
      );
}

/// An editor with a mouse, whose frames come when a test asks for them.
class _Mouse(
  final TestCodeEditor editor, {
  final EditorMouseEvents? _eventsOfEditor,
}) {
  final List<void Function()> frames = [];
  int now = 1000;
  int frameCount = 0;

  /// The widget under the mouse.
  EditorWidget? widget;

  /// Who listens to its events.
  final listeners = DisposableStore();

  /// How often it looked for what is under the mouse.
  int searchCount = 0;
  late final MouseHandler handler;
  late final MouseTargetFinder targets;
  late final ViewZones zones = ViewZones(
    editor.configuration,
    editor.viewModel,
  );
  late final ViewContext _context = ViewContext(
    editor.configuration,
    TestColorTheme(),
    editor.viewModel,
  );

  this {
    editor.configuration.environment = const EditorEnvironment(
      width: 600,
      height: 240,
    );
    targets = MouseTargetFinder(_context, _Text(_context));
    handler = MouseHandler(
      _context,
      ViewController(editor),
      targets: targets,
      zones: zones,
      getTargetAt: (x, y) {
        searchCount++;
        return targets.find(x, y, widget: widget);
      },
      scheduleAtNextAnimationFrame: (callback) {
        frames.add(callback);
        return toDisposable(() => frames.remove(callback));
      },
      now: () => now,
      eventsOfEditor: _eventsOfEditor,
    );
  }

  EditorLayoutInfo get layout =>
      _context.configuration.options.get(.layoutInfo);

  /// The place in front of the character at [column] of the [line] in view.
  MouseInput at(
    int line,
    int column, {
    MouseButton? button = .left,
    bool shiftKey = false,
    bool altKey = false,
    bool ctrlKey = false,
  }) => MouseInput(
    x: layout.contentLeft + (column - 1) * _kCharacterWidth + 2,
    y: (line - 0.5) * _context.configuration.options.get(.lineHeight),
    button: button,
    shiftKey: shiftKey,
    altKey: altKey,
    ctrlKey: ctrlKey,
  );

  /// A place that is so far [above], [below], [left] or [right] of the text.
  MouseInput outside({
    double? above,
    double? below,
    double? left,
    double? right,
  }) => MouseInput(
    x: left != null
        ? layout.contentLeft - left
        : right != null
        ? layout.width - layout.verticalScrollbarWidth + right
        : layout.contentLeft + 32,
    y: above != null
        ? -above
        : below != null
        ? layout.height + below
        : 30,
    button: .left,
  );

  void click(MouseInput input, {int after = 50}) {
    now += after;
    handler
      ..onMouseDown(input)
      ..stop();
  }

  void nextFrame([int milliseconds = 16]) {
    now += milliseconds;
    for (final callback in frames.toList()) {
      if (frames.remove(callback)) {
        frameCount++;
        callback();
      }
    }
  }
}

/// Counts how often the view has to scroll to a cursor.
class _Reveals() extends ViewEventHandler {
  int count = 0;

  @override
  bool handleEvent(ViewEvent event) {
    if (event is ViewRevealEvent) {
      count++;
    }
    return false;
  }
}

/// Ends a drag as soon as it has selected something.
class _Ender(final MouseHandler _handler) extends ViewEventHandler {
  @override
  bool handleEvent(ViewEvent event) {
    if (event is ViewCursorStateChangedEvent) {
      _handler.stop();
    }
    return false;
  }
}

void _withMouse(
  String text,
  void Function(_Mouse mouse, TestCodeEditor editor) body, {
  EditorOptions? options,
  EditorMouseEvents? eventsOfEditor,
}) => withTestCodeEditor(text, options: options, (editor) {
  final mouse = _Mouse(editor, eventsOfEditor: eventsOfEditor);
  try {
    body(mouse, editor);
  } finally {
    mouse.listeners.dispose();
    mouse.handler.dispose();
    mouse.zones.dispose();
  }
  expect(mouse.frames, isEmpty, reason: 'after the end');
});

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  group('MouseHandler', () {
    tearDown(() => operatingSystem = .linux);

    test('puts the cursor where the mouse is, and selects up to it', () {
      _withMouse('one two\nthree', (mouse, editor) {
        final handler = mouse.handler;
        expect(handler.onMouseDown(mouse.at(1, 3)), isTrue);
        expect(editor.selection, const Selection(1, 3, 1, 3));
        expect(handler.isActive, isTrue);
        handler.onMouseMove(mouse.at(2, 4));
        expect(editor.selection, const Selection(1, 3, 2, 4));
        handler.onMouseMove(mouse.at(1, 1));
        expect(editor.selection, const Selection(1, 3, 1, 1));
        handler.stop();
        expect(handler.isActive, isFalse);
        handler.onMouseMove(mouse.at(2, 2));
        expect(editor.selection, const Selection(1, 3, 1, 1));
      });
    });

    test('goes on from the cursor when Shift is held', () {
      _withMouse('one two', (mouse, editor) {
        editor.position = const Position(1, 2);
        mouse.click(mouse.at(1, 6, shiftKey: true));
        expect(editor.selection, const Selection(1, 2, 1, 6));
      });
    });

    test(
      'selects columns with Shift and Alt, also behind the end of a line',
      () {
        _withMouse('one two\n\nthree', (mouse, editor) {
          editor.position = const Position(1, 2);
          mouse.click(mouse.at(2, 5, shiftKey: true, altKey: true));
          expect(editor.selections, const [Selection(1, 2, 1, 5)]);
        });
      },
    );

    test('reads the keys again at each move', () {
      _withMouse(
        'one\ntwo\nthree',
        options: EditorOptions(multiCursorModifier: .ctrlCmd),
        (mouse, editor) {
          mouse.handler
            ..onMouseDown(mouse.at(1, 1))
            ..onMouseMove(mouse.at(3, 3, altKey: true));
          expect(editor.selections, const [
            Selection(1, 1, 1, 3),
            Selection(2, 1, 2, 3),
            Selection(3, 1, 3, 3),
          ]);
        },
      );
    });

    test('counts the clicks at one place', () {
      _withMouse('one two\nthree', (mouse, editor) {
        final place = mouse.at(1, 2);
        final expected = [
          const Selection(1, 2, 1, 2),
          const Selection(1, 1, 1, 4),
          const Selection(1, 1, 2, 1),
          const Selection(1, 1, 2, 6),
          const Selection(1, 1, 2, 6),
        ];
        for (final selection in expected) {
          mouse.click(place);
          expect(editor.selection, selection);
        }
      });
    });

    test('leaves one cursor when no key is held', () {
      for (final (system, modifier) in const [
        (OperatingSystem.linux, MultiCursorModifier.alt),
        (OperatingSystem.linux, MultiCursorModifier.ctrlCmd),
        (OperatingSystem.macintosh, MultiCursorModifier.ctrlCmd),
      ]) {
        operatingSystem = system;
        _withMouse(
          options: EditorOptions(multiCursorModifier: modifier),
          'one two',
          (mouse, editor) {
            for (final column in [2, 6]) {
              final MouseInput(:x, :y) = mouse.at(1, column);
              mouse.click(MouseInput(x: x, y: y, button: .left));
              expect(editor.viewModel.selections, [
                Selection(1, column, 1, column),
              ]);
            }
          },
        );
      }
    });

    test('leaves the text alone on a widget', () {
      _withMouse('one two', (mouse, editor) {
        final pressed = <MouseTarget>[];
        mouse.listeners.add(
          mouse.handler.events.onDown.listen(
            (event) => pressed.add(event.target),
          ),
        );
        final content = ContentWidget();
        final focusing = ContentWidget(focusesText: true);
        final overlay = OverlayWidget();
        for (final (widget, button, focuses) in [
          (content, MouseButton.left, false),
          (focusing, MouseButton.left, true),
          (focusing, MouseButton.right, true),
          (overlay, MouseButton.left, false),
        ]) {
          mouse.widget = widget;
          final input = mouse.at(1, 3, button: button);
          expect(mouse.handler.onMouseDown(input), focuses);
          expect(mouse.handler.isActive, isFalse);
          mouse.handler.onMouseUp(input);
          expect(mouse.handler.onTap(mouse.at(1, 3), count: 1), focuses);
          expect(editor.selection, const Selection(1, 1, 1, 1));
        }
        expect(
          [
            for (final target in pressed)
              switch (target) {
                ContentWidgetTarget(:final widget) => widget,
                OverlayWidgetTarget(:final widget) => widget,
                _ => null,
              },
          ],
          [
            for (final widget in [content, focusing, focusing, overlay])
              for (var i = 0; i < 2; i++) widget,
          ],
        );
      });
    });

    test('begins to count anew after a while, and at another place', () {
      _withMouse('one two', (mouse, editor) {
        final place = mouse.at(1, 2);
        void expectSelected(String text, MouseInput second, {int after = 50}) {
          mouse
            ..click(place, after: 5000)
            ..click(second, after: after);
          expect(editor.model.getValueInRange(editor.selection), text);
        }

        expectSelected('one', place, after: 400);
        expectSelected('', place, after: 401);
        MouseInput moved(double x, double y) =>
            MouseInput(x: place.x + x, y: place.y + y, button: .left);
        expectSelected('one', moved(-4, 4));
        expectSelected('', moved(0, 5));
        // Another character
        expectSelected('', moved(4, 0));

        // Behind the end of the line, where all places are the same.
        final end = mouse.at(1, 12);
        mouse
          ..click(end, after: 5000)
          ..click(mouse.at(1, 20));
        expect(editor.model.getValueInRange(editor.selection), '');
        mouse.click(mouse.at(1, 20));
        expect(editor.model.getValueInRange(editor.selection), 'two');

        // With another button
        operatingSystem = .linux;
        mouse
          ..click(place, after: 5000)
          ..click(mouse.at(1, 2, button: .middle));
        expect(editor.model.getValueInRange(editor.selection), '');
      });
    });

    test('goes on by words after a double click', () {
      _withMouse('one two three', (mouse, editor) {
        mouse
          ..click(mouse.at(1, 2))
          ..handler.onMouseDown(mouse.at(1, 2))
          ..handler.onMouseMove(mouse.at(1, 6));
        expect(editor.model.getValueInRange(editor.selection), 'one two');
      });
    });

    test('selects no word with a double click on an injected text', () {
      _withMouse('one two', (mouse, editor) {
        editor.model.changeDecorations((accessor) {
          accessor.addDecoration(
            const Range(1, 5, 1, 5),
            ModelDecorationOptions(
              description: 'test',
              after: const InjectedTextOptions(content: 'xxx'),
              showIfCollapsed: true,
            ),
          );
        });
        final place = mouse.at(1, 6);
        mouse
          ..click(place)
          ..click(place);
        expect(editor.selection, const Selection(1, 5, 1, 5));
        // Beside it a word is selected as always.
        final word = mouse.at(1, 10);
        mouse
          ..click(word)
          ..click(word);
        expect(editor.model.getValueInRange(editor.selection), 'two');
      });
    });

    test('leaves other buttons and the menu of macOS alone', () {
      _withMouse('one', (mouse, editor) {
        bool press(MouseInput input) {
          final result = mouse.handler.onMouseDown(input);
          expect(mouse.handler.isActive, result);
          mouse.handler.stop();
          return result;
        }

        expect(press(mouse.at(1, 3, button: .right)), isFalse);
        expect(press(mouse.at(1, 3, button: null)), isFalse);
        expect(press(mouse.at(1, 3, ctrlKey: true)), isTrue);
        editor.position = const Position(1, 1);
        operatingSystem = .macintosh;
        expect(press(mouse.at(1, 3, ctrlKey: true)), isFalse);
        expect(editor.selection, const Selection(1, 1, 1, 1));
        expect(press(mouse.at(1, 3, button: .middle)), isTrue);
      });
    });

    test('selects columns with the middle button', () {
      // Linux pastes with it.
      operatingSystem = .macintosh;
      _withMouse('one two\nthree', (mouse, editor) {
        mouse.handler
          ..onMouseDown(mouse.at(1, 2, button: .middle))
          ..onMouseMove(mouse.at(2, 4, button: .middle));
        expect(editor.selections, const [
          Selection(1, 2, 1, 4),
          Selection(2, 2, 2, 4),
        ]);
      });
    });

    test('puts the cursor where a finger taps, and selects a word', () {
      _withMouse('one two\nthree', (mouse, editor) {
        final handler = mouse.handler;
        expect(handler.onTap(mouse.at(1, 6), count: 1), isTrue);
        expect(editor.selection, const Selection(1, 6, 1, 6));
        // More taps select nothing else.
        for (final count in [2, 3, 4]) {
          handler.onTap(mouse.at(1, 6), count: count);
          expect(editor.selection, const Selection(1, 5, 1, 8));
        }
        expect(handler.isActive, isFalse);
        // On the numbers it selects the line, as the mouse does.
        final MouseInput(:y) = mouse.at(2, 1);
        final EditorLayoutInfo(:lineNumbersLeft) = mouse.layout;
        final number = MouseInput(x: lineNumbersLeft + 1.0, y: y);
        expect(handler.onTap(number, count: 1), isTrue);
        expect(editor.selection, const Selection(2, 1, 2, 6));
        expect(handler.isActive, isFalse);
      });
    });

    test('scrolls to the cursor that a finger has set', () {
      _withMouse('one two\nthree', (mouse, editor) {
        final reveals = _Reveals();
        editor.viewModel.addViewEventHandler(reveals);
        mouse.handler.onTap(mouse.at(1, 6), count: 1);
        expect(reveals.count, 1);
        editor.viewModel.removeViewEventHandler(reveals);
        reveals.dispose();
      });
    });

    test('leaves a finger beside the text to the mouse', () {
      _withMouse('one two\nthree', (mouse, editor) {
        final log = <String>[];
        final EditorMouseEvents(:onDown, :onUp, :onLeave) =
            mouse.handler.events;
        mouse.listeners
          ..add(onDown.listen((_) => log.add('down')))
          ..add(onUp.listen((_) => log.add('up')))
          ..add(onLeave.listen((_) => log.add('leave')));
        final MouseInput(:y) = mouse.at(2, 1);
        final EditorLayoutInfo(:lineNumbersLeft) = mouse.layout;
        final number = MouseInput(x: lineNumbersLeft + 1.0, y: y);
        mouse.handler.onTap(number, count: 1);
        expect(log, ['down', 'up', 'leave']);
        // The mouse is there and stays.
        log.clear();
        mouse.handler
          ..onMouseEnter()
          ..onTap(number, count: 1);
        expect(log, ['down', 'up']);
        // It does not disturb a selection by the mouse.
        mouse.now += 1000;
        mouse.handler
          ..onMouseDown(mouse.at(1, 1))
          ..onMouseMove(mouse.at(1, 4));
        expect(mouse.handler.onTap(number, count: 1), isFalse);
        expect(mouse.handler.isActive, isTrue);
        expect(editor.selection, const Selection(1, 1, 1, 4));
      });
    });

    test('puts the cursor beside room between two lines for a finger', () {
      _withMouse('one two\nthree', (mouse, editor) {
        editor.viewModel.changeWhitespace(
          (accessor) =>
              accessor.insertWhitespace(1, ordinal: 0, height: 60, minWidth: 0),
        );
        final MouseInput(:y) = mouse.at(2, 1);
        final place = MouseInput(x: mouse.at(1, 3).x, y: y);
        expect(mouse.handler.onTap(place, count: 1), isTrue);
        expect(editor.selection, const Selection(1, 8, 1, 8));
      });
    });

    test('ends when the button is not held any more', () {
      _withMouse('one two', (mouse, editor) {
        mouse.handler
          ..onMouseDown(mouse.at(1, 1))
          ..onMouseMove(mouse.at(1, 3, button: null));
        expect(mouse.handler.isActive, isFalse);
        expect(editor.selection, const Selection(1, 1, 1, 1));
      });
    });

    test('selects lines beside their numbers', () {
      MouseInput onNumber(_Mouse mouse, int line) => MouseInput(
        x: mouse.layout.lineNumbersLeft + 1.0,
        y: mouse.at(line, 1).y,
        button: .left,
      );
      _withMouse('one\ntwo\nthree', (mouse, editor) {
        expect(mouse.handler.onMouseDown(onNumber(mouse, 1)), isTrue);
        expect(editor.selection, const Selection(1, 1, 2, 1));
        mouse.handler.onMouseMove(mouse.at(2, 2));
        expect(editor.selection, const Selection(1, 1, 3, 1));
      });
      _withMouse(
        'one\ntwo',
        options: EditorOptions(selectOnLineNumbers: false),
        (mouse, editor) {
          expect(mouse.handler.onMouseDown(onNumber(mouse, 2)), isFalse);
          expect(editor.selection, const Selection(1, 1, 1, 1));
        },
      );
      // The rest of the margin belongs to others.
      _withMouse('one', options: EditorOptions(glyphMargin: true), (
        mouse,
        editor,
      ) {
        expect(
          mouse.handler.onMouseDown(
            const MouseInput(x: 1, y: 5, button: .left),
          ),
          isFalse,
        );
      });
    });
  });

  group('MouseHandler ends a drag', () {
    test('when the editor gets another height', () {
      _withMouse('one two', (mouse, editor) {
        final handler = mouse.handler..onMouseDown(mouse.at(1, 1));
        editor.configuration.environment = const EditorEnvironment(
          width: 500,
          height: 240,
        );
        expect(handler.isActive, isTrue);
        editor.configuration.environment = const EditorEnvironment(
          width: 500,
          height: 300,
        );
        expect(handler.isActive, isFalse);
      });
    });

    test('when another button is pressed, which begins one of its own', () {
      _withMouse(List.filled(100, 'one two').join('\n'), (mouse, editor) {
        mouse.handler
          ..onMouseDown(mouse.at(1, 1))
          ..onMouseMove(mouse.outside(below: 5));
        expect(mouse.frames, hasLength(1));
        mouse.handler.onMouseDown(mouse.at(1, 5));
        expect(mouse.frames, isEmpty);
        expect(editor.selection, const Selection(1, 5, 1, 5));
      });
    });

    test('when someone who hears of the selection does it', () {
      _withMouse(List.filled(100, 'one two').join('\n'), (mouse, editor) {
        mouse.handler
          ..onMouseDown(mouse.at(1, 1))
          ..onMouseMove(mouse.outside(below: 5));
        final ender = _Ender(mouse.handler);
        editor.viewModel.addViewEventHandler(ender);
        mouse.nextFrame();
        expect(mouse.handler.isActive, isFalse);
        expect(mouse.frames, isEmpty);
        editor.viewModel.removeViewEventHandler(ender);
        ender.dispose();
      });
    });
  });

  group('MouseHandler selects', () {
    /// Room of three lines behind the [line].
    void insertSpace(TestCodeEditor editor, int line) =>
        editor.viewModel.changeWhitespace(
          (accessor) => accessor.insertWhitespace(
            line,
            ordinal: 0,
            height: 3 * editor.configuration.options.get(.lineHeight).toInt(),
            minWidth: 0,
          ),
        );

    test('over the room between two lines, up to its other side', () {
      _withMouse('one two\nthree', (mouse, editor) {
        insertSpace(editor, 1);
        final handler = mouse.handler;
        // The second line is the fifth one now. A click between them does nothing.
        expect(handler.onMouseDown(mouse.at(3, 2)), isFalse);
        handler
          ..onMouseDown(mouse.at(1, 3))
          // Although the first line is nearer
          ..onMouseMove(mouse.at(2, 1));
        expect(editor.selection, const Selection(1, 3, 2, 1));
        handler.stop();
        mouse.now += 1000;
        handler
          ..onMouseDown(mouse.at(5, 3))
          ..onMouseMove(mouse.at(4, 1));
        expect(editor.selection, const Selection(2, 3, 1, 8));
      });
    });

    group('at a click on a zone', () {
      /// A zone of three lines behind the first of three lines, whose middle is the
      /// third line of the view.
      void withZone(
        void Function(_Mouse mouse, TestCodeEditor editor) callback, {
        required bool sendsClicksToText,
      }) => _withMouse('one\ntwo\nthree', (mouse, editor) {
        mouse.zones.changeZones(
          (change) => change.add(
            ViewZone(
              afterLineNumber: 1,
              height: const .lines(3),
              sendsClicksToText: sendsClicksToText,
            ),
          ),
        );
        callback(mouse, editor);
      });

      MouseInput at(
        _Mouse mouse,
        int line, {
        double? x,
        bool shiftKey = false,
      }) {
        final MouseInput(x: left, :y) = mouse.at(line, 2);
        return MouseInput(
          x: x ?? left,
          y: y,
          button: .left,
          shiftKey: shiftKey,
        );
      }

      test('nothing', () {
        withZone(sendsClicksToText: false, (mouse, editor) {
          editor.position = const Position(2, 2);
          expect(mouse.handler.onMouseDown(at(mouse, 3)), isFalse);
          expect(mouse.handler.onMouseDown(at(mouse, 3, x: 3)), isFalse);
          expect(mouse.handler.isActive, isFalse);
          expect(editor.position, const Position(2, 2));
        });
      });

      test('the text beside it, if the zone says so', () {
        withZone(sendsClicksToText: true, (mouse, editor) {
          for (final (x, start, expected) in const [
            (null, Position(1, 2), Position(2, 1)),
            (null, Position(3, 2), Position(1, 4)),
            // In the margin
            (3.0, Position(1, 2), Position(2, 1)),
            (3.0, Position(3, 2), Position(2, 1)),
          ]) {
            editor.position = start;
            mouse.now += 1000;
            expect(mouse.handler.onMouseDown(at(mouse, 3, x: x)), isTrue);
            expect(editor.selection, Selection.fromPositions(expected));
            expect(mouse.handler.isActive, isTrue);
            mouse.handler.stop();
          }
        });
      });

      test('and from there on by a drag, or up to it with Shift', () {
        withZone(sendsClicksToText: true, (mouse, editor) {
          editor.position = const Position(1, 2);
          mouse.handler
            ..onMouseDown(at(mouse, 3))
            ..onMouseMove(at(mouse, 6))
            ..stop();
          expect(editor.selection, const Selection(2, 1, 3, 2));
          mouse.now += 1000;
          mouse.handler.onMouseDown(at(mouse, 3, shiftKey: true));
          expect(editor.selection, const Selection(2, 1, 1, 4));
        });
      });
    });

    test('up to the room between two lines at the edge', () {
      final text = List.filled(100, 'one two').join('\n');
      _withMouse(text, (mouse, editor) {
        final lineHeight = editor.configuration.options.get(.lineHeight);
        insertSpace(editor, 10);
        editor.viewModel.viewLayout.setScrollPosition(
          .immediate,
          scrollTop: 11.0 * lineHeight,
        );
        OutsideTarget find(double y, Position start) =>
            mouse.targets.findOutside(100, y, start)!;

        final above = find(-1, const Position(20, 1));
        expect(above.side, EditorSide.above);
        expect(above.distance, 1);
        expect(above.position, const Position(10, 8));
        // The selection begins above it.
        expect(find(-1, const Position(1, 1)).position, const Position(11, 1));
        expect(find(-1, const Position(10, 1)).position, const Position(11, 1));
        // The same at the lower edge
        editor.viewModel.viewLayout.setScrollPosition(
          .immediate,
          scrollTop: 11.0 * lineHeight - mouse.layout.height,
        );
        final height = mouse.layout.height.toDouble();
        expect(
          find(height + 1, const Position(1, 1)).position,
          const Position(11, 1),
        );
        expect(
          find(height + 1, const Position(50, 1)).position,
          const Position(10, 8),
        );
      });
    });

    test('to the side where a line from right to left ends', () {
      _withMouse('אבג דהו\none two', (mouse, editor) {
        editor.model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 1),
            options: ModelDecorationOptions(
              description: 'test',
              textDirection: .rtl,
            ),
          ),
        ]);
        Selection drag(MouseInput Function(double) to, int line) {
          mouse.now += 1000;
          mouse.handler.onMouseDown(mouse.at(line, 3));
          final MouseInput(:x) = to(5);
          mouse.handler.onMouseMove(
            MouseInput(x: x, y: mouse.at(line, 1).y, button: .left),
          );
          final place = mouse.targets.findOutside(
            x,
            mouse.at(line, 1).y,
            editor.selection.selectionStart,
          );
          mouse.nextFrame();
          mouse.handler.stop();
          // The scrolling goes to the same place.
          expect(place!.position, editor.selection.position);
          return editor.selection;
        }

        MouseInput toLeft(double away) => mouse.outside(left: away);
        MouseInput toRight(double away) => mouse.outside(right: away);
        expect(drag(toLeft, 1), const Selection(1, 3, 1, 8));
        expect(drag(toRight, 1), const Selection(1, 3, 1, 1));
        expect(drag(toLeft, 2), const Selection(2, 3, 2, 1));
        expect(drag(toRight, 2), const Selection(2, 3, 2, 8));
      });
    });
  });

  group('MouseHandler tells', () {
    tearDown(() => operatingSystem = .linux);

    /// What is told from now on, with where the mouse is in the text.
    List<String> listen(_Mouse mouse) {
      final log = <String>[];
      final EditorMouseEvents(
        :onDown,
        :onUp,
        :onMove,
        :onContextMenu,
        :onLeave,
      ) = mouse.handler.events;
      void add(String name, EditorMouseEvent event) =>
          log.add('$name ${event.target.position}');
      mouse.listeners
        ..add(onDown.listen((event) => add('down', event)))
        ..add(onUp.listen((event) => add('up', event)))
        ..add(onMove.listen((event) => add('move', event)))
        ..add(onContextMenu.listen((event) => add('menu', event)))
        ..add(onLeave.listen((_) => log.add('leave')));
      return log;
    }

    test('places of the text, not of the wrapped lines', () {
      _withMouse(
        options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 5),
        'one two\nthree',
        (mouse, editor) {
          final log = listen(mouse);
          mouse.handler
            ..onMouseEnter()
            ..onMouseMove(mouse.at(2, 2, button: null))
            ..onMouseDown(mouse.at(3, 2))
            ..onMouseUp(mouse.at(3, 3));
          expect(log, ['move (1,6)', 'down (2,2)', 'up (2,3)']);
        },
      );
    });

    test('that the mouse has left when the system takes it away', () {
      _withMouse('one two', (mouse, editor) {
        final log = listen(mouse);
        mouse.handler
          ..onMouseDown(mouse.at(1, 2))
          ..onMouseLeave(mouse.outside(above: 5));
        expect(log, ['down (1,2)']);
        mouse.handler.onMouseCancel(mouse.outside(above: 5));
        expect(log, ['down (1,2)', 'leave']);
        expect(mouse.handler.isActive, isFalse);
      });
    });

    test('nothing of a button that was not pressed on the editor', () {
      _withMouse('one two', (mouse, editor) {
        final log = listen(mouse);
        mouse.handler.onMouseUp(mouse.at(1, 2));
        expect(log, isEmpty);
      });
    });

    test('the press after the selection has changed', () {
      _withMouse('one two', (mouse, editor) {
        Selection? selection;
        mouse.listeners.add(
          mouse.handler.events.onDown.listen(
            (_) => selection = editor.selection,
          ),
        );
        mouse.click(mouse.at(1, 4));
        expect(selection, const Selection(1, 4, 1, 4));
      });
    });

    test('no moves while it selects, and that it left at the end', () {
      _withMouse('one two', (mouse, editor) {
        final log = listen(mouse);
        mouse.handler
          ..onMouseDown(mouse.at(1, 1))
          ..onMouseMove(mouse.at(1, 3))
          ..onMouseLeave(mouse.outside(right: 50))
          ..onMouseMove(mouse.outside(right: 50));
        expect(log, ['down (1,1)']);
        mouse.handler.onMouseUp(mouse.outside(right: 50));
        expect(log.skip(1), ['up (1,8)', 'leave']);
      });
    });

    test('once that it left, and nothing outside', () {
      _withMouse('one two', (mouse, editor) {
        final log = listen(mouse);
        final outside = mouse.outside(below: 5);
        mouse.handler
          ..onMouseLeave(outside)
          ..onMouseEnter()
          ..onMouseMove(mouse.at(1, 1, button: .right))
          ..onMouseLeave(outside)
          ..onMouseMove(outside)
          ..onMouseLeave(outside)
          // With a button that selects nothing it does not belong to the editor.
          ..onMouseUp(outside);
        expect(log, ['move (1,1)', 'leave']);
      });
    });

    test('that it left after something else has ended the drag', () {
      _withMouse('one two', (mouse, editor) {
        final log = listen(mouse);
        final outside = mouse.outside(below: 5);
        mouse.handler
          ..onMouseDown(mouse.at(1, 1))
          ..onMouseLeave(outside)
          ..stop();
        expect(log, ['down (1,1)']);
        mouse.handler
          ..onMouseMove(outside)
          ..onMouseMove(outside);
        expect(log.skip(1), ['leave']);
        // It came back during a drag.
        log.clear();
        mouse.handler
          ..onMouseDown(mouse.at(1, 1))
          ..onMouseLeave(outside)
          ..onMouseEnter()
          ..onMouseUp(mouse.at(1, 1));
        expect(log, ['down (1,1)', 'up (1,1)']);
      });
    });

    test('nothing after its end', () {
      _withMouse('one', (mouse, editor) {
        final log = listen(mouse);
        MouseTarget find() => mouse.targets.find(100, 5);
        final input = mouse.at(1, 1);
        mouse.handler.events
          ..dispose()
          ..tellDown(input, find)
          ..tellUp(input, find)
          ..tellMove(input, find)
          ..tellContextMenu(input, find)
          ..tellLeave(input);
        expect(log, isEmpty);
      });
    });

    test('after the end of the view with the events of the editor', () {
      final ofEditor = EditorMouseEvents();
      addTearDown(ofEditor.dispose);
      for (final given in [null, ofEditor]) {
        _withMouse('one', eventsOfEditor: given, (mouse, editor) {
          final log = listen(mouse);
          mouse.handler.dispose();
          mouse.handler.events.tellLeave(mouse.at(1, 1));
          expect(log, given == null ? isEmpty : ['leave']);
        });
      }
    });

    test('when a menu opens, as each system does it', () {
      List<String> press(OperatingSystem system, {bool withControl = false}) {
        final log = <String>[];
        _withMouse('one', (mouse, editor) {
          operatingSystem = system;
          final input = mouse.at(
            1,
            2,
            button: withControl ? .left : .right,
            ctrlKey: withControl,
          );
          final told = listen(mouse);
          mouse.handler
            ..onMouseDown(input)
            ..onMouseUp(input);
          log.addAll(told.map((it) => it.split(' ').first));
        });
        return log;
      }

      expect(press(.macintosh), ['down', 'menu', 'up']);
      expect(press(.linux), ['down', 'menu', 'up']);
      expect(press(.windows), ['down', 'up', 'menu']);
      expect(press(.macintosh, withControl: true), ['down', 'menu', 'up']);
      expect(press(.windows, withControl: true), ['down', 'up']);
    });

    test('no menu when the button is let go outside', () {
      _withMouse('one', (mouse, editor) {
        operatingSystem = .windows;
        final log = listen(mouse);
        mouse.handler
          ..onMouseDown(mouse.at(1, 2, button: .right))
          ..onMouseLeave(mouse.outside(above: 5))
          ..onMouseUp(const MouseInput(x: 30, y: -5, button: .right));
        expect(log, ['down (1,2)', 'leave']);
      });
    });

    test('and looks for nothing when nobody listens', () {
      _withMouse('one', (mouse, editor) {
        mouse.handler
          ..onMouseEnter()
          ..onMouseMove(mouse.at(1, 2, button: null));
        expect(mouse.searchCount, 0);
        mouse.listeners.add(mouse.handler.events.onMove.listen((_) {}));
        mouse.handler.onMouseMove(mouse.at(1, 2, button: null));
        expect(mouse.searchCount, 1);
      });
    });
  });

  group('MouseHandler scrolls', () {
    final text = List.filled(400, 'x' * 300).join('\n');

    double top(TestCodeEditor editor) =>
        editor.viewModel.viewLayout.currentScrollTop.toDouble();
    double left(TestCodeEditor editor) =>
        editor.viewModel.viewLayout.currentScrollLeft.toDouble();

    void press(_Mouse mouse, TestCodeEditor editor) {
      editor.viewModel.viewLayout
        ..maxLineWidth = 3000
        ..setScrollPosition(.immediate, scrollTop: 2000, scrollLeft: 1000);
      mouse.handler.onMouseDown(mouse.at(2, 5));
    }

    test('past each edge, and selects', () {
      _withMouse(text, (mouse, editor) {
        for (final (input, down, right) in [
          (mouse.outside(above: 5), -1, 0),
          (mouse.outside(below: 5), 1, 0),
          (mouse.outside(left: 5), 0, -1),
          (mouse.outside(right: 5), 0, 1),
        ]) {
          press(mouse, editor);
          final start = editor.selection;
          mouse.handler.onMouseMove(input);
          // Not before the next picture.
          expect((top(editor), left(editor)), (2000, 1000));
          mouse
            ..nextFrame()
            ..nextFrame();
          expect((top(editor) - 2000).sign, down);
          expect((left(editor) - 1000).sign, right);
          final selection = editor.selection;
          expect(selection.selectionStart, start.selectionStart);
          expect(selection.isEmpty, isFalse);
          final Selection(:positionLineNumber, :positionColumn) = selection;
          final lines = editor.viewModel.viewLayout.getLinesViewportData();
          if (down != 0) {
            expect(
              positionLineNumber,
              down < 0 ? lines.startLineNumber : lines.endLineNumber,
            );
          } else {
            expect(positionColumn, right < 0 ? 1 : 301);
          }
          mouse.handler.stop();
          expect(mouse.frames, isEmpty);
        }
      });
    });

    test('by time, and faster when the mouse is further away', () {
      _withMouse(text, (mouse, editor) {
        final lineHeight = editor.configuration.options.get(.lineHeight);
        final shown = mouse.layout.height / lineHeight;
        double scrollFor(double lines, int milliseconds, int frames) {
          press(mouse, editor);
          mouse.handler.onMouseMove(mouse.outside(below: lines * lineHeight));
          for (var i = 0; i < frames; i++) {
            mouse.nextFrame(milliseconds);
          }
          mouse.handler.stop();
          return (top(editor) - 2000) / lineHeight;
        }

        double max(double a, double b) => a > b ? a : b;
        for (final (away, speed) in [
          (1.0, max(30, shown * 2)),
          (2.0, max(60, shown * 4)),
          (4.0, max(200, shown * 11)),
        ]) {
          expect(scrollFor(away, 1000, 1), closeTo(speed, 0.1));
          final expected = speed / 10;
          // As far with ten pictures, each up to a whole pixel.
          expect(
            scrollFor(away, 10, 10),
            closeTo(expected, 0.1 + 10 / lineHeight),
          );
        }
      });
    });

    test('faster in a high view, and to the side half as fast', () {
      _withMouse(text, (mouse, editor) {
        editor.configuration.environment = const EditorEnvironment(
          width: 1800,
          height: 1200,
        );
        final lineHeight = editor.configuration.options.get(.lineHeight);
        final lines = mouse.layout.height / lineHeight;
        press(mouse, editor);
        mouse.handler.onMouseMove(mouse.outside(below: 4.0 * lineHeight));
        mouse.nextFrame(100);
        expect(top(editor) - 2000, closeTo(lines * 1.1 * lineHeight, 1));
        // The cursor is under the mouse, and the text has not moved to the side.
        expect(left(editor), 1000);
        expect(editor.selection.positionColumn, inInclusiveRange(103, 105));

        final width = editor.configuration.options
            .get(.fontInfo)
            .typicalFullwidthCharacterWidth;
        final characters = mouse.layout.contentWidth / width;
        for (final (away, factor) in [(1.0, 2), (2.0, 4), (4.0, 11)]) {
          mouse.now += 1000;
          press(mouse, editor);
          mouse.handler.onMouseMove(mouse.outside(left: away * width));
          mouse.nextFrame(20);
          // No further, although the cursor is at the start of the line.
          final expected = characters * factor * width / 2 / 50;
          expect(1000 - left(editor), closeTo(expected, 1));
          expect(editor.selection.positionColumn, 1);
        }
      });
    });

    test('and does not ask the view to show the cursor', () {
      _withMouse(text, (mouse, editor) {
        final reveals = _Reveals();
        editor.viewModel.addViewEventHandler(reveals);
        press(mouse, editor);
        mouse.handler.onMouseMove(mouse.at(3, 5));
        expect(reveals.count, 2);
        mouse.handler.onMouseMove(mouse.outside(left: 5));
        mouse
          ..nextFrame()
          ..nextFrame();
        expect(editor.selection.positionColumn, 1);
        expect(reveals.count, 2);
        editor.viewModel.removeViewEventHandler(reveals);
        reveals.dispose();
      });
    });

    test('in one direction only, also when more text comes into view', () {
      _withMouse(text, (mouse, editor) {
        press(mouse, editor);
        final layout = editor.viewModel.viewLayout
          ..setScrollPosition(.immediate, scrollLeft: 100000);
        final before = left(editor);
        mouse.handler.onMouseMove(mouse.outside(below: 5));
        mouse.nextFrame();
        // A longer line has been measured.
        layout.maxLineWidth = 5000;
        expect(left(editor), before);
      });
    });

    test('to the end of the line when the mouse is beside the editor too', () {
      final options = EditorOptions(
        // It would cover the last line.
        scrollbar: const EditorScrollbarOptions(horizontalScrollbarSize: 0),
      );
      _withMouse(options: options, text, (mouse, editor) {
        final EditorLayoutInfo(:contentLeft, :width, :height) = mouse.layout;
        for (final (x, isBeside) in [
          (-1.0, true),
          (0.0, false),
          (contentLeft + 100.0, false),
          (width + 0.0, true),
        ]) {
          mouse.now += 1000;
          press(mouse, editor);
          mouse.handler.onMouseMove(
            MouseInput(x: x, y: height + 5.0, button: .left),
          );
          mouse.nextFrame();
          expect(editor.selection.positionColumn == 301, isBeside);
          mouse.handler.stop();
        }
      });
    });

    test('to the place above the mouse, also when a line ends there', () {
      final options = EditorOptions(
        scrollbar: const EditorScrollbarOptions(horizontalScrollbarSize: 0),
      );
      _withMouse(options: options, text, (mouse, editor) {
        final lineHeight = editor.configuration.options.get(.lineHeight);
        var count = 0;
        for (var time = 1; time <= 100; time++) {
          mouse.now += 1000;
          press(mouse, editor);
          mouse.handler.onMouseMove(mouse.outside(below: 5));
          mouse.nextFrame(time);
          if ((top(editor) + mouse.layout.height) % lineHeight == 0) {
            count++;
            expect(editor.selection.positionColumn, isNot(301));
          }
        }
        expect(count, greaterThan(0));
      });
    });

    test('as far when the mouse moves between two pictures', () {
      _withMouse(text, (mouse, editor) {
        double scroll({required bool moves}) {
          mouse.now += 1000;
          press(mouse, editor);
          mouse.handler.onMouseMove(mouse.outside(below: 5));
          mouse
            ..nextFrame()
            ..now += 60;
          if (moves) {
            mouse.handler.onMouseMove(mouse.outside(below: 5));
          }
          mouse.nextFrame(40);
          return top(editor);
        }

        expect(scroll(moves: true), scroll(moves: false));
      });
    });

    test('to the last pixel, and then without a frame', () {
      _withMouse(text, (mouse, editor) {
        void scrollFrom(MouseInput place, {double? x, double? y}) {
          mouse.now += 1000;
          press(mouse, editor);
          editor.viewModel.viewLayout.setScrollPosition(
            .immediate,
            scrollLeft: x,
            scrollTop: y,
          );
          mouse.handler.onMouseMove(place);
          mouse.frameCount = 0;
          while (mouse.frames.isNotEmpty) {
            expect(mouse.frameCount, lessThan(100));
            mouse.nextFrame();
          }
        }

        press(mouse, editor);
        final end = editor.viewModel.viewLayout.validateScrollPosition(
          scrollLeft: 100000,
          scrollTop: 100000,
        );
        for (var rest = 0.0; rest < 60; rest++) {
          scrollFrom(mouse.outside(above: 5), y: rest);
          expect(top(editor), 0);
          scrollFrom(mouse.outside(left: 5), x: rest);
          expect(left(editor), 0);
          scrollFrom(mouse.outside(below: 5), y: end.scrollTop - rest);
          expect(top(editor), end.scrollTop);
          scrollFrom(mouse.outside(right: 5), x: end.scrollLeft - rest);
          expect(left(editor), end.scrollLeft);
        }
      });
    });

    test('to the end of the last line', () {
      _withMouse(options: EditorOptions(scrollBeyondLastLine: false), text, (
        mouse,
        editor,
      ) {
        press(mouse, editor);
        mouse.handler.onMouseMove(mouse.outside(below: 5));
        while (mouse.frames.isNotEmpty) {
          expect(mouse.frameCount, lessThan(100));
          mouse.nextFrame(1000);
        }
        expect(editor.selection.endLineNumber, 400);
        expect(editor.selection.endColumn, 301);
      });
    });

    test('without a frame when there is nothing left to scroll', () {
      _withMouse('one\ntwo', (mouse, editor) {
        mouse.handler
          ..onMouseDown(mouse.at(1, 2))
          ..onMouseMove(mouse.outside(above: 5));
        mouse
          ..nextFrame()
          ..nextFrame()
          ..nextFrame();
        expect(editor.selection, const Selection(1, 2, 1, 1));
        expect(mouse.frames, isEmpty);
        expect(mouse.frameCount, lessThanOrEqualTo(2));

        // It goes on when the mouse moves, or when there is more text.
        mouse.handler.onMouseMove(mouse.outside(below: 5));
        for (var i = 0; i < 3; i++) {
          mouse.nextFrame();
        }
        expect(editor.selection, const Selection(1, 2, 2, 4));
        expect(mouse.frames, isEmpty);
        mouse.now += 60000;
        editor.model.applyEdits([
          SingleEditOperation(
            range: const Range(2, 4, 2, 4),
            text: '\nmore' * 300,
          ),
        ]);
        expect(mouse.frames, hasLength(1));
        mouse.nextFrame();
        // Not by the time that has passed since.
        expect(top(editor), inExclusiveRange(0, 100));
        mouse.nextFrame();
        expect(top(editor), inExclusiveRange(1, 200));
      });
    });

    test('never past the end of the text, also when that grows later', () {
      for (final isDown in [false, true]) {
        _withMouse('one\ntwo', (mouse, editor) {
          mouse.handler
            ..onMouseDown(mouse.at(1, 2))
            ..onMouseMove(
              isDown ? mouse.outside(below: 5) : mouse.outside(right: 5),
            );
          for (var i = 0; i < 20; i++) {
            mouse.nextFrame();
          }
          mouse.handler.stop();
          final before = (top(editor), left(editor));
          editor.viewModel.viewLayout.maxLineWidth = 5000;
          editor.model.applyEdits([
            SingleEditOperation(
              range: const Range(2, 4, 2, 4),
              text: '\nmore' * 300,
            ),
          ]);
          expect((top(editor), left(editor)), before);
        });
      }
    });

    test('as long as the selection changes, also when nothing scrolls', () {
      _withMouse('one\ntwo\nthree\nfour\nfive', (mouse, editor) {
        editor.selections = const [
          Selection(1, 2, 3, 1),
          Selection(5, 2, 5, 2),
        ];
        MouseInput onNumbers(double y) => MouseInput(
          x: mouse.layout.lineNumbersLeft + 1,
          y: y,
          button: .left,
          altKey: true,
        );
        mouse.handler
          ..onMouseDown(onNumbers(mouse.at(3, 1).y))
          ..onMouseMove(onNumbers(-5));
        final selections = <Selection>[];
        while (mouse.frames.isNotEmpty) {
          mouse.nextFrame();
          selections.add(editor.selection);
        }
        // The second picture begins with what the first has selected.
        expect(selections, const [
          Selection(1, 1, 3, 1),
          Selection(1, 1, 2, 1),
          Selection(1, 1, 2, 1),
        ]);
      });
    });

    test('no more when the mouse is back, and to another side', () {
      _withMouse(text, (mouse, editor) {
        press(mouse, editor);
        mouse.handler
          ..onMouseMove(mouse.outside(below: 5))
          ..onMouseMove(mouse.at(3, 5));
        expect(mouse.frames, isEmpty);
        mouse.handler
          ..onMouseMove(mouse.outside(below: 5))
          ..onMouseMove(mouse.outside(right: 5));
        expect(mouse.frames, hasLength(1));
        mouse
          ..nextFrame()
          ..nextFrame();
        expect(top(editor), 2000);
        expect(left(editor), greaterThan(1000));
      });
    });

    test('no more after the end of the view', () {
      _withMouse(text, (mouse, editor) {
        press(mouse, editor);
        mouse.handler.onMouseMove(mouse.outside(below: 5));
        expect(mouse.frames, hasLength(1));
        // [_withMouse] ends it and looks that nothing is left.
      });
    });
  });
}
