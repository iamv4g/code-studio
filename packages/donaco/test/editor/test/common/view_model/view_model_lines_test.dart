// Not in upstream, whose tests of these lines are in
// model_line_projection_test.dart.
import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/text_model_guides.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_model_lines.dart';
import 'package:test/test.dart';

import '../modes/test_language_configuration_service.dart';
import '../test_font_info.dart';
import '../test_text_model.dart';

WrappingSettings _wrapAt(
  int column, {
  WrappingStrategy wrappingStrategy = .simple,
  WrappingIndent wrappingIndent = .none,
  WordBreak wordBreak = .normal,
  bool wrapOnEscapedLineFeeds = false,
  bool useTwoCellFullwidthCharacters = false,
  int lineHeight = 19,
}) => WrappingSettings(
  fontInfo: createTestFontInfo(lineHeight: lineHeight),
  wrappingStrategy: wrappingStrategy,
  wrappingColumn: column,
  wrappingIndent: wrappingIndent,
  wordBreak: wordBreak,
  wrapOnEscapedLineFeeds: wrapOnEscapedLineFeeds,
  useTwoCellFullwidthCharacters: useTwoCellFullwidthCharacters,
);

TextModel _createModel(String text) {
  final configurations = TestLanguageConfigurationService();
  addTearDown(configurations.dispose);
  addTearDown(
    configurations
        .register(
          'plaintext',
          const LanguageConfiguration(
            brackets: [(open: '{', close: '}'), (open: '[', close: ']')],
          ),
        )
        .dispose,
  );
  final model = createTextModel(
    text,
    languageConfigurationService: configurations,
  );
  addTearDown(model.dispose);
  return model;
}

class _Factory(final MonospaceLineBreaksComputerFactory _factory)
    implements ILineBreaksComputerFactory {
  int count = 0;

  @override
  ILineBreaksComputer createLineBreaksComputer(
    ILineBreaksComputerContext context, {
    required FontInfo fontInfo,
    required int tabSize,
    required int wrappingColumn,
    required WrappingIndent wrappingIndent,
    required WordBreak wordBreak,
    required bool wrapOnEscapedLineFeeds,
    required bool useTwoCellFullwidthCharacters,
  }) {
    count++;
    return _factory.createLineBreaksComputer(
      context,
      fontInfo: fontInfo,
      tabSize: tabSize,
      wrappingColumn: wrappingColumn,
      wrappingIndent: wrappingIndent,
      wordBreak: wordBreak,
      wrapOnEscapedLineFeeds: wrapOnEscapedLineFeeds,
      useTwoCellFullwidthCharacters: useTwoCellFullwidthCharacters,
    );
  }
}

_Factory _createFactory() => _Factory(
  MonospaceLineBreaksComputerFactory(
    breakBeforeCharacters:
        EditorOption.wordWrapBreakBeforeCharacters.defaultValue,
    breakAfterCharacters:
        EditorOption.wordWrapBreakAfterCharacters.defaultValue,
  ),
);

ViewModelLinesFromProjectedModel _createLines(
  TextModel model, {
  WrappingSettings? wrapping,
  ILineBreaksComputerFactory? advanced,
  ILineBreaksComputerFactory? simple,
}) {
  final lines = ViewModelLinesFromProjectedModel(
    editorId: 1,
    model: model,
    advancedLineBreaksComputerFactory: advanced ?? _createFactory(),
    simpleLineBreaksComputerFactory: simple ?? _createFactory(),
    tabSize: model.options.tabSize,
    wrapping: wrapping ?? _wrapAt(-1),
  );
  addTearDown(lines.dispose);
  return lines;
}

List<String> _contents(IViewModelLines lines) => [
  for (var line = 1; line <= lines.viewLineCount; line++)
    lines.getViewLineContent(line),
];

/// The number of the line in the text for each line of the view.
List<int> _visibleLines(ViewModelLinesFromProjectedModel lines) => [
  for (var line = 1; line <= lines.viewLineCount; line++)
    lines.convertViewPositionToModelPosition(Position(line, 1)).lineNumber,
];

/// Tells [lines] of all edits of [model], as the view model does.
void _tellOfEdits(TextModel model, IViewModelLines lines) {
  final viewModel = _ViewModel(lines);
  model.registerViewModel(viewModel);
  addTearDown(() => model.unregisterViewModel(viewModel));
}

class _ViewModel(final IViewModelLines _lines) implements IViewModel {
  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {}

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    event as InternalModelContentChangeEvent;
    final ModelRawContentChangedEvent(:changes, :versionId) =
        event.rawContentChangedEvent;
    for (final change in changes) {
      switch (change) {
        case ModelRawFlush():
          _lines.onModelFlushed();
        case ModelRawLinesDeleted(:final fromLineNumber, :final toLineNumber):
          _lines.onModelLinesDeleted(versionId, fromLineNumber, toLineNumber);
        case ModelRawLinesInserted(
          :final fromLineNumber,
          :final toLineNumber,
          :final fromLineNumberPostEdit,
          :final toLineNumberPostEdit,
        ):
          _lines.onModelLinesInserted(
            versionId,
            fromLineNumber,
            toLineNumber,
            _breaks(_lines, fromLineNumberPostEdit, toLineNumberPostEdit),
          );
        case ModelRawLineChanged(:final lineNumber, :final lineNumberPostEdit):
          _lines.onModelLineChanged(
            versionId,
            lineNumber,
            _breaks(_lines, lineNumberPostEdit, lineNumberPostEdit).single,
          );
        case ModelRawEolChanged():
      }
    }
    _lines.acceptVersionId(versionId);
  }
}

/// The breaks of the lines from [from] to [to] of the text as it is now.
List<ModelLineProjectionData?> _breaks(
  IViewModelLines lines,
  int from,
  int to,
) {
  final computer = lines.createLineBreaksComputer();
  for (var line = from; line <= to; line++) {
    computer.addRequest(line, null);
  }
  return computer.finalize();
}

void main() {
  test('hidden lines are not in the view', () {
    final model = _createModel('1\n2\n3\n4\n5\n6');
    final lines = _createLines(model);
    expect(
      // Out of order, one after another and one inside of another
      lines.setHiddenAreas(const [
        Range(5, 1, 5, 1),
        Range(2, 1, 3, 1),
        Range(3, 1, 3, 1),
        Range(2, 1, 2, 1),
      ]),
      isTrue,
    );
    expect(_contents(lines), ['1', '4', '6']);
    expect(lines.getHiddenAreas(), const [
      Range(2, 1, 3, 1),
      Range(5, 1, 5, 1),
    ]);
    expect(
      lines.setHiddenAreas(const [Range(2, 1, 3, 1), Range(5, 1, 5, 1)]),
      isFalse,
    );
    expect(lines.setHiddenAreas(const [Range(4, 1, 5, 1)]), isTrue);
    expect(_contents(lines), ['1', '2', '3', '6']);
    expect(lines.setHiddenAreas(const []), isTrue);
    expect(lines.viewLineCount, 6);
  });

  test('beside hidden lines, decorations of one place are in the order of the numbers in their ids', () {
    final model = _createModel('1\n2\n3');
    final lines = _createLines(model)
      ..setHiddenAreas(const [Range(2, 1, 2, 1)]);
    // So many that their ids get another digit
    final ids = model.deltaDecorations(const [], [
      for (var i = 0; i < 120; i++)
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 2),
          options: ModelDecorationOptions.empty,
        ),
    ]);
    final found = lines.getDecorationsInRange(
      const Range(1, 1, 2, 2),
      ownerId: 0,
      filterOutValidation: false,
      filterFontDecorations: false,
      onlyMinimapDecorations: false,
      onlyMarginDecorations: false,
    );
    expect([
      for (final ModelDecoration(:id, :range) in found)
        if (range.startLineNumber == 1) id,
    ], ids);
  });

  test('all lines cannot be hidden', () {
    final model = _createModel('1\n2\n3');
    final lines = _createLines(model);
    const allLines = [Range(1, 1, 1, 1), Range(2, 1, 3, 1)];
    expect(lines.setHiddenAreas(allLines), isFalse);
    expect(lines.setHiddenAreas(const [Range(2, 1, 2, 1)]), isTrue);
    expect(lines.setHiddenAreas(allLines), isTrue);
    expect(_contents(lines), ['1', '2', '3']);
    expect(lines.getHiddenAreas(), isEmpty);
    expect(lines.setHiddenAreas(allLines), isFalse);
  });

  test('all lines cannot be hidden when the text has one more already', () {
    final model = _createModel('1\n2\n3');
    final lines = _createLines(model);
    model.applyEdits(const [
      SingleEditOperation(range: Range(3, 2, 3, 2), text: '\n4'),
    ]);
    expect(lines.setHiddenAreas(const [Range(1, 1, 3, 1)]), isTrue);
    expect(lines.viewLineCount, 3);
    expect(lines.getHiddenAreas(), isEmpty);
  });

  test(
    'hidden lines that an edit has moved are the same before it is told',
    () {
      final model = _createModel('1\n2\n3');
      final lines = _createLines(model)
        ..setHiddenAreas(const [Range(2, 1, 3, 1)]);
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 1, 1, 1), text: 'new\n'),
      ]);
      expect(lines.setHiddenAreas(const [Range(3, 1, 4, 1)]), isFalse);
      expect(lines.viewLineCount, 1);
    },
  );

  test('a line is left when the others have been deleted', () {
    final model = _createModel('1\n2\n3');
    final lines = _createLines(model)
      ..setHiddenAreas(const [Range(2, 1, 3, 1)]);
    lines
      ..onModelLinesDeleted(model.versionId + 1, 1, 1)
      ..acceptVersionId(model.versionId + 1);
    expect(lines.viewLineCount, 1);
    expect(lines.modelPositionIsVisible(const Position(1, 1)), isTrue);
    expect(lines.modelPositionIsVisible(const Position(2, 1)), isFalse);
  });

  test('a place in hidden lines is at the visible line above or below', () {
    final model = _createModel('first\n2\n3\nfourth\n5');
    final lines = _createLines(model);
    Position convert(int line, {bool below = false, bool zero = false}) =>
        lines.convertModelPositionToViewPosition(
          Position(line, 1),
          belowHiddenRanges: below,
          allowZeroLineNumber: zero,
        );
    lines.setHiddenAreas(const [Range(2, 1, 3, 1), Range(5, 1, 5, 1)]);
    expect(convert(3), const Position(1, 6));
    expect(convert(2, below: true), const Position(2, 1));
    // Upstream runs past the end of its lines here.
    expect(convert(5, below: true), const Position(2, 7));

    lines.setHiddenAreas(const [Range(1, 1, 2, 1)]);
    expect(convert(2), const Position(1, 1));
    expect(convert(2, zero: true), const Position(0, 1));
    expect(lines.getViewLineNumberOfModelPosition(2, 1), 1);
  });

  group('changes', () {
    test('of a line that is wrapped', () {
      final model = _createModel('ab\ncd ef\nx');
      final lines = _createLines(model, wrapping: _wrapAt(3));
      expect(_contents(lines), ['ab', 'cd ', 'ef', 'x']);

      Object? change(int line, String text) {
        model.applyEdits([
          SingleEditOperation(
            range: Range(line, 1, line, model.getLineMaxColumn(line)),
            text: text,
          ),
        ]);
        final ViewLineChange(
          :lineMappingChanged,
          :changed,
          :inserted,
          :deleted,
        ) = lines.onModelLineChanged(
          model.versionId,
          line,
          _breaks(lines, line, line).single,
        );
        lines.acceptVersionId(model.versionId);
        return (
          lineMappingChanged,
          changed: (changed?.fromLineNumber, changed?.count),
          inserted: (inserted?.fromLineNumber, inserted?.toLineNumber),
          deleted: (deleted?.fromLineNumber, deleted?.toLineNumber),
        );
      }

      expect(change(2, 'cd eg'), (
        false,
        changed: (2, 2),
        inserted: (null, null),
        deleted: (null, null),
      ));
      expect(change(2, 'ab cd ef gh'), (
        true,
        changed: (2, 2),
        inserted: (4, 5),
        deleted: (null, null),
      ));
      expect(change(2, 'a'), (
        true,
        changed: (2, 1),
        inserted: (null, null),
        deleted: (3, 5),
      ));
      expect(_contents(lines), ['ab', 'a', 'x']);
    });

    test('of a hidden line concern no line of the view', () {
      final model = _createModel('1\n2\n3');
      final lines = _createLines(model)
        ..setHiddenAreas(const [Range(2, 1, 2, 1)]);
      final change = lines.onModelLineChanged(null, 2, null);
      expect(change.lineMappingChanged, isFalse);
      expect(
        [change.changed, change.inserted, change.deleted],
        [null, null, null],
      );
      expect(lines.viewLineCount, 2);
    });

    test('add and remove lines', () {
      final model = _createModel('1\n2\n3\n4');
      final lines = _createLines(model)
        ..setHiddenAreas(const [Range(2, 1, 3, 1)]);
      final version = model.versionId + 1;

      (int, int) insert(int at) {
        final ViewLinesInsertedEvent(:fromLineNumber, :toLineNumber) = lines
            .onModelLinesInserted(version, at, at + 1, const [null, null])!;
        return (fromLineNumber, toLineNumber);
      }

      // In a hidden region they are hidden, too.
      expect(insert(3), (2, 1));
      expect(lines.viewLineCount, 2);
      // Upstream shows those behind the first line in any case.
      expect(insert(2), (2, 3));
      expect(insert(1), (1, 2));
      expect(lines.viewLineCount, 6);

      final event = lines.onModelLinesDeleted(version, 2, 4)!;
      expect((event.fromLineNumber, event.toLineNumber), (2, 4));
      expect(lines.viewLineCount, 3);
    });

    test('that the lines have seen already do nothing', () {
      final model = _createModel('1\n2');
      final lines = _createLines(model);
      final version = model.versionId;
      for (final seen in [version, null]) {
        expect(lines.onModelLinesDeleted(seen, 1, 1), isNull);
        expect(lines.onModelLinesInserted(seen, 1, 1, const [null]), isNull);
      }
      expect(lines.onModelLineChanged(version, 1, null).changed, isNull);
      // Without a version it is injected text, which is always new.
      expect(lines.onModelLineChanged(null, 1, null).changed, isNotNull);
      expect(lines.viewLineCount, 2);
    });
  });

  test('settings that are the same change nothing', () {
    final model = _createModel('ab cd');
    final lines = _createLines(model, wrapping: _wrapAt(3));
    expect(_wrapAt(3), _wrapAt(3));
    expect(_wrapAt(3).hashCode, _wrapAt(3).hashCode);
    expect(lines.setWrappingSettings(_wrapAt(3)), isFalse);
    expect(lines.setTabSize(4), isFalse);
    for (final other in [
      _wrapAt(4),
      _wrapAt(3, lineHeight: 20),
      _wrapAt(3, wrappingStrategy: .advanced),
      _wrapAt(3, wrappingIndent: .indent),
      _wrapAt(3, wordBreak: .keepAll),
      _wrapAt(3, wrapOnEscapedLineFeeds: true),
      _wrapAt(3, useTwoCellFullwidthCharacters: true),
    ]) {
      expect(other, isNot(_wrapAt(3)));
      expect(lines.setWrappingSettings(other), isTrue);
      expect(lines.setWrappingSettings(_wrapAt(3)), isTrue);
    }
    expect(lines.setWrappingSettings(_wrapAt(-1)), isTrue);
    expect(_contents(lines), ['ab cd']);
  });

  test('new settings keep hidden lines hidden', () {
    final model = _createModel('ab cd\n\tx y\nab cd');
    final lines = _createLines(model)
      ..setHiddenAreas(const [Range(1, 1, 1, 1)]);
    expect(lines.setWrappingSettings(_wrapAt(6)), isTrue);
    expect(_contents(lines), ['\tx ', 'y', 'ab cd']);
    expect(lines.setTabSize(1), isTrue);
    expect(_contents(lines), ['\tx y', 'ab cd']);

    lines.onModelFlushed();
    expect(_contents(lines), ['ab cd', '\tx y', 'ab cd']);
    expect(lines.getHiddenAreas(), isEmpty);
  });

  group('after an edit new settings keep the same lines hidden', () {
    const text =
        'a\nf {\n  x\n  y\nb\ng {\n  p\n  q\nc'
        '\nh {\n  r\n  s\nd';
    const regions = [Range(3, 1, 4, 1), Range(7, 1, 8, 1), Range(11, 1, 12, 1)];
    SingleEditOperation delete(Range range) =>
        SingleEditOperation(range: range, text: '');

    for (final (name, edits, visible) in [
      // As the formatter does. The regions begin behind the new text.
      (
        'when the start of a region moves behind column 1',
        [
          for (final line in [3, 4, 7, 8])
            SingleEditOperation(
              range: Range(line, 1, line, 3),
              text: '\t',
              forceMoveMarkers: true,
            ),
        ],
        [1, 2, 5, 6, 9, 10, 13],
      ),
      // Upstream shows the lines of the third one.
      (
        'when two regions are over each other',
        [delete(const Range(4, 1, 8, 2))],
        [1, 2, 5, 6, 9],
      ),
      // Upstream hides the line above.
      (
        'when a region is joined to the line above',
        [delete(const Range(2, 4, 4, 2))],
        [1, 2, 3, 4, 7, 8, 11],
      ),
      // Upstream hides 2 in the next two.
      (
        'when the line above goes with its region',
        [delete(const Range(2, 1, 5, 1))],
        [1, 2, 3, 6, 7, 10],
      ),
      (
        'when only the line above goes',
        [delete(const Range(2, 1, 3, 1))],
        [1, 2, 4, 5, 8, 9, 12],
      ),
      (
        'when the first line of the text goes',
        [delete(const Range(1, 1, 5, 1))],
        [1, 2, 5, 6, 9],
      ),
    ]) {
      test(name, () {
        final model = _createModel(text);
        final lines = _createLines(model)..setHiddenAreas(regions);
        _tellOfEdits(model, lines);
        expect(_visibleLines(lines), [1, 2, 5, 6, 9, 10, 13]);
        model.pushEditOperations(null, edits, (_) => null);
        expect(_visibleLines(lines), visible);
        expect(lines.setTabSize(1), isTrue);
        expect(_visibleLines(lines), visible);
        expect(lines.setWrappingSettings(_wrapAt(2)), isTrue);
        expect(_visibleLines(lines).toSet(), visible.toSet());

        model.undo();
        final undone = _visibleLines(lines).toSet();
        expect(lines.setTabSize(7), isTrue);
        expect(_visibleLines(lines).toSet(), undone);
      });
    }

    // Upstream leaves 4 hidden.
    test('until the same regions are set again', () {
      const regions = [Range(3, 1, 3, 1)];
      final model = _createModel('a\nf {\n  y\n}\ne');
      final lines = _createLines(model);
      _tellOfEdits(model, lines);
      expect(lines.setHiddenAreas(regions), isTrue);
      model
        ..pushEditOperations(null, const [
          SingleEditOperation(range: Range(2, 4, 4, 1), text: '  w\n'),
        ], (_) => null)
        ..undo();
      expect(lines.getHiddenAreas(), regions);
      expect(_visibleLines(lines), [1, 2, 5]);
      expect(lines.setHiddenAreas(regions), isTrue);
      expect(_visibleLines(lines), [1, 2, 4, 5]);
      expect(lines.setHiddenAreas(regions), isFalse);
    });

    test('whatever is edited', () {
      final random = math.Random(1);
      for (var run = 0; run < 300; run++) {
        final model = _createModel(
          [for (var i = 0; i < 12; i++) 'ab'].join('\n'),
        );
        final lines = _createLines(model);
        _tellOfEdits(model, lines);
        for (var step = 0; step < 6; step++) {
          final from = 1 + random.nextInt(model.lineCount);
          if (random.nextInt(3) == 0) {
            lines.setHiddenAreas([
              for (var line = from; line <= model.lineCount; line += 3)
                Range(line, 1, line + random.nextInt(2), 1),
            ]);
          } else if (random.nextInt(4) == 0) {
            model.undo();
          } else {
            model.pushEditOperations(null, [
              SingleEditOperation(
                range: Range(
                  from,
                  1 + random.nextInt(3),
                  from + random.nextInt(4),
                  1 + random.nextInt(3),
                ),
                text: const ['', 'x', '\n', 'x\ny\n'][random.nextInt(4)],
                forceMoveMarkers: random.nextBool(),
              ),
            ], (_) => null);
          }
          final before = _visibleLines(lines).toSet();
          expect(
            step.isEven
                ? lines.setTabSize(10 + step)
                : lines.setWrappingSettings(_wrapAt(step)),
            isTrue,
          );
          expect(_visibleLines(lines).toSet(), before);
        }
      }
    });

    test('also when the lines were not told of the edit yet', () {
      final model = _createModel(text);
      final lines = _createLines(model)..setHiddenAreas(regions);
      model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'new\n'),
      ]);
      expect(lines.setTabSize(1), isTrue);
      expect(_visibleLines(lines), [1, 2, 3, 6, 7, 10, 11, 14]);
    });
  });

  test('the strategy chooses who finds the breaks', () {
    final model = _createModel('ab cd');
    final advanced = _createFactory();
    final simple = _createFactory();
    final lines = _createLines(
      model,
      wrapping: _wrapAt(3),
      advanced: advanced,
      simple: simple,
    );
    expect((advanced.count, simple.count), (0, 1));
    lines.setWrappingSettings(_wrapAt(3, wrappingStrategy: .advanced));
    expect((advanced.count, simple.count), (1, 1));
    // Nothing to find when no line is wrapped
    lines.setWrappingSettings(_wrapAt(-1));
    expect((advanced.count, simple.count), (1, 1));
  });

  test('no lines have no data', () {
    final lines = _createLines(_createModel('1\n2\n3'));
    expect(lines.getViewLinesData(3, 2, const []), isEmpty);
    expect(lines.getViewLinesData(3, 1, const []), isEmpty);
  });

  test('only the texts that this editor sees are injected', () {
    final model = _createModel('ab\ncd');
    for (final (owner, line) in [(0, 1), (1, 1), (2, 2)]) {
      model.deltaDecorations(const [], [
        ModelDeltaDecoration(
          range: Range(line, 2, line, 2),
          options: ModelDecorationOptions(
            description: 'test',
            showIfCollapsed: true,
            after: InjectedTextOptions(content: '$owner'),
          ),
        ),
      ], ownerId: owner);
    }
    expect(_contents(_createLines(model)), ['a01b', 'cd']);
  });

  test('the injected text is asked for once for lines after one another', () {
    final model = _AskedModel('a\nb\nc\nd\ne\nf\ng\nh');
    addTearDown(model.dispose);
    final lines = _createLines(model);
    void add(int line, int owner) => model.deltaDecorations(const [], [
      ModelDeltaDecoration(
        range: Range(line, 1, line, 1),
        options: ModelDecorationOptions(
          description: 'test',
          showIfCollapsed: true,
          after: const InjectedTextOptions(content: 'xy'),
        ),
      ),
    ], ownerId: owner);

    List<int> wrapped(List<int> lineNumbers) {
      model.asked.clear();
      model.read.clear();
      final computer = lines.createLineBreaksComputer();
      for (final line in lineNumbers) {
        computer.addRequest(line, null);
      }
      final result = computer.finalize();
      expect(result, hasLength(lineNumbers.length));
      return [
        for (final (i, data) in result.indexed)
          if (data != null) lineNumbers[i],
      ];
    }

    expect(wrapped([]), isEmpty);
    expect(model.asked, isEmpty);
    expect(wrapped([3]), isEmpty);
    expect(model.asked, [(3, 3)]);
    expect(wrapped([8, 7, 5, 4, 5, 6, 1]), isEmpty);
    expect(model.asked, [(7, 8), (4, 6), (1, 1)]);
    expect(wrapped([1, 3, 4, 6]), isEmpty);
    expect(model.asked, [(1, 1), (3, 4), (6, 6)]);
    // Nothing is wrapped and nothing is added.
    expect(model.read, isEmpty);

    add(2, 0);
    add(5, 1);
    add(6, 2);
    add(7, 0);
    expect(wrapped([8, 7, 6, 5, 3, 1]), [7, 5]);
    expect(model.asked, [(5, 8), (3, 3), (1, 1)]);
    expect(model.read, [7, 5]);
    // Twice, and apart
    expect(wrapped([5, 1, 5, 2]), [5, 5, 2]);
    lines.setWrappingSettings(_wrapAt(2));
    expect(wrapped([4, 5, 6, 7]), [5, 7]);
    expect(model.asked, [(4, 7)]);
    expect(model.read, [4, 5, 6, 7]);
  });

  test('an injected text is drawn in its part of a wrapped line', () {
    final model = _createModel('first\nabcdefgh');
    model.deltaDecorations(const [], [
      ModelDeltaDecoration(
        range: const Range(2, 7, 2, 7),
        options: ModelDecorationOptions(
          description: 'test',
          showIfCollapsed: true,
          after: const InjectedTextOptions(content: 'X', inlineClassName: 'i'),
        ),
      ),
    ]);
    final lines = _createLines(model, wrapping: _wrapAt(4));
    final first = lines.viewLineCount - 2;
    expect(_contents(lines).skip(first - 1), ['abcd', 'efXg', 'h']);
    expect(lines.getViewLineData(first).inlineDecorations, isEmpty);
    final decoration = lines
        .getViewLineData(first + 1)
        .inlineDecorations
        .single;
    expect(decoration.inlineClassName, 'i');
    expect(decoration.range, Range(first + 1, 3, first + 1, 4));
  });

  test('disposing removes what the hidden lines left in the text', () {
    final model = _createModel('1\n2\n3');
    final lines = _createLines(model)
      ..setHiddenAreas(const [Range(2, 1, 2, 1)]);
    expect(model.getAllDecorations(), hasLength(1));
    lines.dispose();
    expect(model.getAllDecorations(), isEmpty);
  });

  group('the guides of the brackets', () {
    const options = BracketGuideOptions(
      includeInactive: true,
      horizontalGuides: .disabled,
      highlightActive: false,
    );
    List<List<int?>> guides(IViewModelLines lines, int from, int to) => [
      for (final line in lines.getViewLinesBracketGuides(
        from,
        to,
        null,
        options,
      ))
        [for (final guide in line) guide.visibleColumn],
    ];

    // In these two upstream has none; port/notes/model.md has the reasons.
    test('are in the first line of a folded region', () {
      final model = _createModel('{\n  [\n    x\n  ]\n  y\n}');
      final lines = _createLines(model);
      expect(guides(lines, 2, 2), [
        [1],
      ]);
      lines.setHiddenAreas(const [Range(3, 1, 3, 1)]);
      expect(guides(lines, 1, 5), [
        <int?>[],
        [1],
        [1],
        [1],
        <int?>[],
      ]);
    });

    test('are in the part of a wrapped line that can be seen', () {
      final model = _createModel('{\n  ab cd ef gh\n}');
      final lines = _createLines(
        model,
        wrapping: _wrapAt(5, wrappingIndent: .same),
      );
      expect(_contents(lines), ['{', '  ab ', '  cd ', '  ef ', '  gh', '}']);
      for (final to in [2, 3, 5]) {
        expect(guides(lines, 2, to), [
          for (var line = 2; line <= to; line++) [1],
        ]);
      }
    });
  });

  test('decorations around hidden lines come once and in order', () {
    final model = _createModel('1\n2\n3\n4\n5');
    final ids = model.deltaDecorations(const [], [
      for (final range in const [
        Range(4, 1, 4, 2),
        Range(1, 1, 5, 1),
        Range(3, 1, 3, 2),
        Range(1, 1, 1, 2),
      ])
        ModelDeltaDecoration(
          range: range,
          options: ModelDecorationOptions(description: 'test'),
        ),
    ]);
    final lines = _createLines(model);
    const all = Range(1, 1, 5, 2);
    expect(lines.getDecorationsModelRange(all), all);
    lines.setHiddenAreas(const [Range(3, 1, 3, 1)]);
    const visible = Range(1, 1, 4, 2);
    expect(lines.getDecorationsModelRange(visible), isNull);
    expect(
      [
        for (final decoration in lines.getDecorationsInRange(
          visible,
          ownerId: 0,
          filterOutValidation: false,
          filterFontDecorations: true,
          onlyMinimapDecorations: false,
          onlyMarginDecorations: false,
        ))
          if (ids.contains(decoration.id)) ids.indexOf(decoration.id),
      ],
      // Of two with the same start the one that ends first
      [3, 1, 0],
    );
  });

  group('a text that is shown as it is', () {
    test('has one line in the view for each of its own', () {
      final model = _createModel('ab cd\n  x');
      final lines = ViewModelLinesFromModelAsIs(model);
      addTearDown(lines.dispose);
      expect(lines.setHiddenAreas(const [Range(1, 1, 1, 1)]), isFalse);
      expect(lines.setTabSize(1), isFalse);
      expect(lines.setWrappingSettings(_wrapAt(3)), isFalse);
      expect(lines.getHiddenAreas(), isEmpty);
      expect(_contents(lines), ['ab cd', '  x']);
      expect(lines.getLineIndentColumn(2), 3);
      expect(_breaks(lines, 1, 2), [null, null]);
      expect(lines.getViewLinesIndentGuides(1, 2), [0, 0]);
      expect(
        lines
            .getViewLinesData(1, 2, [false, true])
            .map((line) => line?.content),
        [null, '  x'],
      );
    });

    test('gives its changes on as they are', () {
      final lines = ViewModelLinesFromModelAsIs(_createModel('1\n2'));
      final deleted = lines.onModelLinesDeleted(null, 2, 4);
      expect((deleted.fromLineNumber, deleted.toLineNumber), (2, 4));
      final inserted = lines.onModelLinesInserted(null, 3, 5, const []);
      expect((inserted.fromLineNumber, inserted.toLineNumber), (3, 5));
      final change = lines.onModelLineChanged(null, 2, null);
      expect(change.lineMappingChanged, isFalse);
      expect((change.changed!.fromLineNumber, change.changed!.count), (2, 1));
      expect(lines.acceptVersionId(2), isFalse);
    });
  });
}

/// Writes down which lines are asked for their injected text, and which are read.
class _AskedModel(String text) extends TextModel {
  final asked = <(int, int)>[];
  final read = <int>[];

  this
    : super(
        source: createTextBufferFactory(text),
        languageId: kPlaintextLanguageId,
        creationOptions: kDefaultTextModelCreationOptions,
        undoRedoService: createTestUndoRedoService(),
        languageService: TestLanguageService(null),
        languageConfigurationService: TestLanguageConfigurationService(),
      );

  @override
  List<LineInjectedText> getLinesInjectedText(
    int startLineNumber,
    int endLineNumber, {
    int ownerId = 0,
  }) {
    asked.add((startLineNumber, endLineNumber));
    return super.getLinesInjectedText(
      startLineNumber,
      endLineNumber,
      ownerId: ownerId,
    );
  }

  @override
  String getLineContent(int lineNumber) {
    read.add(lineNumber);
    return super.getLineContent(lineNumber);
  }
}
