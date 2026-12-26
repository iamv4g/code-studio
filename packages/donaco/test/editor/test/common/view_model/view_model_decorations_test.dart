// Upstream tests this class in viewModelDecorations.test.ts, with a whole view
// model.
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_configuration.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/view_model_decoration.dart';
import 'package:donaco/src/editor/common/view_model/view_model_decorations.dart';
import 'package:donaco/src/editor/common/view_model/view_model_lines.dart';
import 'package:test/test.dart';

import '../test_font_info.dart';
import '../test_text_model.dart';
import '../test_tokenization_support.dart';

/// Writes down for which ranges the decorations are read.
class _Lines(super._model) extends ViewModelLinesFromModelAsIs {
  final List<Range> reads = [];

  /// Whether the last of them was for the minimap.
  bool? isForMinimap;

  @override
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    required int ownerId,
    required bool filterOutValidation,
    required bool filterFontDecorations,
    required bool onlyMinimapDecorations,
    required bool onlyMarginDecorations,
  }) {
    reads.add(range);
    isForMinimap = onlyMinimapDecorations;
    return super.getDecorationsInRange(
      range,
      ownerId: ownerId,
      filterOutValidation: filterOutValidation,
      filterFontDecorations: filterFontDecorations,
      onlyMinimapDecorations: onlyMinimapDecorations,
      onlyMarginDecorations: onlyMarginDecorations,
    );
  }
}

class _Configuration(EditorOptions options) implements IEditorConfiguration {
  @override
  ComputedEditorOptions options = _compute(options);

  static ComputedEditorOptions _compute(EditorOptions options) =>
      options.validate().compute(
        EnvironmentalOptions(
          outerWidth: 100,
          outerHeight: 100,
          fontInfo: createTestFontInfo(),
          emptySelectionClipboard: true,
        ),
      );

  void update(EditorOptions options) => this.options = _compute(options);

  @override
  Event<ConfigurationChangedEvent> get onDidChange => .none;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late TextModel model;
  late _Lines lines;
  late _Configuration configuration;
  late ViewModelDecorations decorations;

  /// 100 lines of 10 characters.
  setUp(() {
    model = createTextModel(List.filled(100, '0123456789').join('\n'));
    lines = _Lines(model);
    configuration = _Configuration(EditorOptions());
    decorations = ViewModelDecorations(
      editorId: 1,
      model: model,
      configuration: configuration,
      lines: lines,
      coordinatesConverter: lines.coordinatesConverter,
    );
  });
  tearDown(() => model.dispose());

  void add(Range range, ModelDecorationOptions options, {int ownerId = 0}) {
    model.deltaDecorations(const [], [
      ModelDeltaDecoration(range: range, options: options),
    ], ownerId: ownerId);
    decorations.reset();
  }

  void addPlain(Range range, String name) =>
      add(range, ModelDecorationOptions(description: name, className: name));

  List<String> read(Range range) => [
    for (final decoration
        in decorations.getDecorationsViewportData(range).decorations)
      decoration.options.description,
  ];

  Range viewport(int from, int to) => Range(from, 1, to, 11);

  test('the same viewport is read once', () {
    addPlain(const Range(5, 1, 5, 3), 'a');
    final first = decorations.getDecorationsViewportData(viewport(1, 10));
    expect(first.decorations.single.range, const Range(5, 1, 5, 3));
    expect(
      decorations.getDecorationsViewportData(viewport(1, 10)),
      same(first),
    );
    expect(lines.reads, [viewport(1, 10)]);
    decorations.reset();
    expect(
      decorations.getDecorationsViewportData(viewport(1, 10)),
      isNot(same(first)),
    );
    expect(lines.reads, hasLength(2));
  });

  test('scrolling reads some lines more on both sides', () {
    for (final line in [8, 9, 20, 21, 29, 40, 41]) {
      addPlain(Range(line, 2, line, 3), '$line');
    }
    expect(read(viewport(10, 19)), isEmpty);
    lines.reads.clear();
    // A step of the length of the viewport still touches the one before.
    expect(read(viewport(19, 28)), ['20', '21']);
    expect(lines.reads, [viewport(9, 38)]);
    expect(read(viewport(9, 18)), ['9']);
    expect(read(viewport(29, 38)), ['29']);
    expect(lines.reads, [viewport(9, 38)]);
    // One line beyond them
    expect(read(viewport(30, 39)), isEmpty);
    expect(lines.reads.skip(1), [viewport(20, 49)]);
  });

  test('scrolling keeps the inline decorations of the lines inside', () {
    ModelDecorationOptions inline(String name) =>
        ModelDecorationOptions(description: name, inlineClassName: name);
    for (var line = 1; line <= 100; line++) {
      add(Range(line, 2, line, 4), inline('$line'));
    }
    List<List<InlineDecoration>> read(Range range) =>
        decorations.getDecorationsViewportData(range).inlineDecorations;
    List<String> names(List<List<InlineDecoration>> lines) => [
      for (final line in lines)
        line.map((decoration) => decoration.inlineClassName).join(),
    ];

    read(viewport(11, 20));
    final before = read(viewport(12, 21));
    final after = read(viewport(14, 23));
    expect(names(before), [for (var i = 12; i <= 21; i++) '$i']);
    expect(names(after), [for (var i = 14; i <= 23; i++) '$i']);
    // The lines 15 to 20 are inside of both.
    for (var line = 14; line <= 21; line++) {
      expect(
        after[line - 14],
        line == 14 || line == 21
            ? isNot(same(before[line - 12]))
            : same(before[line - 12]),
      );
    }
    // Also at the end of the lines that were read, which is line 31.
    final atEnd = read(viewport(22, 31));
    expect(lines.reads.last, viewport(2, 31));
    expect(read(const Range(22, 1, 31, 5))[8], same(atEnd[8]));
    // What the last line has depends on where the range ends.
    expect(names(read(const Range(13, 1, 20, 1))).last, isEmpty);
    expect(names(read(viewport(13, 20))).last, '20');
    expect(names(read(const Range(13, 5, 20, 11))).first, isEmpty);
  });

  test('scrolling keeps the lines for each kind of inline decoration', () {
    for (final (inline, before, after) in const [
      ('a', null, null),
      (null, 'a', null),
      (null, null, 'a'),
    ]) {
      add(
        const Range(5, 2, 5, 4),
        ModelDecorationOptions(
          description: 'a',
          inlineClassName: inline,
          beforeContentClassName: before,
          afterContentClassName: after,
        ),
      );
      List<InlineDecoration> read(int first) => decorations
          .getDecorationsViewportData(viewport(first, first + 9))
          .inlineDecorations[5 - first];
      read(1);
      final line = read(2);
      expect(line.single.inlineClassName, 'a');
      expect(read(3), same(line));
      model.removeAllDecorationsWithOwnerId(0);
    }
  });

  test('scrolling asks again whether a decoration is hidden by its token', () {
    for (final (type, comment, string) in const [
      (StandardTokenType.comment, true, false),
      (StandardTokenType.string, false, true),
    ]) {
      add(
        const Range(5, 2, 5, 4),
        ModelDecorationOptions(
          description: 'a',
          inlineClassName: 'a',
          hideInCommentTokens: comment,
          hideInStringTokens: string,
        ),
      );
      List<InlineDecoration> read(int first) => decorations
          .getDecorationsViewportData(viewport(first, first + 9))
          .inlineDecorations[5 - first];
      read(1);
      expect(read(2), hasLength(1));
      final registration = tokenizationRegistry.register(
        'plaintext',
        TestTokenizationSupport(
          (line, state) =>
              (tokens: [0, type.index << kTokenTypeOffset], endState: state),
        ),
      );
      model.tokenization.forceTokenization(100);
      expect(read(3), isEmpty);
      registration.dispose();
      expect(read(2), hasLength(1));
      model.removeAllDecorationsWithOwnerId(0);
    }
  });

  test('scrolling reads no lines that do not exist', () {
    read(viewport(1, 10));
    read(viewport(2, 11));
    expect(lines.reads.last, viewport(1, 21));
    decorations.reset();
    read(viewport(91, 100));
    read(viewport(90, 99));
    expect(lines.reads.last, viewport(80, 100));
  });

  test('a jump reads only what can be seen', () {
    for (final (from, to) in [(30, 39), (50, 59), (40, 49), (20, 29)]) {
      read(viewport(from, to));
      expect(lines.reads.last, viewport(from, to));
    }
    // The first and the last line of the one before are no jump.
    read(viewport(11, 20));
    expect(lines.reads.last, viewport(1, 30));
    decorations.reset();
    read(viewport(50, 59));
    read(viewport(59, 68));
    expect(lines.reads.last, viewport(49, 78));
  });

  test('those that touch the viewport are in it', () {
    addPlain(const Range(12, 11, 12, 11), 'empty before');
    addPlain(const Range(12, 5, 13, 1), 'touches the start');
    addPlain(const Range(13, 1, 13, 1), 'empty at the start');
    addPlain(const Range(18, 11, 18, 11), 'empty at the end');
    addPlain(const Range(19, 1, 19, 2), 'after');
    addPlain(const Range(1, 1, 100, 1), 'around');
    read(viewport(10, 16));
    final scrolled = read(viewport(13, 18));
    decorations.reset();
    expect(scrolled, read(viewport(13, 18)));
    expect(scrolled, [
      'around',
      'touches the start',
      'empty at the start',
      'empty at the end',
    ]);
  });

  test('at a border where the sources differ the text is asked', () {
    addPlain(const Range(12, 5, 13, 1), 'touches the start');
    read(viewport(10, 16));
    lines.reads.clear();
    read(viewport(13, 18));
    // The wider range was read, and could not tell.
    expect(lines.reads, [viewport(7, 24), viewport(13, 18)]);

    decorations.reset();
    addPlain(const Range(18, 5, 18, 7), 'starts at the end');
    read(viewport(10, 16));
    lines.reads.clear();
    expect(read(const Range(14, 1, 18, 5)), ['starts at the end']);
    expect(lines.reads, [const Range(9, 1, 23, 11), const Range(14, 1, 18, 5)]);
  });

  test('at no other border the text is asked again', () {
    addPlain(const Range(18, 11, 18, 11), 'at the end of the line');
    addPlain(const Range(16, 2, 16, 4), 'inside');
    read(viewport(10, 16));
    lines.reads.clear();
    expect(read(viewport(13, 18)), ['inside', 'at the end of the line']);
    expect(lines.reads, [viewport(7, 24)]);
    // To the middle of a line, as when it is wrapped
    expect(read(const Range(13, 1, 18, 5)), ['inside']);
    expect(lines.reads, [viewport(7, 24)]);
  });

  test('after an edit the lines read before are not used', () {
    addPlain(const Range(20, 1, 20, 2), 'a');
    read(viewport(10, 19));
    read(viewport(11, 20));
    final reads = lines.reads.length;
    model.applyEdits(const [
      SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
    ]);
    // Even before somebody calls reset
    expect(read(viewport(12, 21)), ['a']);
    expect(lines.reads, hasLength(reads + 1));
  });

  test('the options say what is shown', () {
    const range = Range(5, 1, 5, 3);
    add(
      range,
      ModelDecorationOptions(description: 'error', className: 'squiggly-error'),
    );
    add(range, ModelDecorationOptions(description: 'font', fontWeight: 'bold'));
    add(range, ModelDecorationOptions(description: 'other'), ownerId: 2);
    for (final (options, expected) in [
      (EditorOptions(), ['error', 'font']),
      (EditorOptions(readOnly: true), ['font']),
      (
        EditorOptions(readOnly: true, renderValidationDecorations: .on),
        ['error', 'font'],
      ),
      (EditorOptions(renderValidationDecorations: .off), ['font']),
      (EditorOptions(allowVariableFonts: false), ['error']),
    ]) {
      configuration.update(options);
      decorations.reset();
      expect(read(viewport(1, 10)), expected);
    }

    // What was read ahead has to fit the options, too.
    configuration.update(EditorOptions());
    decorations.reset();
    read(viewport(1, 10));
    expect(read(viewport(2, 11)), ['error', 'font']);
    configuration.update(EditorOptions(allowVariableFonts: false));
    expect(read(viewport(3, 12)), ['error']);
    configuration.update(EditorOptions(renderValidationDecorations: .off));
    expect(read(viewport(2, 11)), ['font']);
  });

  test('one line, and what the minimap shows', () {
    addPlain(const Range(5, 1, 6, 3), 'plain');
    add(
      const Range(6, 4, 6, 5),
      ModelDecorationOptions(
        description: 'minimap',
        minimap: ModelDecorationMinimapOptions(
          color: FixedDecorationColor(EditorColor.red),
          position: .inline,
        ),
        inlineClassName: 'inline',
      ),
    );
    List<String> names(List<ViewModelDecoration> decorations) => [
      for (final decoration in decorations) decoration.options.description,
    ];
    final line = decorations.getDecorationsOnLine(6);
    expect(names(line.decorations), ['plain', 'minimap']);
    expect(line.inlineDecorations.single.single.inlineClassName, 'inline');
    expect(names(decorations.getDecorationsOnLine(5).decorations), ['plain']);
    expect(lines.isForMinimap, isFalse);

    // The model then leaves out the colors of the brackets, and nothing else.
    decorations.getDecorationsOnLine(6, onlyMinimapDecorations: true);
    expect(lines.isForMinimap, isTrue);
    decorations.getDecorationsViewportData(viewport(1, 9));
    expect(lines.isForMinimap, isFalse);
    expect(names(decorations.getMinimapDecorationsInRange(viewport(1, 9))), [
      'plain',
      'minimap',
    ]);
    expect(lines.isForMinimap, isTrue);
  });
}
