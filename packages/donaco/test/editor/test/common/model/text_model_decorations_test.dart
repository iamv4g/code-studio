import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';

// These are our own tests of the decorations of a TextModel, for what the tests
// of upstream do not look at.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  late List<Object> unexpected;
  late DisposableStore subscriptions;
  setUp(() {
    subscriptions = DisposableStore();
    addTearDown(subscriptions.dispose);
    unexpected = [];
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) => unexpected.add(error);
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
  });

  TextModel create(String text) {
    final model = createTextModel(text);
    addTearDown(model.dispose);
    return model;
  }

  final red = FixedDecorationColor(EditorColor.red);

  ModelDeltaDecoration at(Range range, ModelDecorationOptions options) =>
      ModelDeltaDecoration(range: range, options: options);

  List<String> names(List<ModelDecoration> decorations) => [
    for (final decoration in decorations) decoration.options.description,
  ];

  final plain = ModelDecorationOptions(description: 'plain');
  const word = Range(1, 1, 1, 4);

  group('a query', () {
    late TextModel model;

    // Each decoration that a filter or an owner can leave out.
    setUp(() {
      model = create('one\ntwo\nthree');
      List<ModelDeltaDecoration> decorations(String owner) => [
        for (final range in const [word, Range(2, 1, 2, 4)])
          for (final options in [
            ModelDecorationOptions(description: '$owner plain'),
            ModelDecorationOptions(
              description: '$owner error',
              className: 'squiggly-error',
            ),
            ModelDecorationOptions(
              description: '$owner font',
              fontFamily: 'serif',
            ),
            ModelDecorationOptions(
              description: '$owner margin',
              glyphMarginClassName: 'glyph',
            ),
            ModelDecorationOptions(description: '$owner height', lineHeight: 2),
            ModelDecorationOptions(
              description: '$owner ruler',
              overviewRuler: .new(color: red),
            ),
            ModelDecorationOptions(
              description: '$owner ruler error',
              className: 'squiggly-error',
              overviewRuler: .new(color: red),
            ),
            ModelDecorationOptions(
              description: '$owner ruler font',
              fontFamily: 'serif',
              overviewRuler: .new(color: red),
            ),
            ModelDecorationOptions(
              description: '$owner text',
              after: const .new(content: 'x'),
            ),
          ])
            at(range, options),
      ];
      model
        ..deltaDecorations(const [], decorations('nobody'))
        ..deltaDecorations(const [], decorations('a'), ownerId: 1)
        ..deltaDecorations(const [], decorations('b'), ownerId: 2);
    });

    const kinds = [
      ...['plain', 'error', 'font', 'margin', 'height'],
      ...['ruler', 'ruler error', 'ruler font', 'text'],
    ];

    Matcher finds(
      Iterable<String> kinds, {
      Iterable<String> owners = const ['nobody', 'a', 'b'],
      int lines = 1,
    }) => unorderedEquals([
      for (var i = 0; i < lines; i++)
        for (final owner in owners)
          for (final kind in kinds) '$owner $kind',
    ]);

    test('without options leaves nothing out', () {
      expect(names(model.getDecorationsInRange(word)), finds(kinds));
      expect(names(model.getLineDecorations(1)), finds(kinds));
      expect(names(model.getLinesDecorations(1, 1)), finds(kinds));
      expect(names(model.getAllDecorations()), finds(kinds, lines: 2));
      expect(
        names(model.getOverviewRulerDecorations()),
        finds(['ruler', 'ruler error', 'ruler font'], lines: 2),
      );
      expect(
        names(model.getAllMarginDecorations()),
        finds(['margin'], lines: 2),
      );
      expect(
        names(model.getInjectedTextDecorations()),
        finds(['text'], lines: 2),
      );
      expect(names(model.getFontDecorationsInRange(word)), finds(['font']));
      expect(
        names(model.getCustomLineHeightsDecorations()),
        finds(['height'], lines: 2),
      );
      expect(
        names(model.getCustomLineHeightsDecorationsInRange(word)),
        finds(['height']),
      );
      expect(model.getLineInjectedText(1), hasLength(3));
    });

    test('for an owner has its decorations and those of nobody', () {
      const owners = ['nobody', 'a'];
      expect(
        names(model.getDecorationsInRange(word, ownerId: 1)),
        finds(kinds, owners: owners),
      );
      expect(
        names(model.getLineDecorations(1, ownerId: 1)),
        finds(kinds, owners: owners),
      );
      expect(
        names(model.getAllDecorations(ownerId: 1)),
        finds(kinds, owners: owners, lines: 2),
      );
      expect(
        names(model.getAllMarginDecorations(ownerId: 1)),
        finds(['margin'], owners: owners, lines: 2),
      );
      expect(
        names(model.getCustomLineHeightsDecorations(ownerId: 1)),
        finds(['height'], owners: owners, lines: 2),
      );
      expect(
        names(model.getCustomLineHeightsDecorationsInRange(word, ownerId: 1)),
        finds(['height'], owners: owners),
      );
      expect(
        names(model.getOverviewRulerDecorations(ownerId: 1)),
        finds(['ruler', 'ruler error', 'ruler font'], owners: owners, lines: 2),
      );
      expect(
        names(model.getInjectedTextDecorations(ownerId: 1)),
        finds(['text'], owners: owners, lines: 2),
      );
      expect(
        names(model.getFontDecorationsInRange(word, ownerId: 1)),
        finds(['font'], owners: owners),
      );
      expect([
        for (final text in model.getLineInjectedText(1, ownerId: 1))
          text.ownerId,
      ], unorderedEquals([0, 1]));
    });

    test('leaves out the problems or the fonts if asked', () {
      final noErrors = kinds.where((kind) => !kind.endsWith('error'));
      final noFonts = kinds.where((kind) => !kind.endsWith('font'));
      for (final query in <List<ModelDecoration> Function(bool, bool)>[
        (errors, fonts) => model.getDecorationsInRange(
          word,
          filterOutValidation: errors,
          filterFontDecorations: fonts,
        ),
        (errors, fonts) => model.getLineDecorations(
          1,
          filterOutValidation: errors,
          filterFontDecorations: fonts,
        ),
      ]) {
        expect(names(query(true, false)), finds(noErrors));
        expect(names(query(false, true)), finds(noFonts));
      }
      expect(
        names(model.getAllDecorations(filterOutValidation: true)),
        finds(noErrors, lines: 2),
      );
      expect(
        names(model.getOverviewRulerDecorations(filterFontDecorations: true)),
        finds(['ruler', 'ruler error'], lines: 2),
      );
      expect(
        names(model.getDecorationsInRange(word, onlyMarginDecorations: true)),
        finds(['margin']),
      );
    });

    test('for one kind has also problems and fonts', () {
      final model = create('one');
      model.deltaDecorations(const [], [
        for (final after in <InjectedTextOptions?>[
          null,
          const .new(content: 'x'),
        ])
          at(
            word,
            ModelDecorationOptions(
              description: 'all',
              className: 'squiggly-error',
              fontFamily: 'serif',
              glyphMarginClassName: 'glyph',
              lineHeight: 2,
              after: after,
            ),
          ),
      ]);
      expect(model.getAllMarginDecorations(), hasLength(2));
      expect(model.getCustomLineHeightsDecorations(), hasLength(2));
      expect(model.getCustomLineHeightsDecorationsInRange(word), hasLength(2));
      expect(model.getFontDecorationsInRange(word), hasLength(1));
      expect(model.getInjectedTextDecorations(), hasLength(1));
      expect(model.getLineInjectedText(1), hasLength(1));
    });

    test('takes the last line, and lines that are not there', () {
      model.deltaDecorations(const [], [at(const Range(3, 1, 3, 6), plain)]);
      expect(names(model.getLineDecorations(3)), ['plain']);
      model.deltaDecorations([model.getLineDecorations(3).single.id], const []);
      expect(model.getLineDecorations(0), isEmpty);
      expect(model.getLineDecorations(4), isEmpty);
      expect(names(model.getLinesDecorations(-1, 9)), finds(kinds, lines: 2));
    });
  });

  group('the events', () {
    late TextModel model;
    late List<Object> log;

    void listen(String text) {
      model = create(text);
      log = [];
      final viewModel = _ViewModel(log);
      model.registerViewModel(viewModel);
      subscriptions
        ..add(toDisposable(() => model.unregisterViewModel(viewModel)))
        ..add(
          model.onDidChangeLineHeight.listen(
            (event) => log.add([
              for (final change in event.changes)
                (change.lineNumber, change.lineHeightMultiplier),
            ]),
          ),
        )
        ..add(
          model.onDidChangeFont.listen(
            (event) => log.add([
              for (final change in event.changes) 'font ${change.lineNumber}',
            ]),
          ),
        )
        ..add(
          model.onDidChangeDecorations.listen(
            (event) => log.add(
              [
                'decorations',
                if (event.affectsMinimap) 'minimap',
                if (event.affectsOverviewRuler) 'ruler',
                if (event.affectsGlyphMargin) 'glyph',
                if (event.affectsLineNumber) 'number',
              ].join(' '),
            ),
          ),
        );
    }

    List<Object> take() {
      final taken = log.toList();
      log.clear();
      return taken;
    }

    test('say what the options affect', () {
      listen('one');
      for (final (options, expected) in [
        (plain, 'decorations'),
        (
          ModelDecorationOptions(
            description: 'minimap',
            minimap: .new(color: red, position: .inline),
          ),
          'decorations minimap',
        ),
        (
          ModelDecorationOptions(
            description: 'ruler',
            overviewRuler: .new(color: red),
          ),
          'decorations ruler',
        ),
        (
          ModelDecorationOptions(
            description: 'ruler without a color',
            overviewRuler: const .new(color: null),
          ),
          'decorations',
        ),
        (
          ModelDecorationOptions(
            description: 'glyph',
            glyphMarginClassName: 'glyph',
          ),
          'decorations glyph',
        ),
      ]) {
        final ids = model.deltaDecorations(const [], [at(word, options)]);
        expect(take(), [expected]);
        model.deltaDecorations(ids, const []);
        expect(take(), [expected], reason: 'It is gone');
      }
    });

    test('affect the line numbers from the first decoration of one on', () {
      listen('one\ntwo');
      model.applyEdits([_insert(1, 1, 'x')]);
      expect(take().last, 'decorations minimap ruler glyph');
      final number = ModelDecorationOptions(
        description: 'number',
        lineNumberClassName: 'number',
      );
      final ids = model.deltaDecorations(const [], [
        at(const Range(2, 1, 2, 1), number),
      ]);
      expect(take(), ['decorations number']);
      // This moves the line number, which only the view can know.
      model.applyEdits([_insert(1, 1, '\n')]);
      expect(take().last, 'decorations minimap ruler glyph number');
      model
        ..deltaDecorations(ids, const [])
        ..deltaDecorations(const [], [at(word, plain)]);
      expect(take(), ['decorations number', 'decorations number']);
    });

    test('come once for all calls in changeDecorations', () {
      listen('one');
      final result = model.changeDecorations((accessor) {
        final id = accessor.addDecoration(word, plain);
        accessor
          ..changeDecoration(id, const Range(1, 1, 1, 2))
          ..removeDecoration(id);
        expect(log, isEmpty);
        return 5;
      });
      expect(result, 5);
      expect(take(), ['decorations']);
      model.changeDecorations((_) {});
      model.deltaDecorations(const [], const []);
      expect(log, isEmpty);
    });

    test('tell the last height of each decoration and line', () {
      listen('one\ntwo\nthree');
      ModelDecorationOptions height(double height) =>
          ModelDecorationOptions(description: 'height', lineHeight: height);
      final [id] = model.deltaDecorations(const [], [at(word, height(2))]);
      expect(take(), [
        [(1, 2.0)],
        'decorations',
      ]);
      model.changeDecorations((accessor) {
        accessor
          ..changeDecoration(id, const Range(2, 1, 2, 2))
          ..changeDecoration(id, const Range(3, 1, 3, 2))
          ..changeDecorationOptions(id, height(3));
      });
      expect(take(), [
        [(1, null), (2, null), (3, 3.0)],
        'decorations',
      ]);
      model.changeDecorations(
        (accessor) => accessor.changeDecorationOptions(id, plain),
      );
      expect(take(), [
        [(3, null)],
        'decorations',
      ]);
      model.changeDecorations(
        (accessor) => accessor.changeDecorationOptions(id, height(4)),
      );
      expect(take().first, [(3, 4.0)]);
      model.deltaDecorations([id], const []);
      expect(take().first, [(3, null)]);
    });

    test('tell the lines of a font once', () {
      listen('one\ntwo');
      final font = ModelDecorationOptions(description: 'font', fontSize: '9');
      final [id] = model.deltaDecorations(const [], [at(word, font)]);
      expect(take(), [
        ['font 1'],
        'decorations',
      ]);
      model.changeDecorations((accessor) {
        accessor
          ..changeDecoration(id, const Range(2, 1, 2, 2))
          ..changeDecorationOptions(id, plain);
      });
      expect(take(), [
        ['font 1', 'font 2'],
        'decorations',
      ]);
      model.changeDecorations(
        (accessor) => accessor.changeDecorationOptions(id, font),
      );
      expect(take().first, ['font 2']);
    });

    test('tell the lines of injected text, before at the start', () {
      listen('one\ntwo');
      const both = Range(1, 2, 2, 2);
      final before = ModelDecorationOptions(
        description: 'before',
        before: const .new(content: 'x'),
      );
      final after = ModelDecorationOptions(
        description: 'after',
        after: const .new(content: 'x'),
      );
      final [id] = model.deltaDecorations(const [], [at(both, before)]);
      expect(take(), ['text 1', 'told', 'decorations']);
      model.changeDecorations(
        (accessor) => accessor.changeDecorationOptions(id, after),
      );
      expect(take().first, 'text 2, 1');
      model.changeDecorations(
        (accessor) => accessor.changeDecorationOptions(id, plain),
      );
      expect(take().first, 'text 2');
      model.deltaDecorations([id], const []);
      expect(take(), ['decorations']);
    });

    test('do not repeat what the event before has told', () {
      listen('one\ntwo');
      model.deltaDecorations(const [], [
        at(
          word,
          ModelDecorationOptions(
            description: 'all',
            after: const .new(content: 'x'),
            lineHeight: 2,
            fontFamily: 'serif',
            glyphMarginClassName: 'glyph',
          ),
        ),
      ]);
      expect(take(), hasLength(5));
      model.deltaDecorations(const [], [at(word, plain)]);
      expect(take(), ['decorations']);
    });

    test('of others are not told again when a listener tracks a range', () {
      final model = create('one');
      final heights = <int>[];
      subscriptions.add(
        model.onDidChangeLineHeight.listen((_) {
          heights.add(heights.length);
          if (heights.length < 4) {
            model.setTrackedRange(null, word, .values[1]);
          }
        }),
      );
      model.deltaDecorations(const [], [
        at(word, ModelDecorationOptions(description: 'd', lineHeight: 2)),
      ]);
      expect(heights, hasLength(1));
    });

    test('a selection is tracked as a plain range', () {
      listen('one\ntwo');
      String? id;
      for (final (selection, range) in const [
        (Selection(1, 2, 1, 3), Range(1, 2, 1, 3)),
        (Selection(2, 2, 1, 3), Range(1, 3, 2, 2)),
        (Selection(2, 4, 2, 4), Range(2, 4, 2, 4)),
        // What is not in the text is moved into it.
        (Selection(1, 0, 1, 9), Range(1, 1, 1, 4)),
        (Selection(0, 5, 1, 2), Range(1, 1, 1, 2)),
        (Selection(3, 1, 1, 7), Range(1, 4, 2, 4)),
        (Selection(1, 9, 2, 2), Range(1, 4, 2, 2)),
      ]) {
        id = model.setTrackedRange(id, selection, .values[0]);
        final tracked = model.getTrackedRange(id!);
        expect(tracked, range);
        expect(tracked, isNot(isA<Selection>()));
      }
    });

    test('of a tracked range are none', () {
      listen('one');
      final id = model.setTrackedRange(null, word, .growsOnlyWhenTypingBefore)!;
      expect(
        model.setTrackedRange(id, const Range(1, 1, 1, 2), .values[1]),
        id,
      );
      model.setTrackedRange(id, null, .values[0]);
      expect(log, isEmpty);
      expect(model.getTrackedRange(id), isNull);
    });
  });

  group('a change', () {
    test('may come from a listener', () {
      final model = create('one');
      var id = '';
      subscriptions.add(
        model.onDidChangeDecorations.listen((_) {
          if (id.isEmpty) {
            id = 'busy';
            [id] = model.deltaDecorations(const [], [at(word, plain)]);
          }
        }),
      );
      model.deltaDecorations(const [], [at(const Range(1, 2, 1, 3), plain)]);
      expect(model.getDecorationRange(id), word);
      // The first call is not over while its listeners run.
      expect(unexpected.single, isA<BugIndicatingError>());
      model.deltaDecorations([id], const []);
      expect(unexpected, hasLength(1));
    });

    test('ends with its callback', () {
      final model = create('one');
      late IModelDecorationsChangeAccessor accessor;
      model.changeDecorations((it) => accessor = it);
      for (final call in <void Function()>[
        () => accessor.addDecoration(word, plain),
        () => accessor.changeDecoration('', word),
        () => accessor.changeDecorationOptions('', plain),
        () => accessor.removeDecoration(''),
        () => accessor.deltaDecorations(const [], const []),
      ]) {
        expect(call, throwsA(isA<BugIndicatingError>()));
      }
    });

    test('stays and is told when its callback throws', () {
      // The first question makes the tree of the brackets and tells of it.
      final model = create('one')..getAllDecorations();
      var events = 0;
      subscriptions.add(model.onDidChangeDecorations.listen((_) => events++));
      final error = StateError('test');
      final result = model.changeDecorations<int>((accessor) {
        accessor.addDecoration(word, plain);
        throw error;
      });
      expect(result, isNull);
      expect(unexpected, [error]);
      expect(events, 1);
      expect(names(model.getAllDecorations()), ['plain']);
      model.deltaDecorations(const [], [at(word, plain)]);
      expect(events, 2);
    });

    test('belongs to nobody without an owner', () {
      final model = create('one')
        ..deltaDecorations(const [], [at(word, plain)])
        ..changeDecorations((accessor) => accessor.addDecoration(word, plain))
        ..setTrackedRange(null, word, .alwaysGrowsWhenTypingAtEdges);
      expect(
        [for (final it in model.getAllDecorations()) it.ownerId],
        [0, 0, 0],
      );
      model.changeDecorations(
        (accessor) => accessor.addDecoration(word, plain),
        ownerId: 3,
      );
      expect(model.getAllDecorations().last.ownerId, 3);
      model.removeAllDecorationsWithOwnerId(3);
      expect(model.getAllDecorations(), hasLength(3));
    });

    test('of the options finds the decoration in its new tree', () {
      final model = create('one');
      final [id] = model.deltaDecorations(const [], [at(word, plain)]);
      void change(ModelDecorationOptions options) => model.changeDecorations(
        (accessor) => accessor.changeDecorationOptions(id, options),
      );
      change(
        ModelDecorationOptions(
          description: 'ruler',
          overviewRuler: .new(color: red),
        ),
      );
      expect(names(model.getOverviewRulerDecorations()), ['ruler']);
      change(
        ModelDecorationOptions(
          description: 'text',
          before: const .new(content: 'x'),
        ),
      );
      expect(model.getOverviewRulerDecorations(), isEmpty);
      expect(names(model.getInjectedTextDecorations()), ['text']);
      change(plain);
      expect(model.getInjectedTextDecorations(), isEmpty);
      expect(names(model.getAllDecorations()), ['plain']);
      expect(model.getDecorationOptions(id), plain);
      model.applyEdits([_insert(1, 1, 'xx')]);
      // By default it grows with text at its start.
      expect(model.getDecorationRange(id), const Range(1, 1, 1, 6));
    });

    test('of the options leaves the decoration where it is after an edit', () {
      // Upstream puts it at a wrong place then; see port/notes/model.md.
      ModelDecorationOptions options(String kind) => ModelDecorationOptions(
        description: kind,
        lineHeight: 2,
        after: kind == 'text' ? const .new(content: 'x') : null,
        overviewRuler: kind == 'ruler' ? .new(color: red) : null,
      );
      for (final kind in ['text', 'ruler']) {
        final model = create('ab\n' * 8);
        final heights = <int>[];
        subscriptions.add(
          model.onDidChangeLineHeight.listen(
            (event) => heights.addAll(event.changes.map((it) => it.lineNumber)),
          ),
        );
        final ids = model.deltaDecorations(const [], [
          for (var line = 2; line <= 8; line++)
            at(Range(line, 1, line, 2), plain),
        ]);
        model.applyEdits([_insert(1, 1, '\n\n\n')]);
        // From the last one on: each that leaves takes some of the offsets of
        // the tree along, so that from the first one on upstream is right too.
        for (final (i, id) in ids.indexed.toList().reversed) {
          heights.clear();
          model.changeDecorations(
            (accessor) => accessor.changeDecorationOptions(id, options(kind)),
          );
          final line = i + 5;
          expect(heights, [line]);
          expect(names(model.getLineDecorations(line)), [kind]);
        }
        model.applyEdits([_insert(1, 1, 'x')]);
        expect(ids.map(model.getDecorationRange), [
          for (var line = 5; line <= 11; line++) Range(line, 1, line, 2),
        ]);
      }
    });

    test('of an unknown decoration is nothing', () {
      final model = create('one');
      model
        ..changeDecorations((accessor) {
          accessor
            ..changeDecoration('none', word)
            ..changeDecorationOptions('none', plain)
            ..removeDecoration('none');
        })
        ..deltaDecorations(const ['none'], const []);
      expect(model.getAllDecorations(), isEmpty);
      expect(model.getDecorationRange('none'), isNull);
      expect(model.getDecorationOptions('none'), isNull);
      expect(unexpected, isEmpty);
    });
  });

  test('another text has no decorations', () {
    final model = create('one');
    final [id] = model.deltaDecorations(const [], [at(word, plain)]);
    model.setValue('one');
    expect(model.getDecorationRange(id), isNull);
    expect(model.getAllDecorations(), isEmpty);
  });

  test('a range that is not in the text is put into it', () {
    final model = create('one\ntwo');
    final ids = model.deltaDecorations(const [], [
      at(const Range(0, 5, 1, 9), plain),
      at(const Range(1, 2, 9, 1), plain),
      at(const Range(8, 2, 9, 1), plain),
      at(const Range(2, 0, 2, 2), plain),
      at(const Range(2, 2, 2, 9), plain),
      at(const Range(1, 0, 2, 2), plain),
      at(const Range(1, 9, 2, 2), plain),
      at(const Selection(2, 3, 1, 2), plain),
    ]);
    final ranges = ids.map(model.getDecorationRange).toList();
    expect(ranges, const [
      Range(1, 1, 1, 4),
      Range(1, 2, 2, 4),
      Range(2, 4, 2, 4),
      Range(2, 1, 2, 2),
      Range(2, 2, 2, 4),
      Range(1, 1, 2, 2),
      Range(1, 4, 2, 2),
      Range(1, 2, 2, 3),
    ]);
    expect(ranges.last, isNot(isA<Selection>()));
  });

  test('a range has the offsets of its ends', () {
    const text = 'one\ntwo\n\nthree';
    final model = create(text);
    // Not from 0, where the text below comes in
    for (var start = 1; start <= text.length; start++) {
      for (var end = start; end <= text.length; end++) {
        final range = Range.fromPositions(
          model.getPositionAt(start),
          model.getPositionAt(end),
        );
        final [id] = model.deltaDecorations(const [], [at(range, plain)]);
        // An edit elsewhere makes the model read the offsets.
        model.applyEdits([const .new(range: Range(1, 1, 1, 1), text: 'x\n')]);
        expect(
          model.getDecorationRange(id),
          Range(
            range.startLineNumber + 1,
            range.startColumn,
            range.endLineNumber + 1,
            range.endColumn,
          ),
          reason: '$start to $end',
        );
        model
          ..deltaDecorations([id], const [])
          ..applyEdits([const .new(range: Range(1, 1, 2, 1), text: '')]);
      }
    }
  });

  test('a range that is in the text stays the same object', () {
    final model = create('one\ntwo');
    for (final range in const [
      Range(1, 1, 1, 1),
      Range(1, 1, 1, 4),
      Range(1, 2, 2, 1),
      Range(1, 4, 2, 4),
    ]) {
      final [id] = model.deltaDecorations(const [], [at(range, plain)]);
      expect(model.getDecorationRange(id), same(range));
    }
  });

  test('another line ending leaves each range where it was', () {
    final model = create('one\ntwo\nthree');
    const ranges = [Range(1, 2, 3, 2), Range(2, 1, 2, 4), Range(3, 5, 3, 6)];
    final ids = model.deltaDecorations(const [], [
      for (final range in ranges) at(range, plain),
    ], ownerId: 2);
    List<Range?> now() => ids.map(model.getDecorationRange).toList();
    // The edits make the model forget the ranges, so that it needs them again.
    model
      ..applyEdits([_insert(1, 1, 'x')])
      ..applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 2), text: ''),
      ])
      ..setEol(.crlf);
    expect(now(), ranges);
    expect(model.getLineDecorations(2), hasLength(2));
    model.applyEdits([_insert(1, 1, '\n')]);
    expect(now(), const [
      Range(2, 2, 4, 2),
      Range(3, 1, 3, 4),
      Range(4, 5, 4, 6),
    ]);
  });

  test('another line ending keeps the decorations of the last lines', () {
    // They are behind the end that the text had before.
    final model = create('\n' * 100);
    final ids = model.deltaDecorations(const [], [
      for (var line = 1; line <= 101; line++)
        at(Range(line, 1, line, 1), plain),
    ]);
    model.setEol(.crlf);
    for (var line = 1; line <= 101; line++) {
      expect(model.getLineDecorations(line).single.id, ids[line - 1]);
    }
  });

  test('a tracked range takes a new stickiness', () {
    final model = create('one');
    const range = Range(1, 2, 1, 3);
    final id = model.setTrackedRange(null, range, .neverGrowsWhenTypingAtEdges);
    model
      ..setTrackedRange(id, range, .alwaysGrowsWhenTypingAtEdges)
      ..applyEdits([_insert(1, 3, 'b')]);
    expect(model.getTrackedRange(id!), const Range(1, 2, 1, 4));
  });

  test('a tracked range grows as it says', () {
    final model = create('one');
    final ids = [
      for (final stickiness in TrackedRangeStickiness.values)
        model.setTrackedRange(null, const Range(1, 2, 1, 3), stickiness)!,
    ];
    model
      ..applyEdits([_insert(1, 3, 'b')])
      ..applyEdits([_insert(1, 2, 'a')]);
    // Always, never, only before, only after.
    expect(ids.map(model.getTrackedRange), const [
      Range(1, 2, 1, 5),
      Range(1, 3, 1, 4),
      Range(1, 2, 1, 4),
      Range(1, 3, 1, 5),
    ]);
  });

  // As upstream. The offsets of the range are the same then, but the range is
  // not empty until the next edit.
  test('injected text between \\r and \\n stays when these become \\n', () {
    final model = create('axyb\r\nc');
    model.deltaDecorations(const [], [
      at(
        const Range(1, 3, 1, 4),
        .new(
          description: 'x',
          after: const .new(content: 'x'),
        ),
      ),
    ]);
    model.applyEdits(const [.new(range: Range(1, 2, 1, 4), text: '\r\n')]);
    List<Range> injected() => [
      for (final decoration in model.getInjectedTextDecorations())
        decoration.range,
    ];
    expect(injected(), const [Range(1, 3, 2, 1)]);
    model.setEol(.lf);
    expect(injected(), const [Range(1, 3, 2, 1)]);
  });

  test('injected text at an empty range shows only if it says so', () {
    final model = create('one');
    const empty = Range(1, 2, 1, 2);
    for (final show in [false, true]) {
      model.deltaDecorations(const [], [
        at(
          empty,
          ModelDecorationOptions(
            description: '$show',
            showIfCollapsed: show,
            after: const .new(content: 'x'),
          ),
        ),
      ]);
    }
    expect(names(model.getInjectedTextDecorations()), ['true']);
    expect(model.getLineInjectedText(1), hasLength(1));
    model.deltaDecorations(const [], [
      at(
        const Range(1, 1, 1, 1),
        ModelDecorationOptions(
          description: 'at the start',
          showIfCollapsed: true,
          before: const .new(content: 'x'),
        ),
      ),
    ], ownerId: 1);
    expect(
      [for (final text in model.getLineInjectedText(1)) text.column],
      [1, 2],
    );
    expect(names(model.getInjectedTextDecorations(ownerId: 2)), ['true']);
    model.removeAllDecorationsWithOwnerId(1);
    // The others give every decoration.
    expect(names(model.getAllDecorations()), ['false', 'true']);
  });

  test('injected text inside a line ending is in no line', () {
    final model = create('ab\r\ncd\r\nef');
    for (final range in const [
      Range(1, 1, 1, 3),
      Range(1, 3, 1, 3),
      Range(1, 3, 2, 1),
      Range(3, 1, 3, 1),
    ]) {
      model.deltaDecorations(const [], [
        at(
          range,
          ModelDecorationOptions(
            description: '$range',
            showIfCollapsed: true,
            stickiness: .alwaysGrowsWhenTypingAtEdges,
            before: .new(content: 'b $range'),
            after: .new(content: 'a $range'),
          ),
        ),
      ]);
    }
    List<Object?> shown(List<LineInjectedText> texts) => [
      for (final text in texts)
        (text.lineNumber, text.column, text.options.content),
    ];
    void compare() {
      for (var from = 1; from <= model.lineCount; from++) {
        for (var to = from; to <= model.lineCount; to++) {
          expect(shown(model.getLinesInjectedText(from, to)), [
            for (var line = from; line <= to; line++)
              ...shown(model.getLineInjectedText(line)),
          ]);
        }
      }
    }

    compare();
    // The ends that were behind `ab` stay there, behind `\r`.
    model.applyEdits([
      const SingleEditOperation(range: Range(1, 1, 1, 3), text: 'x\n'),
    ]);
    compare();
    expect(shown(model.getLineInjectedText(1)), isNotEmpty);
    // They also stay when the line ending has only one character.
    model.setEol(.lf);
    compare();

    final other = create('abcd\r\nef');
    other.deltaDecorations(const [], [
      at(
        const Range(1, 2, 1, 5),
        ModelDecorationOptions(
          description: 'test',
          before: const .new(content: 'b'),
        ),
      ),
    ]);
    other
      ..applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 4), text: '\n'),
      ])
      ..setEol(.lf);
    expect(other.getLinesInjectedText(1, 2), isEmpty);
    expect(other.getLinesInjectedText(1, 3), isEmpty);
  });

  test('the injected text of several lines is that of each of them', () {
    final model = create('one\ntwo\n\nfour\nfive');
    expect(model.getLinesInjectedText(1, 5), isEmpty);
    expect(() => model.getLinesInjectedText(0, 1), throwsA(anything));
    expect(() => model.getLinesInjectedText(5, 6), throwsA(anything));
    for (final (owner, range) in const [
      (0, Range(1, 1, 5, 2)),
      (1, Range(2, 4, 3, 1)),
      (2, Range(2, 2, 2, 2)),
      (1, Range(2, 2, 2, 2)),
      (0, Range(4, 1, 4, 3)),
    ]) {
      model.deltaDecorations(const [], [
        at(
          range,
          ModelDecorationOptions(
            description: 'of $owner',
            showIfCollapsed: true,
            before: .new(content: 'b$owner'),
            after: .new(content: 'a$owner'),
          ),
        ),
      ], ownerId: owner);
    }
    List<Object?> shown(Iterable<LineInjectedText> texts) => [
      for (final text in texts)
        (text.ownerId, text.lineNumber, text.column, text.options.content),
    ];
    for (final owner in [0, 1, 2, 3]) {
      for (var from = 1; from <= 5; from++) {
        for (var to = from; to <= 5; to++) {
          expect(
            shown(model.getLinesInjectedText(from, to, ownerId: owner)),
            shown([
              for (var line = from; line <= to; line++)
                ...model.getLineInjectedText(line, ownerId: owner),
            ]),
          );
        }
      }
    }
    expect(
      shown(model.getLinesInjectedText(1, 5)),
      shown(model.getLinesInjectedText(1, 5, ownerId: 0)),
    );
    expect(shown(model.getLinesInjectedText(2, 4, ownerId: 1)), [
      (1, 2, 2, 'b1'),
      (1, 2, 2, 'a1'),
      (1, 2, 4, 'b1'),
      (1, 3, 1, 'a1'),
      (0, 4, 1, 'b0'),
      (0, 4, 3, 'a0'),
    ]);
  });
}

SingleEditOperation _insert(int lineNumber, int column, String text) =>
    .new(range: Range(lineNumber, column, lineNumber, column), text: text);

/// Writes down the lines whose injected text has changed.
class _ViewModel(final List<Object> _log) implements IViewModel {
  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    if (event is ModelInjectedTextChangedEvent) {
      _log.add(
        'text ${event.changes.map((change) => change.lineNumber).join(', ')}',
      );
    }
  }

  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {
    if (event is ModelInjectedTextChangedEvent) {
      _log.add('told');
    }
  }
}
