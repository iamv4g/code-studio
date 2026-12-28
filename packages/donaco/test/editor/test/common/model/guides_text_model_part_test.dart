import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_guides.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_text_model.dart';

/// The active guide by the [levels] of all lines, step by step.
ActiveIndentGuideInfo _findActive(
  List<int> levels,
  int cursor,
  int first,
  int last,
) {
  int levelOf(int line) => levels.elementAtOrNull(line - 1) ?? -1;
  first = math.max(1, math.min(first, cursor - 1));
  last = math.min(levels.length, math.max(last, cursor + 1));
  final indent = levelOf(cursor);
  final (from, level) = levelOf(cursor + 1) == indent + 1
      ? (cursor + 1, indent + 1)
      : cursor > 1 && levelOf(cursor - 1) == indent + 1
      ? (cursor - 1, indent + 1)
      : (cursor, indent);
  var start = from, end = from;
  if (level > 0) {
    while (start > first && levelOf(start - 1) >= level) {
      start--;
    }
    while (end < last && levelOf(end + 1) >= level) {
      end++;
    }
  }
  return _active(start, end, level);
}

// These are our own tests, for what the tests of upstream do not look at.
void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();
  late TestLanguageConfigurationService languages;

  setUp(() {
    languages = store.add(TestLanguageConfigurationService());
    for (final offSide in [false, true]) {
      store.add(
        languages.register(
          offSide ? 'offSide' : 'test',
          LanguageConfiguration(
            brackets: const [
              (open: '{', close: '}'),
              (open: '(', close: ')'),
              (open: 'begin', close: 'end'),
            ],
            folding: .new(offSide: offSide),
          ),
        ),
      );
    }
  });

  TextModel create(
    String text, {
    String languageId = 'test',
    int tabSize = 2,
  }) => store.add(
    createTextModel(
      text,
      languageId: languageId,
      languageConfigurationService: languages,
    ),
  )..updateOptions(tabSize: tabSize, indentSize: const .new(2));

  group('The guides of the indentation', () {
    test('of blank lines depend on the language', () {
      const text = 'a\n  b\n\n    c\n\n\nd\n\n';
      expect(create(text).guides.getLinesIndentGuides(1, 9), [
        0,
        1,
        2,
        2,
        1,
        1,
        0,
        0,
        0,
      ]);
      expect(
        create(text, languageId: 'offSide').guides.getLinesIndentGuides(1, 9),
        [0, 1, 2, 2, 0, 0, 0, 0, 0],
      );
      expect(create(text).guides.getLinesIndentGuides(5, 6), [1, 1]);
    });

    test('count a part of an indentation', () {
      expect(create('   a\n\t b').guides.getLinesIndentGuides(1, 2), [2, 2]);
    });

    test('of a blank line count only whole indentations around it', () {
      expect(create('   a\n\n      b').guides.getLinesIndentGuides(2, 2), [2]);
      expect(create('      b\n\n   a').guides.getLinesIndentGuides(2, 2), [2]);
    });

    test('of blank lines at the start and the end of the text are none', () {
      expect(create('\n  a\n\n').guides.getLinesIndentGuides(1, 4), [
        0,
        1,
        0,
        0,
      ]);
    });

    test('do not depend on the size of a tab', () {
      for (final text in ['    a\n\n      b', '      b\n\n    a']) {
        final model = create(text, tabSize: 8);
        expect(model.guides.getLinesIndentGuides(2, 2), [3], reason: text);
      }
    });

    test('have an active one of a block only one level deeper', () {
      expect(
        create('a\n      b').guides.getActiveIndentGuide(1, 1, 2),
        _active(1, 1, 0),
      );
      expect(
        create('      b\na').guides.getActiveIndentGuide(2, 1, 2),
        _active(2, 2, 0),
      );
    });

    test('throw for a line outside of the text', () {
      final guides = create('a\nb').guides;
      final throws = throwsA(isA<BugIndicatingError>());
      for (final line in [0, 3]) {
        expect(() => guides.getLinesIndentGuides(line, 2), throws);
        expect(() => guides.getLinesIndentGuides(1, line), throws);
        expect(() => guides.getActiveIndentGuide(line, 1, 2), throws);
      }
    });

    test('throw after the model is gone', () {
      final model = create('a');
      final guides = model.guides;
      model.dispose();
      expect(() => guides.getLinesIndentGuides(1, 1), throwsA(anything));
      expect(() => guides.getActiveIndentGuide(1, 1, 1), throwsA(anything));
    });

    test('end at the range that was asked for, or a line next to it', () {
      final guides = create('a\n${'  b\n' * 8}c').guides;
      expect(guides.getActiveIndentGuide(5, 1, 10), _active(2, 9, 1));
      expect(guides.getActiveIndentGuide(5, 4, 7), _active(4, 7, 1));
      expect(guides.getActiveIndentGuide(5, 5, 5), _active(4, 6, 1));
      expect(guides.getActiveIndentGuide(5, 8, 2), _active(4, 6, 1));
      // The first line of a block, and the line behind it
      expect(guides.getActiveIndentGuide(1, 1, 4), _active(2, 4, 1));
      expect(guides.getActiveIndentGuide(10, 6, 10), _active(6, 9, 1));
    });

    test('go 50000 lines far', () {
      final guides = create('  b\n' * 110000).guides;
      expect(
        guides.getActiveIndentGuide(55000, 1, 110000),
        _active(5000, 105000, 1),
      );
    });
  });

  group('The block around the cursor', () {
    test('is the one that begins or ends beside it, also at the ends', () {
      final guides = create('  a\nb\n  c').guides;
      expect(guides.getActiveIndentGuide(2, 1, 3), _active(3, 3, 1));
      final ends = create('  a\nb').guides;
      expect(ends.getActiveIndentGuide(2, 1, 2), _active(1, 1, 1));
    });

    test('is followed only as far as somebody asks', () {
      final model = _ReadModel(
        ['a', ...List.filled(8000, '  b'), 'c'].join('\n'),
        languages,
      );
      store.add(model);
      List<int> read(int first, int last, ActiveIndentGuideInfo expected) {
        model.readLines.clear();
        expect(model.guides.getActiveIndentGuide(10, first, last), expected);
        return [...model.readLines];
      }

      read(1, 5000, _active(2, 5000, 1));
      expect(read(4000, 4040, _active(9, 4040, 1)), isEmpty);
      expect(read(5000, 5003, _active(9, 5003, 1)), [5001, 5002, 5003]);
      expect(read(1, 20, _active(2, 20, 1)), isEmpty);
      // Where it ends is found once.
      read(8000, 8002, _active(9, 8001, 1));
      model.guides.getLinesIndentGuides(1, 1);
      expect(read(8000, 8002, _active(9, 8001, 1)), isEmpty);
      expect(read(1, 8002, _active(2, 8001, 1)), isEmpty);
    });

    test('is what the levels of the lines say, whatever was asked before', () {
      final random = math.Random(7);
      const lines = ['a', '  b', '  b', '    c', '    c', '      d', '', ''];
      for (var run = 0; run < 60; run++) {
        final text = [
          for (var i = 0; i < 30; i++) lines[random.nextInt(lines.length)],
        ].join('\n');
        final model = create(text);
        final levels = create(text).guides.getLinesIndentGuides(1, 30);
        for (var cursor = 1; cursor <= 30; cursor++) {
          for (var i = 0; i < 4; i++) {
            final first = 1 + random.nextInt(30);
            final last = math.min(30, first + random.nextInt(12));
            expect(
              model.guides.getActiveIndentGuide(cursor, first, last),
              _findActive(levels, cursor, first, last),
            );
          }
        }
      }
    });

    test('is found again when somebody sets an old version', () {
      final model = create('a\n    b\n    c\n    d\ne');
      final version = model.versionId;
      ActiveIndentGuideInfo find() =>
          model.guides.getActiveIndentGuide(3, 1, 5);
      expect(find(), _active(2, 4, 2));
      model
        ..applyEdits(const [.new(range: Range(4, 1, 4, 5), text: null)])
        ..overwriteVersionId(version);
      expect(find(), _active(2, 3, 2));
    });

    test('is found again when anything that decides it changes', () {
      final model = create('a\n    b\n\nc');
      ActiveIndentGuideInfo find() =>
          model.guides.getActiveIndentGuide(2, 1, 4);
      expect(find(), _active(2, 2, 2));
      model.updateOptions(indentSize: const .new(4));
      expect(find(), _active(2, 3, 1));
      model.setLanguage('offSide');
      expect(find(), _active(2, 2, 1));
      model.applyEdits(const [
        .new(range: Range(3, 1, 3, 1), text: '\t'),
        .new(range: Range(4, 1, 4, 1), text: '\t'),
      ]);
      // A tab of 2 columns is a part of an indentation, one of 8 has two of them.
      expect(find(), _active(2, 4, 1));
      model.updateOptions(tabSize: 8);
      expect(find(), _active(3, 4, 2));
    });
  });

  group('What is kept of the indentations', () {
    test('is what a new model finds', () {
      final random = math.Random(5);
      const parts = ['  ', '    ', '\t', '\n', '\n', '\n  ', 'a', '\n    b'];
      String text(int count) =>
          [for (var i = 0; i < count; i++) parts[random.nextInt(parts.length)]]
              .join();
      for (var run = 0; run < 40; run++) {
        // Some are longer than what is kept.
        final size = run % 8 == 0 ? 9000 : 60;
        final model = create(text(size));
        Position place() =>
            model.getPositionAt(random.nextInt(model.getValueLength() + 1));
        for (var step = 0; step < 25; step++) {
          switch (random.nextInt(12)) {
            case 0:
              model.undo();
            case 1:
              model.redo();
            case 2:
              model.updateOptions(tabSize: 1 + random.nextInt(8));
            case 3:
              model.setEol(random.nextBool() ? .crlf : .lf);
            case 4 when random.nextInt(4) == 0:
              model.setValue(text(size));
            case 5 when random.nextInt(4) == 0:
              // All lines of a text get longer, from the last one to the first.
              model.pushEditOperations(null, [
                for (var line = 1; line <= model.lineCount; line++)
                  .new(range: Range(line, 1, line, 1), text: text(1)),
              ], (_) => null);
            case _:
              // One edit, or two that do not touch.
              final offsets = [
                for (var i = 0; i < 4; i++)
                  random.nextInt(model.getValueLength() + 1),
              ]..sort();
              final [a, b, c, d] = [...offsets.map(model.getPositionAt)];
              model.pushEditOperations(null, [
                if (random.nextBool())
                  .new(range: Range.fromPositions(a, a), text: text(3))
                else if (a.isBefore(b) && b.isBefore(c))
                  .new(range: Range.fromPositions(a, b), text: text(6)),
                if (b.isBefore(c))
                  .new(
                    range: Range.fromPositions(c, size > 100 ? c : d),
                    text: text(random.nextInt(4)),
                  ),
              ], (_) => null);
          }
          final fresh = create(
            model.getValue(),
            tabSize: model.options.tabSize,
          );
          final first = place().lineNumber;
          final last = math.min(first + random.nextInt(60), model.lineCount);
          final cursor = random.nextBool() ? first : place().lineNumber;
          expect(
            model.guides.getLinesIndentGuides(first, last),
            fresh.guides.getLinesIndentGuides(first, last),
          );
          expect(
            model.guides.getActiveIndentGuide(cursor, first, last),
            fresh.guides.getActiveIndentGuide(cursor, first, last),
          );
        }
      }
    });

    test('is asked for before others hear of the change, too', () {
      final model = create('a\n  b\n    c');
      final found = <List<int>>[];
      List<int> guides() => model.guides.getLinesIndentGuides(1, 3);
      expect(guides(), [0, 1, 2]);
      store.add(model.onDidChangeContent.listen((_) => found.add(guides())));
      model
        ..pushEditOperations(null, const [
          .new(range: Range(3, 1, 3, 5), text: null),
        ], (_) => null)
        ..undo();
      expect(found, [
        [0, 1, 0],
        [0, 1, 2],
      ]);
    });

    test('leaves only the changed lines to be read again', () {
      final model = _ReadModel(List.filled(100, '    a').join('\n'), languages);
      store.add(model);
      int countReads() {
        model.readLines.clear();
        model.guides
          ..getLinesIndentGuides(40, 80)
          ..getActiveIndentGuide(60, 40, 80);
        return model.readLines.length;
      }

      void edit(Range range, String text) =>
          model.applyEdits([.new(range: range, text: text)]);

      expect(countReads(), 41);
      expect(countReads(), 0);
      edit(const Range(50, 5, 50, 5), 'b');
      expect(countReads(), 1);
      expect(model.readLines, [50]);
      // Below, above, and lines that come and go
      edit(const Range(90, 1, 90, 1), '\n');
      expect(countReads(), 0);
      edit(const Range(10, 1, 10, 1), '    x\n    y\n');
      expect(countReads(), 2);
      expect(model.readLines, unorderedEquals([40, 41]));
      edit(const Range(50, 1, 52, 1), '');
      expect(countReads(), 1);
      expect(model.readLines, [50]);
      model.updateOptions(tabSize: 3);
      expect(countReads(), 41);
      model.setValue(List.filled(100, 'a').join('\n'));
      expect(countReads(), 41);
    });

    test('goes on beside an edit at its edges', () {
      final model = _ReadModel('    a\n    b\n    c\n    d\n    e', languages);
      store.add(model);
      List<int> read(int from, int to) {
        model.readLines.clear();
        expect(
          model.guides.getLinesIndentGuides(from, to),
          List.filled(to - from + 1, 1),
        );
        return model.readLines;
      }

      void edit(Range range, String text) =>
          model.applyEdits([.new(range: range, text: text)]);

      expect(read(2, 3), [2, 3]);
      edit(const Range(4, 5, 4, 5), 'x');
      expect(read(2, 3), isEmpty, reason: 'behind the last line');
      edit(const Range(2, 6, 2, 6), '\n    x');
      expect(read(2, 4), [2, 3], reason: 'a line more behind the first one');
      edit(const Range(3, 6, 4, 6), '');
      expect(read(2, 3), [3], reason: 'the last line joins the one above');
    });

    test('is that of 2000 lines and no more', () {
      final model = _ReadModel(List.filled(9000, '  a').join('\n'), languages);
      store.add(model);
      List<int> read(int lineNumber, [int? last]) {
        model.readLines.clear();
        model.guides.getLinesIndentGuides(lineNumber, last ?? lineNumber);
        return [...model.readLines];
      }

      // From the first line to the last one are 2000 lines.
      read(1000);
      read(2999);
      expect(read(1000), isEmpty);
      read(3000);
      expect(read(1000), [1000]);
      read(3000);
      read(2000);
      read(1001);
      expect(read(3000), isEmpty);
      read(1000);
      expect(read(3000), [3000]);

      // Lines that come in between count too.
      void insert(String text) => model.applyEdits([
        .new(range: const Range(5500, 1, 5500, 1), text: text),
      ]);
      read(5000, 6998);
      insert('  b\n');
      expect(read(5000), isEmpty);
      insert('  b\n');
      expect(read(5000), [5000]);
      read(5000, 6998);
      insert('  b\n  b\n');
      expect(read(5000), [5000]);

      // There is room for no more above than what is left of them.
      read(5000, 6499);
      read(4999);
      read(4000);
      expect(read(6499), [6499]);
      // Or of the text.
      model.setValue(List.filled(9000, '  b').join('\n'));
      read(100, 1599);
      read(99);
      read(2000);
      expect(read(99), isEmpty);
    });

    test('goes by the rules of another language at once', () {
      final model = create('a\n  b\n\nc');
      expect(model.guides.getLinesIndentGuides(1, 4), [0, 1, 1, 0]);
      model.setLanguage('offSide');
      expect(model.guides.getLinesIndentGuides(1, 4), [0, 1, 0, 0]);
    });
  });

  group('The guides of brackets', () {
    /// The guides of all lines: `visible column|column class`, with the end of
    /// a horizontal line, and the columns for wrapped lines.
    List<String> show(
      TextModel model, {
      Position? active,
      bool includeInactive = true,
      HorizontalGuidesState horizontalGuides = .enabled,
      bool highlightActive = true,
      int first = 1,
      int? last,
    }) => [
      for (final guides in model.guides.getLinesBracketGuides(
        first,
        last ?? model.lineCount,
        active,
        BracketGuideOptions(
          includeInactive: includeInactive,
          horizontalGuides: horizontalGuides,
          highlightActive: highlightActive,
        ),
      ))
        [
          for (final guide in guides)
            [
              '${guide.visibleColumn ?? '@${guide.column}'}',
              guide.className.split('lvl-').last,
              if (guide.horizontalLine case final line?)
                '${line.top ? 'top' : 'bottom'} ${line.endColumn}',
              if (guide.forWrappedLinesAfterColumn case final column?)
                'after $column',
              if (guide.forWrappedLinesBeforeOrAtColumn case final column?)
                'before $column',
            ].join(' '),
        ].join(', '),
    ];

    test('go from the opening to the closing line', () {
      final model = create('a {\n  b(\n    c)\n}');
      expect(show(model), [
        '1 0 after 3, 1 0 bottom 3',
        '1 0, 4 1 after 4',
        '1 0, 4 1 before 6, 4 1 bottom 6',
        '',
      ]);
      expect(show(model, horizontalGuides: .disabled), [
        '1 0 after 3',
        '1 0, 4 1 after 4',
        '1 0, 4 1 before 6',
        '',
      ]);
      expect(show(model, first: 2, last: 2), ['1 0, 4 1 after 4']);
    });

    // Upstream has no guide in the last line that was asked for, so that the
    // line above a folded region and a wrapped line at the bottom of the window
    // have none.
    test('go on in the last line that was asked for', () {
      final model = create('{\n  {\n    x\n    y\n  }\n  z }');
      List<String> to(int last) =>
          show(model, last: last, horizontalGuides: .disabled);
      const all = [
        '1 0 after 1',
        '1 0, 3 1 after 3',
        '1 0, 3 1',
        '1 0, 3 1',
        '1 0',
        '1 0 before 5',
      ];
      for (var last = 1; last <= 6; last++) {
        expect(to(last), all.take(last), reason: 'up to line $last');
      }
      // Without a text before it the closing bracket is where the guide ends.
      expect(show(create('{\nx\n}'), last: 3).last, isEmpty);
    });

    test('are a line between the brackets of one line', () {
      final model = create('  (a)');
      expect(show(model), ['@4 0 bottom 5']);
      expect(show(model, horizontalGuides: .enabledForActive), ['']);
      expect(
        show(
          model,
          horizontalGuides: .enabledForActive,
          active: const Position(1, 4),
        ),
        ['@4 0 indent-active bottom 5'],
      );
    });

    test('start after a bracket of several characters', () {
      expect(show(create('begin x end')), ['@6 0 bottom 9']);
    });

    test('leave out a pair that nothing closes', () {
      expect(show(create('(\n{\n}')), ['', '1 1 after 1', '']);
    });

    test('are sorted, those within one line first', () {
      expect(show(create('{\n(a)\n}'))[1], '@2 1 bottom 3, 1 0');
      expect(
        show(create('{\n(a)(b)\n}'))[1],
        '@2 1 bottom 3, @5 1 bottom 6, 1 0',
      );
      expect(
        show(create('{\n${'(a)' * 40}\n}'))[1],
        [
          for (var i = 0; i < 40; i++) '@${3 * i + 2} 1 bottom ${3 * i + 3}',
          '1 0',
        ].join(', '),
      );
    });

    test('are at the column where a tab ends', () {
      expect(show(create('\t{\n\tx\n\t}', tabSize: 4)), [
        '5 0 after 2',
        '5 0',
        '',
      ]);
    });

    test('have none that is active when the cursor is at the end', () {
      for (final (position, isActive) in const [
        (Position(1, 1), false),
        (Position(1, 2), true),
        (Position(2, 1), true),
        (Position(2, 2), false),
      ]) {
        expect(
          show(create('{\n}'), active: position).first,
          isActive ? '1 0 indent-active after 1' : '1 0 after 1',
          reason: '$position',
        );
      }
    });

    test('have one that is active, also outside of the lines', () {
      final model = create('{\n  {\n    x\n  }\n  {\n  }\n}');
      const inInner = Position(3, 1);
      expect(show(model, active: inInner, horizontalGuides: .disabled), [
        '1 0 after 1',
        '1 0, 3 1 indent-active after 3',
        '1 0, 3 1 indent-active',
        '1 0',
        '1 0, 3 1 after 3',
        '1 0',
        '',
      ]);
      expect(
        show(
          model,
          active: inInner,
          includeInactive: false,
          highlightActive: false,
          horizontalGuides: .disabled,
        ),
        ['', '3 1 after 3', '3 1', '', '', '', ''],
      );
      // The cursor is in a pair that ends before these lines.
      expect(
        show(model, active: inInner, first: 5, last: 6, includeInactive: false),
        ['', ''],
      );
      expect(
        show(
          model,
          active: const Position(1, 2),
          first: 5,
          last: 6,
          includeInactive: false,
        ),
        ['1 0 indent-active', '1 0 indent-active'],
      );
    });

    test('are left of the text between the brackets', () {
      final model = create('    {\n  x\n    }');
      expect(show(model), ['3 0 after 5, 3 0 bottom 5', '3 0', '3 0 top 5']);
    });

    test('have the color of all pairs around or of the equal ones', () {
      final model = create('(\n{\n}\n)');
      List<String> levels() => show(model, horizontalGuides: .disabled);
      expect(levels()[1], '1 0, 1 1 after 1');
      model.updateOptions(
        bracketColorizationOptions: const (
          enabled: true,
          independentColorPoolPerBracketType: true,
        ),
      );
      expect(levels()[1], '1 0, 1 0 after 1');
    });

    test('repeat their colors', () {
      IndentGuide guide(int level, {bool isActive = false}) => IndentGuide(
        visibleColumn: 1,
        column: null,
        level: level,
        isActive: isActive,
        horizontalLine: null,
        forWrappedLinesAfterColumn: null,
        forWrappedLinesBeforeOrAtColumn: null,
      );
      expect(guide(29).className, 'bracket-indent-guide lvl-29');
      expect(
        guide(30, isActive: true).className,
        'bracket-indent-guide lvl-0 indent-active',
      );
    });
  });
}

ActiveIndentGuideInfo _active(int start, int end, int indent) =>
    (startLineNumber: start, endLineNumber: end, indent: indent);

/// Notes the lines whose text is asked for.
class _ReadModel(String text, ILanguageConfigurationService languages)
    extends TextModel {
  this
    : super(
        source: createTextBufferFactory(text),
        languageId: 'test',
        creationOptions: kDefaultTextModelCreationOptions,
        undoRedoService: createTestUndoRedoService(),
        languageService: TestLanguageService(),
        languageConfigurationService: languages,
      );

  final List<int> readLines = [];

  @override
  String getLineContent(int lineNumber) {
    readLines.add(lineNumber);
    return super.getLineContent(lineNumber);
  }
}
