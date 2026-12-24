import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model/guides_text_model_part.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_guides.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_text_model.dart';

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
            brackets: const [(open: '{', close: '}'), (open: '(', close: ')')],
            folding: .new(offSide: offSide),
          ),
        ),
      );
    }
  });

  TextModel create(String text, {String languageId = 'test'}) => store.add(
    createTextModel(
      text,
      languageId: languageId,
      languageConfigurationService: languages,
    ),
  )..updateOptions(tabSize: 2, indentSize: const .new(2));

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
      expect(getBracketGuideClassName(29), 'bracket-indent-guide lvl-29');
      expect(getBracketGuideClassName(30), 'bracket-indent-guide lvl-0');
      expect(kActiveBracketGuideClassName, 'indent-active');
    });
  });
}

ActiveIndentGuideInfo _active(int start, int end, int indent) =>
    (startLineNumber: start, endLineNumber: end, indent: indent);
