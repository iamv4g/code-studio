@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/char_width_reader.dart';
import 'package:fonaco/src/editor/browser/view/rendering_context.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import '../../../../../../donaco/test/base/test/common/utils.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kLineHeight = 24.0;

/// The line at [index] of what the view shows.
Rect _row(int index) =>
    Rect.fromLTWH(0, index * _kLineHeight, 400, _kLineHeight);

String _numbered(int count, [String Function(int line)? text]) =>
    [for (var i = 1; i <= count; i++) text?.call(i) ?? 'line $i'].join('\n');

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  tearDown(() => editor.dispose());

  int? leftOf(int line, int column) =>
      editor.lines.visibleRangeForPosition(Position(line, column))?.left;

  void replace(Range range, String text) =>
      editor.model.applyEdits([SingleEditOperation(range: range, text: text)]);

  group('ViewLines', () {
    test('draws the lines in view, each at its place', () async {
      editor = TestEditor('a\n\n  b', hasOnlyLines: true);
      final picture = await editor.draw();
      expect(picture.inkIn(_row(0))!.right, lessThanOrEqualTo(12));
      expect(picture.inkIn(_row(1)), isNull);
      final b = picture.inkIn(_row(2))!;
      expect(b.left, greaterThanOrEqualTo(24));
      expect(b.right, lessThanOrEqualTo(36));
      expect(picture.inkIn(_row(3)), isNull);
    });

    test('draws what the view has scrolled to', () async {
      editor = TestEditor(
        _numbered(100, (i) => i == 51 ? 'x' * 60 : ''),
        hasOnlyLines: true,
      );
      editor.layout.setScrollPosition(.immediate, scrollTop: 50 * _kLineHeight);
      var picture = await editor.draw();
      expect(picture.inkIn(_row(0))!.left, lessThan(3));
      expect(picture.inkIn(_row(1)), isNull);

      // Now its width is known, so that it can scroll sideways to its end.
      editor.layout.setScrollPosition(.immediate, scrollLeft: 9999);
      picture = await editor.draw();
      final left = editor.layout.currentScrollLeft;
      expect(left, greaterThan(300));
      final end = 60 * 12 - left;
      expect(picture.inkIn(_row(0))!.right, inInclusiveRange(end - 3, end));
    });

    test('follows the changes of the text', () {
      editor = TestEditor(_numbered(5), hasOnlyLines: true);
      editor.prepare();
      expect(editor.lines.getLineWidth(2), closeTo(6 * 12, 0.01));

      replace(const Range(2, 1, 2, 1), 'more ');
      editor.prepare();
      expect(editor.lines.getLineWidth(2), closeTo(11 * 12, 0.01));

      replace(const Range(1, 1, 1, 1), '\n');
      editor.prepare();
      expect(editor.lines.getLineWidth(1), 0);
      expect(editor.lines.getLineWidth(3), closeTo(11 * 12, 0.01));

      replace(const Range(1, 1, 3, 1), '');
      editor.prepare();
      expect(editor.lines.getLineWidth(1), closeTo(11 * 12, 0.01));
      expect(editor.lines.getLineWidth(5), isNull);

      editor.model.setValue('x');
      editor.prepare();
      expect(editor.lines.getLineWidth(1), closeTo(12, 0.01));
      expect(editor.lines.getLineWidth(2), isNull);
    });

    test('reads only the lines that can look different', () {
      editor = TestEditor(_numbered(30), hasOnlyLines: true);
      editor.prepare();
      int read(void Function() change) {
        final before = editor.lines.readLineCount;
        change();
        editor.prepare();
        return editor.lines.readLineCount - before;
      }

      final ViewportData(:startLineNumber, :endLineNumber) = editor.viewport;
      expect(startLineNumber, 1);
      expect(editor.lines.readLineCount, endLineNumber);
      expect(read(() => replace(const Range(2, 1, 2, 1), 'x')), 1);
      expect(read(() => replace(const Range(2, 1, 2, 2), '')), 1);
      expect(read(() => replace(const Range(2, 1, 3, 1), 'x')), 2);

      List<String> decorate(List<String> old, List<ModelDeltaDecoration> own) =>
          editor.model.deltaDecorations(old, own);
      ModelDeltaDecoration bold(Range range) => ModelDeltaDecoration(
        range: range,
        options: ModelDecorationOptions(
          description: 'test',
          inlineClassName: 'mtkb',
        ),
      );
      var ids = <String>[];
      expect(
        read(() => ids = decorate(ids, [bold(const Range(2, 1, 4, 3))])),
        3,
      );
      // The other lines of the decoration keep their part of it.
      expect(read(() => replace(const Range(3, 1, 3, 1), 'x')), 1);
      // It is compared as a whole when it is another one.
      expect(
        read(() => ids = decorate(ids, [bold(const Range(2, 1, 4, 2))])),
        3,
      );
      expect(read(() => decorate(ids, [])), 3);
      // One that cannot be seen in the text
      expect(
        read(
          () => decorate([], [
            ModelDeltaDecoration(
              range: const Range(1, 1, 5, 1),
              options: ModelDecorationOptions(
                description: 'test',
                className: 'line',
              ),
            ),
          ]),
        ),
        0,
      );
    });

    group('sees that a decoration', () {
      PartStyle? styleOf(String className) => switch (className) {
        'red' => const PartStyle(color: Color(0xFFFF0000)),
        'green' => const PartStyle(color: Color(0xFF00FF00)),
        'bold' => const PartStyle(isBold: true),
        'room' => const PartStyle(emptyWidth: 30),
        _ => null,
      };

      ModelDeltaDecoration decoration(
        Range range,
        String className, {
        bool isBefore = false,
      }) => ModelDeltaDecoration(
        range: range,
        options: ModelDecorationOptions(
          description: 'test',
          inlineClassName: isBefore ? null : className,
          beforeContentClassName: isBefore ? className : null,
        ),
      );

      void create([EditorOptions? options]) => editor = TestEditor(
        _numbered(30),
        options: options,
        hasOnlyLines: true,
        styleOfDecoration: styleOf,
      );

      /// Draws the lines, and once more with all of them made anew.
      Future<TestPicture> draw(String reason) async {
        final picture = await editor.draw();
        editor.lines.onFontsChanged();
        expect(picture.isSameAs(await editor.draw()), true, reason: reason);
        return picture;
      }

      Future<void> check(
        List<ModelDeltaDecoration> before,
        List<ModelDeltaDecoration> after,
      ) async {
        create();
        final ids = editor.model.deltaDecorations([], before);
        final picture = await draw('before');
        editor.model.deltaDecorations(ids, after);
        expect(picture.isSameAs(await draw('after')), false);
      }

      const range = Range(2, 1, 2, 5), behind = Range(2, 5, 2, 7);

      test('has another look at the same place', () async {
        await check([decoration(range, 'red')], [decoration(range, 'green')]);
        await check([decoration(range, 'red')], [decoration(range, 'bold')]);
      });

      test('has changed places with another one', () async {
        await check(
          [decoration(range, 'red'), decoration(behind, 'green')],
          [decoration(range, 'green'), decoration(behind, 'red')],
        );
      });

      test('makes room, or no more', () async {
        final room = [decoration(range, 'room', isBefore: true)];
        await check(room, []);
        editor.dispose();
        await check([], room);
      });

      test('changes the direction of the text, or its font', () {
        create();
        var ids = <String>[];
        for (final options in [
          ModelDecorationOptions(description: 'test', textDirection: .rtl),
          ModelDecorationOptions(
            description: 'test',
            inlineClassName: 'bold',
            affectsFont: true,
          ),
          // The same class with a font that is that of the editor
          ModelDecorationOptions(description: 'test', inlineClassName: 'bold'),
        ]) {
          editor.prepare();
          final read = editor.lines.readLineCount;
          ids = editor.model.deltaDecorations(ids, [
            ModelDeltaDecoration(range: range, options: options),
          ]);
          editor.prepare();
          expect(editor.lines.readLineCount - read, 1);
        }
      });

      test('that made the line fail has gone', () async {
        editor = TestEditor(
          _numbered(30),
          hasOnlyLines: true,
          styleOfDecoration: (className) => throw className,
        );
        final before = await editor.draw();
        final ids = editor.model.deltaDecorations([], [
          decoration(range, 'fails'),
        ]);
        final errors = expectReportedErrors();
        expect(before.isSameAs(await editor.draw()), false);
        expect(errors, ['fails']);
        editor.model.deltaDecorations(ids, []);
        expect(before.isSameAs(await editor.draw()), true);
      });

      test('is in a line that has another number', () async {
        create();
        editor.model.deltaDecorations([], [decoration(range, 'red')]);
        await draw('before');
        final read = editor.lines.readLineCount;
        replace(const Range(1, 1, 1, 1), '\n');
        editor.prepare();
        // The first line, the new one, and that of the decoration
        expect(editor.lines.readLineCount - read, 3);
        await draw('below');
        replace(const Range(1, 1, 2, 1), '');
        await draw('back');
      });

      test('is at the same place while the lines have moved', () async {
        create();
        final everywhere = [decoration(const Range(2, 5, 4, 3), 'red')];
        final ids = editor.model.deltaDecorations([], everywhere);
        await draw('before');
        replace(const Range(1, 1, 1, 1), 'new\n');
        editor.model.deltaDecorations(ids, everywhere);
        await draw('after');
      });

      test('has the same class in another way', () async {
        create();
        ModelDecorationOptions options({required bool affectsLetterSpacing}) =>
            ModelDecorationOptions(
              description: 'test',
              inlineClassName: 'red',
              inlineClassNameAffectsLetterSpacing: affectsLetterSpacing,
            );
        final ids = editor.model.deltaDecorations([], [
          ModelDeltaDecoration(
            range: range,
            options: options(affectsLetterSpacing: false),
          ),
        ]);
        editor.prepare();
        final read = editor.lines.readLineCount;
        editor.model.deltaDecorations(ids, [
          ModelDeltaDecoration(
            range: range,
            options: options(affectsLetterSpacing: true),
          ),
        ]);
        editor.prepare();
        expect(editor.lines.readLineCount - read, 1);
      });

      Future<void> changeAtRandom({required bool isWhitespaceShown}) async {
        create(
          isWhitespaceShown
              ? EditorOptions(
                  renderWhitespace: .selection,
                  experimentalWhitespaceRendering: .off,
                )
              : null,
        );
        final random = math.Random(1);
        int next(int count) => random.nextInt(count);
        Position place() {
          final line = 1 + next(12).clamp(0, editor.model.lineCount - 1);
          return Position(line, 1 + next(editor.model.getLineMaxColumn(line)));
        }

        Range somewhere() => Range.fromPositions(place(), place());
        final fixed = [
          decoration(const Range(3, 2, 5, 2), 'green'),
          decoration(const Range(8, 1, 8, 3), 'room', isBefore: true),
        ];
        var fixedIds = <String>[];
        var ids = <String>[];
        for (var i = 0; i < 150; i++) {
          for (var j = next(3); j >= 0; j--) {
            switch (next(5)) {
              case 4:
                // Lines move away from the decorations at fixed places.
                replace(const Range(1, 1, 1, 1), '\n');
              case 0:
                replace(somewhere(), ['', 'x', '\n', 'é\nb'][next(4)]);
              case 1:
                final at = place();
                replace(Range.fromPositions(at, at), 'ab');
              case _:
                ids = editor.model.deltaDecorations(ids, [
                  for (var n = next(4); n > 0; n--)
                    decoration(
                      somewhere(),
                      ['red', 'green', 'bold', 'room'][next(4)],
                      isBefore: next(3) == 0,
                    ),
                ]);
            }
          }
          if (next(2) == 0) {
            fixedIds = editor.model.deltaDecorations(fixedIds, fixed);
          }
          if (isWhitespaceShown && next(3) == 0) {
            editor.viewModel.setSelections('api', [
              Selection.fromPositions(place(), place()),
            ]);
          }
          await draw('step $i');
          if (editor.model.lineCount < 15) {
            replace(const Range(1, 1, 1, 1), 'more\n' * 10);
          }
        }
      }

      test('has changed in any other way', () async {
        await changeAtRandom(isWhitespaceShown: false);
      });

      test(
        'has changed in a line whose selected white space is shown',
        () async {
          await changeAtRandom(isWhitespaceShown: true);
        },
      );
    });

    test('sees another tab size also in a large text', () {
      editor = TestEditor('\ta\n' * 300001, hasOnlyLines: true);
      editor.prepare();
      expect(editor.lines.getLineWidth(1), 5 * 12);
      editor.model.updateOptions(tabSize: 7);
      // Whatever draws the next picture
      replace(const Range(2, 3, 2, 3), 'b');
      editor.prepare();
      expect(
        [
          for (final line in [1, 2, 3]) editor.lines.getLineWidth(line),
        ],
        [8 * 12, 9 * 12, 8 * 12],
      );
    });

    test('sees that the first text from right to left was typed', () {
      editor = TestEditor(_numbered(5), hasOnlyLines: true);
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 1, 2, 2),
          options: ModelDecorationOptions(
            description: 'test',
            after: const InjectedTextOptions(content: 'אב'),
          ),
        ),
      ]);
      editor.prepare();
      var read = editor.lines.readLineCount;
      replace(const Range(5, 1, 5, 1), 'ש');
      editor.prepare();
      expect(editor.lines.readLineCount - read, 5);
      read = editor.lines.readLineCount;
      replace(const Range(5, 1, 5, 1), 'ש');
      editor.prepare();
      expect(editor.lines.readLineCount - read, 1);
    });

    test('knows the places of the characters in view', () {
      editor = TestEditor(_numbered(50), hasOnlyLines: true);
      editor.prepare();
      expect(leftOf(1, 1), 0);
      expect(leftOf(1, 4), 36);
      expect(leftOf(1, 99), 72);
      expect(leftOf(40, 1), isNull);

      final ranges = editor.lines.linesVisibleRangesForRange(
        const Range(1, 3, 3, 2),
        includesNewLines: false,
      );
      expect(
        [for (final line in ranges) (line.lineNumber, line.ranges.single)],
        [
          (1, const HorizontalRange(24, 48)),
          (2, const HorizontalRange(0, 72)),
          (3, const HorizontalRange(0, 12)),
        ],
      );
      expect(
        [for (final line in ranges) line.continuesOnNextLine],
        [true, true, false],
      );
      expect(
        editor.lines.linesVisibleRangesForRange(
          const Range(40, 1, 41, 1),
          includesNewLines: false,
        ),
        isEmpty,
      );
    });

    test('has a range for a part of a joined character', () {
      editor = TestEditor('\u05D0\u05B0\nx', hasOnlyLines: true);
      editor.prepare();
      final ranges = editor.lines.linesVisibleRangesForRange(
        const Range(1, 2, 2, 1),
        includesNewLines: true,
      );
      expect(ranges.first.lineNumber, 1);
      expect(ranges.first.ranges, hasLength(1));
    });

    test('counts the end of a line of the text, not that of a wrapped one', () {
      editor = TestEditor(
        'aaaa bbbb\ncc',
        options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 5),
        hasOnlyLines: true,
      );
      editor.prepare();
      expect(editor.viewModel.lineCount, 3);
      expect(
        [
          for (final line in editor.lines.linesVisibleRangesForRange(
            const Range(1, 1, 3, 3),
            includesNewLines: true,
          ))
            line.ranges.single,
        ],
        const [
          HorizontalRange(0, 60),
          HorizontalRange(0, 60),
          HorizontalRange(0, 24),
        ],
      );
    });

    test('shows a line from right to left at the right side', () async {
      editor = TestEditor('abc', hasOnlyLines: true);
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(
            description: 'test',
            textDirection: .rtl,
          ),
        ),
      ]);
      final picture = await editor.draw();
      final right =
          editor.layout.scrollWidth -
          editor.configuration.options.get(.scrollbar).verticalScrollbarSize;
      expect(leftOf(1, 1), right - 36);
      replace(const Range(1, 4, 1, 4), '\nd');
      editor.prepare();
      expect(
        editor.lines
            .linesVisibleRangesForRange(
              const Range(1, 1, 2, 1),
              includesNewLines: true,
            )
            .first
            .ranges
            .single,
        // The end of the line is at its left side.
        HorizontalRange(right - 48, 48),
      );
      expect(leftOf(1, 4), right);
      expect(picture.inkIn(_row(0))!.right, inInclusiveRange(right - 4, right));
    });

    test('tells where a line reaches and which column is at a place', () {
      editor = TestEditor('abc\nabc\n\n${'\n' * 60}', hasOnlyLines: true);
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 1, 2, 1),
          options: ModelDecorationOptions(
            description: 'test',
            textDirection: .rtl,
          ),
        ),
      ]);
      editor.prepare();
      final right =
          editor.layout.scrollWidth -
          editor.configuration.options.get(.scrollbar).verticalScrollbarSize;
      for (final (line, start) in [(1, 0.0), (2, right - 36)]) {
        final extent = editor.lines.getExtentOfLine(line)!;
        expect(extent.left, closeTo(start, 0.01));
        expect(extent.right, closeTo(start + 36, 0.01));
        expect(
          [
            for (final left in const [1.0, 13.0, 25.0, 35.0])
              editor.lines.getColumnAt(line, start + left),
          ],
          [1, 2, 3, 4],
        );
      }
      expect(editor.lines.getExtentOfLine(60), isNull);
      expect(editor.lines.getColumnAt(60, 1), isNull);
    });

    test('makes a line with the options of the editor', () {
      RenderLineInput inputOf(
        int lineNumber, {
        EditorOptions? options,
        Map<String, double> widths = const {},
      }) {
        final own = TestEditor(
          '    ${'x' * 40}\ny',
          options: EditorOptions(
            wordWrap: .on,
            wrappingIndent: .same,
            minimap: const EditorMinimapOptions(enabled: false),
          ).updatedWith(options ?? EditorOptions()),
          readWidths: (font, requests) => [
            for (final (i, width) in readCharWidths(font, requests).indexed)
              widths[requests[i].text] ?? width,
          ],
          hasOnlyLines: true,
        )..prepare();
        final result = own.lines.getLineInput(lineNumber)!;
        own.dispose();
        return result;
      }

      editor = TestEditor('', hasOnlyLines: true);
      final first = inputOf(1);
      expect(first.fauxIndentLength, 0);
      expect(first.startVisibleColumn, 0);
      expect(first.continuesWithWrappedLine, isTrue);
      final second = inputOf(2);
      expect(second.fauxIndentLength, 4);
      expect(second.startVisibleColumn, first.lineContent.length);
      expect(second.lineContent, startsWith('    x'));

      expect(first.verticalScrollbarSize, 14);
      expect(
        inputOf(
          1,
          options: EditorOptions(
            scrollbar: const EditorScrollbarOptions(verticalScrollbarSize: 9),
          ),
        ).verticalScrollbarSize,
        9,
      );
      expect(first.renderControlCharacters, isTrue);
      expect(
        inputOf(
          1,
          options: EditorOptions(renderControlCharacters: false),
        ).renderControlCharacters,
        isFalse,
      );
      expect(first.canUseHalfwidthRightwardsArrow, isTrue);
      expect(
        inputOf(1, widths: const {'\uFFEB': 20}).canUseHalfwidthRightwardsArrow,
        isFalse,
      );
      // The sign for a space is that whose width is nearer to it.
      final dot = inputOf(1, widths: const {'\u00B7': 11, '\u2E31': 15});
      expect((dot.renderSpaceCharCode, dot.renderSpaceWidth), (0xB7, 11));
      final separator = inputOf(1, widths: const {'\u00B7': 9, '\u2E31': 13});
      expect(
        (separator.renderSpaceCharCode, separator.renderSpaceWidth),
        (0x2E31, 13),
      );
    });

    test('has no box without a width where the direction changes', () {
      // Behind the text from right to left is a bracket that has no partner.
      editor = TestEditor('x \u05E9\u05DC\u05D5\u05DD) y', hasOnlyLines: true);
      editor.prepare();
      List<HorizontalRange> rangesOf(int startColumn, int endColumn) => editor
          .lines
          .linesVisibleRangesForRange(
            Range(1, startColumn, 1, endColumn),
            includesNewLines: false,
          )
          .single
          .ranges;
      // The first of these letters is the one at the right.
      expect(rangesOf(3, 4), const [HorizontalRange(60, 12)]);
      expect(rangesOf(4, 7), const [HorizontalRange(24, 36)]);
      expect(rangesOf(3, 7), const [HorizontalRange(24, 48)]);
      expect(rangesOf(4, 4), const [HorizontalRange(60, 0)]);
      expect(rangesOf(1, 5), const [
        HorizontalRange(0, 24),
        HorizontalRange(48, 24),
      ]);
    });

    test('has a selected line break where a line of several pieces ends', () {
      editor = TestEditor('abc \u05D0\u05D1\u05D2\nx', hasOnlyLines: true);
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(
            description: 'test',
            textDirection: .rtl,
          ),
        ),
      ]);
      editor.prepare();
      List<HorizontalRange> ranges({required bool includesNewLines}) => editor
          .lines
          .linesVisibleRangesForRange(
            const Range(1, 2, 2, 1),
            includesNewLines: includesNewLines,
          )
          .first
          .ranges;
      final [end, start] = ranges(includesNewLines: false);
      expect(end.right, lessThan(start.left));
      expect(ranges(includesNewLines: true), [
        HorizontalRange(end.left - 12, end.width + 12),
        start,
      ]);
    });

    test('draws an emoji whole that a decoration adds to a file of ASCII', () {
      // The renderer divides a part of more than 50 units of ASCII anywhere. An
      // added text is a part of its own.
      double widthWith(int unitsInFront) {
        editor = TestEditor('ab', width: 2000, hasOnlyLines: true);
        editor.model.deltaDecorations([], [
          ModelDeltaDecoration(
            range: const Range(1, 2, 1, 2),
            options: ModelDecorationOptions(
              description: 'test',
              showIfCollapsed: true,
              before: InjectedTextOptions(
                content: '${'x' * unitsInFront}\u{1F600}'.padRight(110, 'x'),
              ),
            ),
          ),
        ]);
        editor.prepare();
        expect(editor.viewModel.getLineContent(1), hasLength(112));
        return editor.lines.getLineWidth(1)!;
      }

      // The font of the tests has one sign for it, and would have two for its
      // halves.
      for (final units in [10, 49, 99]) {
        expect(widthWith(units), closeTo(111 * 12, 0.1), reason: '$units');
      }
    });

    test('has no place left of the view', () {
      editor = TestEditor(
        'x' * 26,
        options: EditorOptions(
          wordWrap: .on,
          minimap: const EditorMinimapOptions(enabled: false),
        ),
        styleOfDecoration: (_) => const PartStyle(emptyWidth: 300),
        hasOnlyLines: true,
      );
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(
            description: 'test',
            textDirection: .rtl,
            beforeContentClassName: 'wide',
          ),
        ),
      ]);
      editor.prepare();
      // The view is as wide as the text, which begins left of the room that is
      // kept for the scrollbar.
      expect(
        editor.lines.getLineWidth(1),
        closeTo(editor.layout.scrollWidth, 0.01),
      );
      expect(leftOf(1, 1), 0);
      expect(leftOf(1, 2), 0);
      expect(leftOf(1, 3), 10);
      expect(
        editor.lines
            .linesVisibleRangesForRange(
              const Range(1, 1, 1, 3),
              includesNewLines: false,
            )
            .single
            .ranges
            .single,
        // Not wider by what is left of the view
        const HorizontalRange(0, 10),
      );
    });

    test('knows whether an event concerns the lines in view', () {
      const range = Range(25, 1, 25, 1);
      const cursor = Selection(1, 1, 1, 1);
      final events = <ViewEvent, bool>{
        const ViewLinesChangedEvent(fromLineNumber: 20, count: 1): false,
        const ViewLinesChangedEvent(fromLineNumber: 20, count: 2): true,
        const ViewLinesChangedEvent(fromLineNumber: 21, count: 1): true,
        const ViewLinesChangedEvent(fromLineNumber: 30, count: 9): true,
        const ViewLinesChangedEvent(fromLineNumber: 31, count: 9): false,
        const ViewTokensChangedEvent([
          (fromLineNumber: 1, toLineNumber: 20),
          (fromLineNumber: 31, toLineNumber: 50),
        ]): false,
        const ViewTokensChangedEvent([
          (fromLineNumber: 1, toLineNumber: 21),
          (fromLineNumber: 31, toLineNumber: 50),
        ]): true,
        const ViewLinesInsertedEvent(fromLineNumber: 1, toLineNumber: 1): true,
        const ViewLinesDeletedEvent(fromLineNumber: 1, toLineNumber: 1): true,
        const ViewDecorationsChangedEvent.all(): true,
        const ViewFlushedEvent(): true,
        const ViewTokensColorsChangedEvent(): true,
        const ViewZonesChangedEvent(): true,
        const ViewCompositionStartEvent(): false,
        const ViewCompositionEndEvent(): false,
        const ViewFocusChangedEvent(isFocused: true): false,
        const ViewLanguageConfigurationEvent(): false,
        const ViewLineMappingChangedEvent(): false,
        const ViewRevealRangeRequestEvent(
          range,
          source: 'api',
          isMinimal: false,
          verticalType: .simple,
          revealsHorizontally: true,
          scrollType: .immediate,
        ): true,
        // They do not fit into the view together.
        const ViewRevealSelectionsRequestEvent(
          [cursor, Selection(90, 1, 90, 1)],
          source: 'api',
          isMinimal: false,
          verticalType: .simple,
          revealsHorizontally: true,
          scrollType: .immediate,
        ): false,
      };
      editor = TestEditor(_numbered(100), hasOnlyLines: true);
      for (final MapEntry(key: event, value: isConcerned) in events.entries) {
        // The lines 21 to 30
        editor.layout.setScrollPosition(.immediate, scrollTop: 20 * 24);
        editor.prepare();
        expect(editor.lines.shouldRender, isFalse);
        editor.lines.handleEvents([event]);
        expect(editor.lines.shouldRender, isConcerned, reason: '$event');
      }
      editor.prepare();
      editor.layout.setScrollPosition(.immediate, scrollTop: 0);
      expect(editor.lines.shouldRender, isTrue);
      editor.prepare();
      editor.configuration.updateOptions(EditorOptions(fontSize: 10));
      expect(editor.lines.shouldRender, isTrue);
      editor.prepare();
      expect(editor.lines.getLineWidth(1), 6 * 6);
      editor.configuration.updateOptions(
        EditorOptions(renderControlCharacters: false),
      );
      expect(editor.lines.shouldRender, isTrue);
      editor.prepare();
      editor.changeTheme(.light);
      expect(editor.lines.shouldRender, isTrue);
    });

    test('hears of the cursor only where a selection is drawn', () {
      for (final (type, whitespace, isConcerned)
          in <(EditorColorScheme, RenderWhitespace, bool)>[
            (.dark, .none, false),
            (.dark, .selection, true),
            (.highContrastDark, .none, true),
          ]) {
        editor = TestEditor(
          'a b\nc d',
          type: type,
          options: EditorOptions(
            renderWhitespace: whitespace,
            experimentalWhitespaceRendering: .off,
          ),
          hasOnlyLines: true,
        );
        void select(Selection selection) {
          editor.prepare();
          editor.viewModel.setSelections('api', [selection]);
        }

        select(const Selection(1, 1, 1, 3));
        editor.prepare();
        select(const Selection(1, 2, 1, 2));
        expect(editor.lines.shouldRender, isConcerned);
        if (type != .highContrastDark) editor.dispose();
      }
    });

    test('draws white space of a selected line in high contrast', () async {
      Future<TestPicture> draw(Selection selection, RenderWhitespace shown) {
        editor = TestEditor(
          'a  b  ',
          type: .highContrastDark,
          options: EditorOptions(
            renderWhitespace: shown,
            experimentalWhitespaceRendering: .off,
          ),
          hasOnlyLines: true,
        );
        editor.viewModel.setSelections('api', [selection]);
        return editor.draw();
      }

      bool hasInk(TestPicture picture, int cell) {
        final colors = {
          for (var y = 0; y < 24; y++)
            for (var x = 12 * cell; x < 12 * (cell + 1); x++)
              picture.colorAt(x, y),
        };
        return colors.length > 1;
      }

      const letter = Selection(1, 1, 1, 2);
      for (final (shown, cells) in const [
        (RenderWhitespace.all, [1, 2, 4, 5]),
        (RenderWhitespace.boundary, [1, 2, 4, 5]),
        (RenderWhitespace.trailing, [4, 5]),
        (RenderWhitespace.selection, <int>[]),
      ]) {
        final picture = await draw(letter, shown);
        expect(
          [
            for (final cell in [1, 2, 4, 5])
              if (hasInk(picture, cell)) cell,
          ],
          cells,
          reason: '$shown',
        );
        editor.dispose();
      }
      final picture = await draw(const Selection(1, 2, 1, 3), .selection);
      expect(hasInk(picture, 1), isTrue);
      expect(hasInk(picture, 2), isFalse);
    });

    test('does not divide a ligature at the cursor in high contrast', () async {
      Future<TestPicture> draw(int column) {
        editor = TestEditor(
          'a=>b',
          type: .highContrastDark,
          options: EditorOptions(fontLigatures: .on),
          hasOnlyLines: true,
        );
        editor.viewModel.setSelections('api', [
          Selection(1, column, 1, column),
        ]);
        return editor.draw();
      }

      final expected = await draw(1);
      editor.dispose();
      final picture = await draw(3);
      for (var y = 0; y < 24; y++) {
        for (var x = 0; x < 48; x++) {
          expect(picture.colorAt(x, y), expected.colorAt(x, y));
        }
      }
    });

    test('asks to be drawn when a place in view is to the side', () {
      // The first time it learns how wide the text is.
      editor = TestEditor('x' * 200, hasOnlyLines: true)
        ..prepare()
        ..prepare();
      expect(editor.lines.shouldRender, isFalse);
      editor.lines.handleEvents([
        const ViewRevealRangeRequestEvent(
          Range(1, 150, 1, 150),
          source: 'api',
          isMinimal: false,
          verticalType: .simple,
          revealsHorizontally: true,
          scrollType: .immediate,
        ),
      ]);
      expect(editor.lines.shouldRender, isTrue);
    });

    test('draws with the font that the user has changed to', () async {
      TestEditor create(double size) => editor = TestEditor(
        'abc',
        options: EditorOptions(fontSize: size),
        hasOnlyLines: true,
      );
      final expected = await create(10).draw();
      editor.dispose();
      await create(20).draw();
      editor.configuration.updateOptions(EditorOptions(fontSize: 10));
      final picture = await editor.draw();
      for (var y = 0; y < 24; y++) {
        for (var x = 0; x < 40; x++) {
          expect(picture.colorAt(x, y), expected.colorAt(x, y));
        }
      }
    });

    test('says when a place is behind what is drawn of a long line', () {
      editor = TestEditor(
        'x' * 100,
        options: EditorOptions(stopRenderingLineAfter: 10),
        hasOnlyLines: true,
      );
      editor.prepare();
      HorizontalPosition at(int column) =>
          editor.lines.visibleRangeForPosition(Position(1, column))!;
      expect(at(11).left, 120);
      expect(at(11).isOutsideRenderedLine, isFalse);
      expect(at(12).isOutsideRenderedLine, isTrue);
      expect(
        editor.lines
            .linesVisibleRangesForRange(
              const Range(1, 20, 1, 30),
              includesNewLines: false,
            )
            .single
            .isOutsideRenderedLine,
        isTrue,
      );
    });
  });

  test('has the other lines when some cannot be made', () {
    final errors = <String>[];
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) => errors.add('$error');
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
    var fails = true;
    editor = TestEditor(
      'aa\nbb\ncc\ndd',
      hasOnlyLines: true,
      styleOfDecoration: (className) => fails ? throw className : null,
    );
    double? widthOf(int line) => editor.lines.getLineWidth(line);
    expect(editor.lines.hasFailed, false);
    editor.prepare();
    expect((widthOf(2), editor.lines.hasFailed), (24, false));
    editor.model.deltaDecorations([], [
      for (final line in [2, 3])
        ModelDeltaDecoration(
          range: Range(line, 1, line, 2),
          options: ModelDecorationOptions(
            description: 'test',
            inlineClassName: 'line$line',
          ),
        ),
    ]);
    replace(const Range(4, 1, 4, 1), 'd');
    editor.prepare();
    expect(errors, ['line2']);
    expect([for (var i = 1; i <= 4; i++) widthOf(i)], [24, 0, 0, 36]);
    expect((editor.lines.hasFailed, editor.lines.shouldRender), (true, true));
    expect(editor.lines.hasPlaceholderAt(2, 1), false);

    fails = false;
    editor.prepare();
    expect(errors, ['line2']);
    expect([for (var i = 1; i <= 4; i++) widthOf(i)], [24, 24, 24, 36]);
    expect((editor.lines.hasFailed, editor.lines.shouldRender), (false, false));
  });

  test('keeps its place and what it has to reveal when a line fails', () {
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) {};
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
    var fails = true;
    editor = TestEditor(
      'short\n${'word ' * 60}',
      hasOnlyLines: true,
      styleOfDecoration: (className) => fails ? throw className : null,
    );
    int left() => editor.layout.currentScrollLeft.toInt();
    editor.prepare();
    editor.layout.setScrollPosition(.immediate, scrollLeft: 1500);
    editor.model.deltaDecorations([], [
      ModelDeltaDecoration(
        range: const Range(2, 1, 2, 3),
        options: ModelDecorationOptions(
          description: 'test',
          inlineClassName: 'broken',
        ),
      ),
    ]);
    editor.prepare();
    expect((editor.lines.hasFailed, left()), (true, 1500));

    editor.viewModel.revealRange('api', const Range(2, 280, 2, 280));
    editor.prepare();
    expect((editor.lines.hasFailed, left()), (true, 1500));
    fails = false;
    editor.prepare();
    expect((editor.lines.hasFailed, left()), (false, 3116));
  });

  group('does not scroll later to a place in a line that has failed', () {
    void check(
      String name,
      void Function() change, {
      required bool isForgotten,
    }) => test(name, () {
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (_, _) {};
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      var fails = false;
      final long = 'word ' * 60;
      editor = TestEditor(
        'short\n$long\n$long\nlast',
        hasOnlyLines: true,
        styleOfDecoration: (className) => fails ? throw className : null,
      );
      editor.prepare();
      fails = true;
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 1, 3, 3),
          options: ModelDecorationOptions(
            description: 'test',
            inlineClassName: 'broken',
          ),
        ),
      ]);
      editor.viewModel.revealRange('api', const Range(2, 280, 2, 280));
      editor.prepare();
      expect(editor.lines.hasFailed, true);
      change();
      fails = false;
      editor.prepare();
      expect(editor.lines.hasFailed, false);
      expect(editor.layout.currentScrollLeft, isForgotten ? 0 : 3116);
    });

    check('after a new text', isForgotten: true, () {
      editor.model.setValue('new\n${'text ' * 60}');
    });
    check('after the cursor has moved', isForgotten: true, () {
      editor.viewModel.setSelections('api', [const Selection(4, 1, 4, 1)]);
    });
    check('after a line was inserted', isForgotten: true, () {
      replace(const Range(1, 1, 1, 1), 'new\n');
    });
    check('after a line was deleted', isForgotten: true, () {
      replace(const Range(3, 280, 4, 1), '');
    });
    check('but after an edit beside it', isForgotten: false, () {
      replace(const Range(4, 1, 4, 1), 'x');
    });
  });

  group('what is known of a font', () {
    const wait = Duration(milliseconds: 200);
    final text = [for (var i = 0; i < 300; i++) 'Vi×t\t${1000 + i} => '].join();
    late FontWidths before;
    late int count;

    /// Shows a long line whose width is known.
    Future<void> show(WidgetTester tester) async {
      editor = TestEditor(text, hasOnlyLines: true);
      editor.prepare();
      await tester.pump(wait);
      before = editor.lines.typesetter.widths;
      count = editor.lines.getLineText(1)!.texts.length;
      expect(editor.lines.getLineText(1)!.measured, hasLength(count));
    }

    testWidgets('is kept as long as the font is the same', (tester) async {
      await show(tester);
      final old = editor.lines.getLineText(1);
      editor.changeTheme(.light);
      editor.prepare();
      expect(editor.lines.typesetter.widths, same(before));
      expect(editor.lines.getLineText(1), isNot(same(old)));
      expect(editor.lines.getLineText(1)!.measured, hasLength(count));
      expect(editor.lines.getLineText(1)!.laidOut, isEmpty);

      // Only the piece with the letter is measured anew.
      // The tab behind it is narrower for that.
      replace(const Range(1, 1500, 1, 1500), 'x');
      editor.prepare();
      expect(editor.lines.getLineText(1)!.measured, hasLength(count - 1));
      await tester.pump(wait);
    });

    for (final (name, options) in [
      ('size', EditorOptions(fontSize: 21)),
      ('weight', EditorOptions(fontWeight: 'bold')),
      ('family', EditorOptions(fontFamily: 'Another, $kTestFontFamily')),
      ('space between letters', EditorOptions(letterSpacing: 1)),
      ('ligatures', EditorOptions(fontLigatures: .on)),
      ('variations', EditorOptions(fontVariations: const .new('"wght" 500'))),
    ]) {
      testWidgets('goes with another $name', (tester) async {
        await show(tester);
        editor.configuration.updateOptions(options);
        editor.prepare();
        expect(editor.lines.typesetter.widths, isNot(same(before)));
        final fresh = TestEditor(text, hasOnlyLines: true, options: options);
        addTearDown(fresh.dispose);
        fresh.prepare();
        await tester.pump(wait);
        final line = editor.lines.getLineText(1)!;
        expect(line.width, fresh.lines.getLineText(1)!.width);
        expect(line.lefts, fresh.lines.getLineText(1)!.lefts);
      });
    }

    testWidgets('goes with another ratio of the pixels', (tester) async {
      await show(tester);
      final EditorEnvironment(:width, :height) =
          editor.configuration.environment;
      editor.configuration.environment = EditorEnvironment(
        width: width,
        height: height,
        pixelRatio: 3,
      );
      editor.prepare();
      expect(editor.lines.typesetter.widths, isNot(same(before)));
      await tester.pump(wait);
    });

    testWidgets('goes when a font comes late', (tester) async {
      await show(tester);
      editor.lines.onFontsChanged();
      editor.prepare();
      expect(editor.lines.typesetter.widths, isNot(same(before)));
      await tester.pump(wait);
    });

    testWidgets('does not hold where a tab is wider', (tester) async {
      await show(tester);
      editor.model.updateOptions(tabSize: 7);
      editor.prepare();
      await tester.pump(wait);
      expect(editor.lines.typesetter.widths, same(before));
      final fresh = TestEditor(text, hasOnlyLines: true);
      addTearDown(fresh.dispose);
      fresh.model.updateOptions(tabSize: 7);
      fresh.prepare();
      await tester.pump(wait);
      final line = editor.lines.getLineText(1)!;
      expect(line.lefts, fresh.lines.getLineText(1)!.lefts);
      expect(line.width, fresh.lines.getLineText(1)!.width);
    });
  });

  // The width of `×` is not computed, although it is in the font of the tests.
  group('the width of the text', () {
    test('is that of the widest line that was in view', () {
      editor = TestEditor(
        _numbered(100, (i) => i == 90 ? 'x' * 80 : 'x'),
        hasOnlyLines: true,
      );
      editor.prepare();
      final width = editor.size.width;
      expect(editor.layout.scrollWidth, width);

      editor.layout.setScrollPosition(.immediate, scrollTop: 85 * 24);
      editor.prepare();
      final widest = editor.layout.scrollWidth;
      expect(widest, greaterThan(80 * 12));

      editor.layout.setScrollPosition(.immediate, scrollTop: 0);
      editor.prepare();
      expect(editor.layout.scrollWidth, widest);
    });

    test('has other columns behind it with the next picture', () {
      editor = TestEditor(
        _numbered(100, (_) => 'x' * 200),
        hasOnlyLines: true,
        options: EditorOptions(scrollBeyondLastColumn: 3),
      );
      editor.prepare();
      final width = editor.layout.scrollWidth;
      for (final columns in [9, 0, 3]) {
        editor.configuration.updateOptions(
          EditorOptions(scrollBeyondLastColumn: columns),
        );
        expect(editor.lines.shouldRender, isTrue);
        editor.prepare();
        expect(editor.layout.scrollWidth, width + (columns - 3) * 12);
      }

      // The layout is told once, and not with each picture.
      editor.layout.maxLineWidth = 1000;
      final other = editor.layout.scrollWidth;
      editor.prepare();
      expect(editor.layout.scrollWidth, other);
    });

    test('is the nearest whole number of pixels', () {
      // A character is 8.4 pixels wide.
      for (final (count, width) in const [(101, 848), (102, 857)]) {
        final own = TestEditor(
          'x' * count,
          hasOnlyLines: true,
          options: EditorOptions(fontSize: 14, scrollBeyondLastColumn: 0),
        );
        addTearDown(own.dispose);
        own.prepare();
        final EditorLayoutInfo(:verticalScrollbarWidth) = own
            .configuration
            .options
            .get(.layoutInfo);
        expect(own.layout.scrollWidth, width + verticalScrollbarWidth);
      }
    });

    // A character is a little wider or less wide than in the font.
    for (final (:size, :width) in kInexactSizes) {
      // The places of the second cannot be computed, so that it is measured.
      for (final character in ['x', '\u1EC7']) {
        test('is a whole number of $character with a font of $size', () {
          editor = TestEditor(
            // At 100 of them the error is not yet to be seen.
            character * 2000,
            hasOnlyLines: true,
            options: EditorOptions(fontSize: size, scrollBeyondLastColumn: 0),
          );
          editor.prepare();
          final EditorLayoutInfo(:verticalScrollbarWidth) = editor
              .configuration
              .options
              .get(.layoutInfo);
          expect(
            editor.layout.scrollWidth,
            2000 * width + verticalScrollbarWidth,
          );
        });
      }

      test('has room for as many characters with a font of $size', () {
        for (var total = 500; total < 530; total++) {
          editor = TestEditor(
            'x' * 200,
            hasOnlyLines: true,
            width: total.toDouble(),
            options: EditorOptions(fontSize: size, wordWrap: .on),
          );
          final EditorLayoutInfo(:contentWidth, :verticalScrollbarWidth) =
              editor.configuration.options.get(.layoutInfo);
          expect(
            editor.viewModel.getLineMaxColumn(1) - 1,
            (contentWidth - verticalScrollbarWidth - 2) ~/ width,
            reason: '$total',
          );
          if (total < 529) {
            editor.dispose();
          }
        }
      });
    }

    test('is found again with another layout, and in another text', () {
      editor = TestEditor(
        _numbered(100, (i) => i == 90 ? 'x' * 80 : ''),
        hasOnlyLines: true,
      );
      final width = editor.size.width;
      void showWidest() {
        editor.layout.setScrollPosition(.immediate, scrollTop: 85 * 24);
        editor.prepare();
        editor.layout.setScrollPosition(.immediate, scrollTop: 0);
        editor.prepare();
        expect(editor.layout.scrollWidth, greaterThan(80 * 12));
      }

      showWidest();
      editor.configuration.updateOptions(
        EditorOptions(renderControlCharacters: false),
      );
      editor.prepare();
      expect(editor.layout.scrollWidth, greaterThan(80 * 12));
      editor.configuration.updateOptions(EditorOptions(glyphMargin: false));
      editor.prepare();
      expect(editor.layout.scrollWidth, editor.size.width);
      expect(editor.size.width, greaterThan(width));

      showWidest();
      editor.model.setValue(_numbered(100, (_) => ''));
      editor.prepare();
      expect(editor.layout.scrollWidth, editor.size.width);
    });

    test('gets smaller when all lines are in view', () {
      editor = TestEditor('${'x' * 80}\nx', hasOnlyLines: true);
      editor.prepare();
      expect(editor.layout.scrollWidth, greaterThan(80 * 12));
      replace(const Range(1, 1, 1, 81), '');
      editor.prepare();
      expect(editor.layout.scrollWidth, editor.size.width);
    });

    test('is known in the first frame when it can be added up', () {
      editor = TestEditor('Việt Nam, ' * 1000, hasOnlyLines: true);
      editor.prepare();
      expect(
        editor.layout.scrollWidth,
        inInclusiveRange(10000 * 12, 10000 * 12 + 100),
      );
      expect(editor.lines.getLineText(1)!.laidOut, isEmpty);
    });

    testWidgets('waits for lines that take long', (tester) async {
      editor = TestEditor('× ' * 1000, hasOnlyLines: true);
      editor.prepare();
      expect(editor.layout.scrollWidth, lessThan(2000 * 12));
      await tester.pump(const Duration(milliseconds: 199));
      expect(editor.layout.scrollWidth, lessThan(2000 * 12));
      await tester.pump(const Duration(milliseconds: 1));
      expect(editor.layout.scrollWidth, greaterThanOrEqualTo(2000 * 12));
    });

    testWidgets('can be asked for before its time', (tester) async {
      editor = TestEditor('× ' * 1000, hasOnlyLines: true);
      editor.prepare();
      editor.lines.finishWidths();
      final width = editor.layout.scrollWidth;
      expect(width, greaterThanOrEqualTo(2000 * 12));
      // Nothing waits any more, so that it stays at what somebody else says.
      editor.layout.maxLineWidth = 10;
      editor.lines.finishWidths();
      await tester.pump(const Duration(milliseconds: 200));
      expect(editor.layout.scrollWidth, lessThan(width));
    });

    for (final (what, change) in <(String, void Function())>[
      (
        'a decoration changes',
        () => editor.model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 2),
            options: ModelDecorationOptions(
              description: 'test',
              className: 'x',
            ),
          ),
        ]),
      ),
      (
        'the cursor moves',
        () => editor.viewModel.setSelections('test', const [
          Selection(1, 2, 1, 2),
        ]),
      ),
      (
        'colors come',
        () => editor.lines.handleEvent(
          const ViewTokensChangedEvent([
            (fromLineNumber: 1, toLineNumber: 1000000000),
          ]),
        ),
      ),
    ]) {
      testWidgets('comes in time when $what meanwhile', (tester) async {
        editor = TestEditor(
          '× ' * 1000,
          hasOnlyLines: true,
          options: EditorOptions(
            // Whose signs the lines draw themselves
            experimentalWhitespaceRendering: .off,
            renderWhitespace: .selection,
          ),
        );
        editor.prepare();
        await tester.pump(const Duration(milliseconds: 100));
        change();
        await tester.pump(const Duration(milliseconds: 100));
        expect(editor.layout.scrollWidth, greaterThanOrEqualTo(2000 * 12));
      });
    }

    testWidgets('is right at once where it was another one', (tester) async {
      String textOf(int count) =>
          [for (var i = 0; i < 100; i++) '× ' * count].join('\n');
      void expectWidth(num width) {
        editor.prepare();
        // The width can scroll, and a frame ends when nothing is open.
        while (editor.lines.shouldRender) {
          editor.prepare();
        }
        expect(editor.layout.scrollWidth, inInclusiveRange(width, width + 100));
      }

      editor = TestEditor(textOf(300), hasOnlyLines: true);
      // What changes before the first frame takes nothing away.
      editor.lines.onFontsChanged();
      editor.prepare();
      expect(editor.layout.scrollWidth, editor.size.width);
      await tester.pump(const Duration(milliseconds: 200));
      expectWidth(600 * 12);

      // Another layout, and lines that are made anew
      editor.configuration.updateOptions(
        EditorOptions(glyphMargin: false, renderControlCharacters: false),
      );
      expectWidth(600 * 12);
      editor.configuration.updateOptions(EditorOptions(fontSize: 10));
      expectWidth(600 * 6);
      editor.model.setValue(textOf(200));
      expectWidth(400 * 6);
      // A font that comes late
      editor.lines.onFontsChanged();
      expectWidth(400 * 6);
      // Only once: a letter does not wait for it.
      replace(const Range(1, 1, 1, 1), '× ' * 200);
      expectWidth(400 * 6);
      await tester.pump(const Duration(milliseconds: 200));
      expectWidth(800 * 6);

      // Nor when the view scrolls to it, which takes another round.
      replace(const Range(1, 1, 1, 1), '÷ ' * 300);
      editor.viewModel.revealRange(
        'api',
        const Range(1, 300, 1, 300),
        scrollType: .immediate,
      );
      expectWidth(800 * 6);
      expect(editor.layout.currentScrollLeft, greaterThan(0));
      await tester.pump(const Duration(milliseconds: 200));
      expectWidth(1400 * 6);
    });

    group('is right in the first frame after it was lost', () {
      const wait = Duration(milliseconds: 200);

      /// Until nothing waits any more, as the test has to leave it.
      Future<void> finish(WidgetTester tester) async {
        await tester.pump(wait);
        await tester.pump(wait);
      }

      testWidgets('that shows all lines', (tester) async {
        var fails = false;
        editor = TestEditor(
          _numbered(60, (_) => '× ' * 300),
          hasOnlyLines: true,
          styleOfDecoration: (name) => fails ? throw name : null,
        );
        editor.model.deltaDecorations([], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 60, 3),
            options: ModelDecorationOptions(
              description: 'test',
              inlineClassName: 'some',
            ),
          ),
        ]);
        editor.prepare();
        await tester.pump(wait);

        fails = true;
        editor.configuration.updateOptions(EditorOptions(fontSize: 10));
        final errors = <Object>[];
        final previous = errorHandler.unexpectedErrorHandler;
        errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
        addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
        editor.prepare();
        expect(errors, ['some']);
        fails = false;
        editor.prepare();
        expect(editor.layout.scrollWidth, greaterThan(600 * 6));
        await finish(tester);
      });

      testWidgets('and is not found from lines of before', (tester) async {
        editor = TestEditor(
          _numbered(60, (_) => '× ' * 300),
          hasOnlyLines: true,
        );
        editor.prepare();
        await tester.pump(wait);
        editor.layout.setScrollPosition(.immediate, scrollLeft: 2000);
        // The letter waits for its width.
        replace(const Range(1, 1, 1, 1), '÷');
        editor.prepare();
        await tester.pump(const Duration(milliseconds: 195));
        editor.configuration.updateOptions(EditorOptions(fontSize: 19));
        await tester.pump(wait);
        expect(editor.layout.currentScrollLeft, 2000);
        editor.prepare();
        expect(editor.layout.currentScrollLeft, 2000);
        await finish(tester);
      });

      for (final (name, options, isWrapped) in [
        ('a larger font', EditorOptions(fontSize: 19), false),
        ('a smaller font', EditorOptions(fontSize: 13), false),
        ('another layout', EditorOptions(glyphMargin: false), false),
        ('wrapping', EditorOptions(wordWrap: .on), true),
      ]) {
        testWidgets('that also scrolls down, after $name', (tester) async {
          editor = TestEditor(
            _numbered(60, (_) => '× ' * 300),
            hasOnlyLines: true,
          );
          editor.prepare();
          await tester.pump(wait);
          editor.layout.setScrollPosition(.immediate, scrollLeft: 2000);
          editor.prepare();

          editor.configuration.updateOptions(options);
          editor.viewModel.revealRange(
            'api',
            const Range(50, 1, 50, 1),
            horizontally: false,
            scrollType: .immediate,
          );
          editor.prepare();
          expect(editor.layout.currentScrollTop, greaterThan(500));
          expect(editor.layout.currentScrollLeft, isWrapped ? 0 : 2000);
          final width = editor.layout.scrollWidth;
          expect(width, isWrapped ? lessThan(400) : greaterThan(600 * 7));
          await finish(tester);
          editor.prepare();
          expect(editor.layout.scrollWidth, width);
          expect(editor.layout.currentScrollLeft, isWrapped ? 0 : 2000);
        });
      }

      testWidgets('with the lines that it brings into view', (tester) async {
        // At the end of the text the long line is just above the view. The
        // scrollbar at the bottom goes, and the text moves down.
        editor = TestEditor(
          _numbered(100, (i) => i == 90 ? '× ' * 300 : 'x'),
          height: 241,
          options: EditorOptions(scrollBeyondLastLine: false),
        );
        for (final scrollTop in const [0.0, 1900.0, 9999.0]) {
          editor.layout.setScrollPosition(.immediate, scrollTop: scrollTop);
          editor.view.render();
          await tester.pump(wait);
        }
        editor.view.render();
        editor.configuration.updateOptions(
          EditorOptions(glyphMargin: false, fontSize: 19),
        );
        editor.view.render();
        final width = editor.layout.scrollWidth;
        await tester.pump(wait);
        expect(editor.layout.scrollWidth, width);
        expect(width, greaterThan(600 * 11));
        await finish(tester);
      });
    });

    test('does not leave the view beside the text when that is wrapped', () {
      editor = TestEditor('${'Việt ' * 2000}\n' * 3, width: 2600);
      editor.view.render();
      editor.layout.setScrollPosition(.immediate, scrollLeft: 1000);
      editor.configuration.updateOptions(EditorOptions(wordWrap: .on));
      editor.view.render();
      expect(editor.layout.currentScrollLeft, 0);
    });

    test('has the room behind the text of the new options', () {
      editor = TestEditor(_numbered(100, (_) => 'x' * 80), hasOnlyLines: true);
      editor.prepare();
      final width = editor.layout.scrollWidth;
      editor.configuration.updateOptions(
        EditorOptions(glyphMargin: false, scrollBeyondLastColumn: 20),
      );
      editor.prepare();
      // It is 4 without the option.
      expect(editor.layout.scrollWidth, width + 16 * 12);
    });

    test('is at least that of a zone', () {
      editor = TestEditor(_numbered(100), hasOnlyLines: true);
      editor.prepare();
      editor.viewModel.changeWhitespace(
        (accessor) => accessor.insertWhitespace(
          1,
          ordinal: 0,
          height: 10,
          minWidth: 2000,
        ),
      );
      expect(editor.layout.scrollWidth, 2000);
    });
  });

  group('scrolling to a place', () {
    void select(int line, int column) => editor.viewModel
      ..setSelections('api', [Selection(line, column, line, column)])
      ..revealPrimaryCursor('api', horizontally: true);

    /// Until the view is where it scrolls to, which takes real time.
    void scrollToEnd() {
      while (editor.layout.hasPendingScrollAnimation) {
        editor.nextFrame();
        editor.prepare();
      }
      editor.prepare();
      while (editor.layout.hasPendingScrollAnimation) {
        editor.nextFrame();
      }
    }

    test('shows a line below and one above', () {
      editor = TestEditor(_numbered(100), height: 480, hasOnlyLines: true);
      editor.prepare();
      select(50, 1);
      final top = editor.layout.currentScrollTop;
      expect(top, greaterThan(30 * _kLineHeight));
      expect(top, lessThan(48 * _kLineHeight));
      editor.prepare();
      select(20, 1);
      expect(editor.layout.currentScrollTop, lessThanOrEqualTo(18 * 24));
    });

    test('scrolls sideways when the line is ready', () {
      editor = TestEditor(
        _numbered(100, (_) => 'x' * 200),
        height: 480,
        hasOnlyLines: true,
      );
      editor.prepare();
      select(50, 150);
      expect(editor.layout.currentScrollLeft, 0);
      editor.prepare();
      final left = editor.layout.currentScrollLeft;
      expect(149 * 12 - left, inInclusiveRange(200, editor.size.width));

      select(50, 1);
      editor.prepare();
      expect(editor.layout.currentScrollLeft, 0);
    });

    test('scrolls sideways when the view has come there', () {
      editor = TestEditor(
        _numbered(100, (_) => 'x' * 200),
        height: 480,
        options: EditorOptions(smoothScrolling: true),
        hasOnlyLines: true,
      );
      editor.prepare();
      for (final line in [50, 20]) {
        editor.layout.setScrollPosition(.immediate, scrollLeft: 0);
        select(line, 150);
        // It is on its way.
        editor.prepare();
        expect(editor.layout.currentScrollLeft, 0);
        scrollToEnd();
        expect(editor.layout.currentScrollLeft, greaterThan(1000));
      }

      // Someone scrolls farther than that meanwhile.
      for (final (line, lines) in const [(50, 1), (20, -1)]) {
        editor.layout.setScrollPosition(.immediate, scrollLeft: 0);
        editor.prepare();
        select(line, 150);
        final target = editor.layout.futureViewport.top;
        editor.layout.setScrollPosition(
          .immediate,
          scrollTop: target + lines * 24,
        );
        scrollToEnd();
        expect(leftOf(line, 150), isNotNull);
        expect(editor.layout.currentScrollLeft, 0);
      }
    });

    test('goes to the next line at once, and farther in steps', () {
      editor = TestEditor(
        _numbered(100),
        options: EditorOptions(
          smoothScrolling: true,
          stickyScroll: const EditorStickyScrollOptions(enabled: false),
        ),
        hasOnlyLines: true,
      );
      editor.prepare();
      editor.layout.setScrollPosition(.immediate, scrollTop: 49 * 24);
      for (final (line, isAtOnce) in const [(51, true), (53, false)]) {
        editor.lines.handleEvents([
          ViewRevealRangeRequestEvent(
            Range(line, 1, line, 1),
            source: 'api',
            isMinimal: true,
            verticalType: .top,
            revealsHorizontally: false,
            scrollType: .smooth,
          ),
        ]);
        expect(editor.layout.hasPendingScrollAnimation, !isAtOnce);
        expect(editor.layout.futureViewport.top, (line - 1) * 24);
      }
    });

    test('makes room behind the end of a line that is not wrapped', () {
      const column = 101;
      // More than are in view, else the width is that of the lines.
      final text = _numbered(100, (i) => i == 1 ? 'x' * 100 : '');
      void reveal(int startColumn, int endColumn) {
        editor.viewModel.revealRange(
          'api',
          Range(1, startColumn, 1, endColumn),
          scrollType: .immediate,
        );
        editor.prepare();
      }

      editor = TestEditor(text, hasOnlyLines: true);
      editor.prepare();
      final before = editor.layout.scrollWidth;
      reveal(column, column);
      expect(editor.layout.scrollWidth, before + 15);

      // All of a range is shown, also its end.
      editor.layout.setScrollPosition(.immediate, scrollLeft: 0);
      reveal(50, 60);
      final (top: _, :left, :width, height: _) = editor.layout.currentViewport;
      expect(left, lessThanOrEqualTo(49 * 12));
      expect(left + width, greaterThanOrEqualTo(59 * 12));
      editor.dispose();

      editor = TestEditor(
        text,
        options: EditorOptions(wordWrap: .on),
        hasOnlyLines: true,
      );
      editor.prepare();
      final wrapped = editor.layout.scrollWidth;
      final end = editor.viewModel.getLineMaxColumn(1);
      reveal(end, end);
      expect(editor.layout.scrollWidth, wrapped);
      editor.dispose();

      editor = TestEditor(text, hasOnlyLines: true);
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(
            description: 'test',
            textDirection: .rtl,
          ),
        ),
      ]);
      editor.prepare();
      final fromRight = editor.layout.scrollWidth;
      reveal(column, column);
      expect(editor.layout.scrollWidth, fromRight);
    });

    test('forgets with the next reveal what was scrolled past the end', () {
      editor = TestEditor('x' * 100, hasOnlyLines: true)..prepare();
      editor.layout.setScrollPosition(.immediate, scrollLeft: 9999);
      final end = editor.layout.currentScrollLeft;
      expect(end, inExclusiveRange(0, 9999));
      editor.lines.handleEvents([
        const ViewRevealRangeRequestEvent(
          Range(1, 1, 1, 1),
          source: 'api',
          isMinimal: false,
          verticalType: .simple,
          revealsHorizontally: false,
          scrollType: .immediate,
        ),
      ]);
      replace(const Range(1, 1, 1, 1), 'x' * 100);
      editor.prepare();
      expect(editor.layout.scrollWidth, greaterThan(200 * 12));
      expect(editor.layout.currentScrollLeft, end);
    });

    test('scrolls sideways also in the first and the last line in view', () {
      editor = TestEditor(
        _numbered(100, (_) => 'x' * 200),
        height: 480,
        options: EditorOptions(
          stickyScroll: const EditorStickyScrollOptions(enabled: false),
          cursorSurroundingLines: 0,
        ),
        hasOnlyLines: true,
      );
      for (final (type, line) in const <(VerticalRevealType, int)>[
        (.top, 50),
        (.bottom, 80),
      ]) {
        editor.layout.setScrollPosition(.immediate, scrollLeft: 0);
        editor.prepare();
        editor.lines.handleEvents([
          ViewRevealRangeRequestEvent(
            Range(line, 150, line, 150),
            source: 'api',
            isMinimal: true,
            verticalType: type,
            revealsHorizontally: true,
            scrollType: .immediate,
          ),
        ]);
        final top = (type == .top ? line - 1 : line - 20) * 24;
        expect(editor.layout.currentScrollTop, top);
        editor.prepare();
        expect(editor.layout.currentScrollLeft, greaterThan(1000));
      }
    });

    test('scrolls sideways also when less room is left there meanwhile', () {
      // In the line that is in view, and in one that is reached in steps
      for (final (line, isSmooth) in [(5, false), (50, true)]) {
        editor = TestEditor(
          _numbered(100, (_) => 'x' * 200),
          height: 480,
          options: EditorOptions(
            smoothScrolling: isSmooth,
            scrollBeyondLastColumn: 9,
          ),
          hasOnlyLines: true,
        );
        editor.prepare();
        final width = editor.layout.scrollWidth;
        editor.layout.setScrollPosition(
          .immediate,
          scrollLeft: width.toDouble(),
        );
        editor.prepare();
        select(line, 1);
        editor.configuration.updateOptions(
          EditorOptions(scrollBeyondLastColumn: 0),
        );
        editor.prepare();
        if (isSmooth) {
          // It is on its way.
          expect(editor.layout.currentScrollLeft, greaterThan(0));
          scrollToEnd();
          scrollToEnd();
        }
        expect(editor.layout.currentScrollLeft, 0, reason: '$line');
        expect(editor.layout.scrollWidth, width - 9 * 12);
        if (line == 5) editor.dispose();
      }
    });

    test('leaves it when someone else scrolls meanwhile', () {
      editor = TestEditor(
        _numbered(100, (_) => 'x' * 200),
        height: 480,
        hasOnlyLines: true,
      );
      editor.prepare();
      select(5, 150);
      expect(editor.layout.currentScrollLeft, 0);
      // It needs a picture, although it has not scrolled down.
      expect(editor.lines.shouldRender, isTrue);
      editor.layout.setScrollPosition(.immediate, scrollLeft: 7);
      editor.prepare();
      expect(editor.layout.currentScrollLeft, 7);
    });

    test('leaves it only when someone scrolls away from the way there', () {
      for (final (top, isReached) in [
        (479.0, false),
        (480.0, true),
        (840.0, true),
        (841.0, false),
      ]) {
        editor = TestEditor(
          _numbered(200, (_) => 'x' * 200),
          hasOnlyLines: true,
        );
        editor.layout.setScrollPosition(.immediate, scrollTop: 480);
        editor.prepare();
        // To the line 41, with five lines above it: 840
        editor.lines.handleEvents([
          const ViewRevealRangeRequestEvent(
            Range(41, 150, 41, 150),
            source: 'api',
            isMinimal: false,
            verticalType: .top,
            revealsHorizontally: true,
            scrollType: .smooth,
          ),
        ]);
        editor.layout.setScrollPosition(.immediate, scrollTop: 700);
        editor.layout.setScrollPosition(.immediate, scrollTop: top);
        editor.layout.setScrollPosition(.immediate, scrollTop: 800);
        editor.prepare();
        expect(
          editor.layout.futureViewport.left,
          isReached ? greaterThan(0) : 0,
          reason: '$top',
        );
        if (top != 841) editor.dispose();
      }
    });

    test('goes to the start for a range of several lines', () {
      editor = TestEditor(
        _numbered(100, (_) => 'x' * 200),
        height: 480,
        hasOnlyLines: true,
      );
      editor.prepare();
      editor.layout.setScrollPosition(.immediate, scrollLeft: 70);
      editor.viewModel.revealRange(
        'api',
        const Range(2, 100, 3, 100),
        scrollType: .immediate,
      );
      editor.prepare();
      expect(editor.layout.currentScrollLeft, 0);
    });
  });

  group('the look', () {
    test('gives the selected text its color in high contrast', () async {
      editor = TestEditor('xx', type: .highContrastLight, hasOnlyLines: true);
      const first = Rect.fromLTWH(0, 0, 12, _kLineHeight);
      Color darkest(TestPicture picture) => [
        for (var y = 0; y < 24; y++)
          for (var x = 0; x < 12; x++) picture.colorAt(x, y),
      ].reduce((a, b) => a.a >= b.a ? a : b);

      final before = await editor.draw();
      expect(before.inkIn(first), isNotNull);
      editor.viewModel.setSelections('api', const [Selection(1, 1, 1, 2)]);
      final after = await editor.draw();
      expect(darkest(after), isNot(darkest(before)));
    });

    test('shows the selected white space if the user wants that', () async {
      editor = TestEditor('x x x', hasOnlyLines: true);
      const space = Rect.fromLTWH(12, 0, 12, _kLineHeight);
      await editor.draw();
      editor.viewModel.setSelections('api', const [Selection(1, 1, 1, 4)]);
      expect(editor.lines.shouldRender, isFalse);

      editor.configuration.updateOptions(
        EditorOptions(
          renderWhitespace: .selection,
          experimentalWhitespaceRendering: .off,
        ),
      );
      expect((await editor.draw()).inkIn(space), isNotNull);
      editor.viewModel.setSelections('api', const [Selection(1, 1, 1, 2)]);
      expect((await editor.draw()).inkIn(space), isNull);
    });

    test('shows the white space of a selection over several lines', () async {
      editor = TestEditor(
        List.filled(5, 'x x x').join('\n'),
        options: EditorOptions(
          renderWhitespace: .selection,
          experimentalWhitespaceRendering: .off,
        ),
        hasOnlyLines: true,
      );
      editor.viewModel.setSelections('api', const [Selection(2, 3, 4, 3)]);
      final picture = await editor.draw();
      bool isShown(int row, int column) =>
          picture.inkIn(
            Rect.fromLTWH(column * 12, row * _kLineHeight, 12, _kLineHeight),
          ) !=
          null;
      expect(
        [for (var row = 0; row < 5; row++) (isShown(row, 1), isShown(row, 3))],
        [
          (false, false),
          (false, true),
          (true, true),
          (true, false),
          (false, false),
        ],
      );
    });

    test('asks the engine for places if the user does not trust the font', () {
      // It says that its characters are as wide, but they are not that wide.
      editor = TestEditor(
        'xxx',
        readWidths: (font, requests) => [
          for (final request in requests) 10.0 * request.text.length,
        ],
        hasOnlyLines: true,
      );
      editor.prepare();
      expect(leftOf(1, 4), 30);
      editor.configuration.updateOptions(
        EditorOptions(disableMonospaceOptimizations: true),
      );
      editor.prepare();
      expect(leftOf(1, 4), 36);
    });

    test('gives a full-width character two cells if the user wants that', () {
      editor = TestEditor('\uff4dx', hasOnlyLines: true);
      editor.configuration.updateOptions(
        EditorOptions(fullwidthCharacterWidth: .twoCells),
      );
      editor.prepare();
      expect(leftOf(1, 2), 24);
    });

    test('marks a control character', () async {
      editor = TestEditor('a\u0007b', hasOnlyLines: true);
      final picture = await editor.draw();
      expect(picture.colorAt(13, 12), const Color(0xFF960000));
      expect(picture.colorAt(30, 1).a, 0);
    });
  });
}
