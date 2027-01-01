import 'dart:math';

import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/editor/common/core/edit_operation.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/selection.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/hidden_range_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:test/test.dart';

import '../../../../test/common/test_text_model.dart';
import 'test_decoration_provider.dart';

const _kLines = ['a', '  b', '    c', '  d', '', 'e', '\tf'];

void main() {
  TextModel open(String content) {
    final text = createTextModel(content);
    addTearDown(text.dispose);
    return text;
  }

  FoldingModel createModel(ITextModel text, [IDecorationProvider? provider]) {
    final model = FoldingModel(text, provider ?? TestDecorationProvider(text));
    addTearDown(model.dispose);
    return model;
  }

  FoldingRegions regionsOf(ITextModel text) =>
      computeRanges(text, offSide: false);

  List<Object?> statesOf(FoldingModel model) => [
    '${model.regions}',
    for (final state in model.getMemento())
      (
        state.startLineNumber,
        state.endLineNumber,
        state.isCollapsed,
        state.source,
        state.checksum,
      ),
  ];

  test('following the edits by lines gives what the decorations give', () {
    final random = Random(11);
    var folded = 0;
    for (var round = 0; round < 250; round++) {
      final text = open(
        [for (var i = 0; i < 16; i++) _kLines[random.nextInt(7)]].join('\n'),
      );
      final provider = _OwnDecorations(text);
      final model = createModel(text, provider);
      // Hears of no edit, and so asks for each decoration.
      final slowProvider = _OwnDecorations(text);
      final slow = createModel(_SilentText(text), slowProvider);

      void update() {
        final found = regionsOf(text);
        final cursors = SelectedLines([
          Selection.fromPositions(Position(1 + random.nextInt(20), 1)),
        ]);
        for (final it in [model, slow]) {
          it.update(found, cursors);
        }
      }

      void toggle() {
        if (model.regions.length == 0) return;
        final index = random.nextInt(model.regions.length);
        for (final it in [model, slow]) {
          it.toggleCollapseState([it.regions.toRegion(index)]);
        }
      }

      SingleEditOperation editFrom(int first) {
        final line = min(first, text.lineCount);
        final end = min(line + random.nextInt(3), text.lineCount);
        return SingleEditOperation(
          range: Range(
            line,
            1 + random.nextInt(text.getLineMaxColumn(line)),
            end,
            text.getLineMaxColumn(end),
          ),
          text: [
            for (var i = random.nextInt(3); i >= 0; i--)
              _kLines[random.nextInt(7)],
          ].join('\n'),
        );
      }

      // A listener that edits again, asks or folds, in front of the models or behind them.
      var mayEdit = 0;
      final listener = text.onDidChangeContent.listen((_) {
        switch (random.nextInt(8)) {
          case 0 when mayEdit-- > 0:
            text.applyEdits([editFrom(1 + random.nextInt(16))]);
          case 1:
            expect(statesOf(model), statesOf(slow));
        }
      });
      addTearDown(listener.dispose);

      update();
      for (var step = 0; step < 14; step++) {
        mayEdit = 1;
        switch (random.nextInt(12)) {
          case 0 || 1 || 2:
            toggle();
          case 3:
            text.undo();
          case 4:
            text.redo();
          case 5:
            text.pushEol(text.eol == '\n' ? .crlf : .lf);
          case 6 when random.nextInt(4) == 0:
            text.setValue('a\n  b\nc\n  d\n    e');
          case 7:
            update();
          case 8:
            // More than are followed
            for (var i = 0; i < 20; i++) {
              text.applyEdits([
                .insert(Position(1 + random.nextInt(text.lineCount), 1), 'x'),
              ]);
            }
          default:
            final first = 1 + random.nextInt(6);
            text.pushEditOperations(null, [
              editFrom(first),
              for (final line in [first + 4, first + 8])
                if (line <= text.lineCount && random.nextBool()) editFrom(line),
            ], null);
        }
        expect(statesOf(model), statesOf(slow));
        if (random.nextBool()) {
          update();
          expect(provider.shown, slowProvider.shown);
          expect(provider.shown, provider.expectedFor(model.regions));
          folded += model.getMemento().length;
        }
      }
    }
    expect(folded, greaterThan(1000));
  });

  test('a decoration that is right is not touched', () {
    final text = open('a\n  b\nc\n  d\ne\n  f');
    final provider = _OwnDecorations(text);
    final model = createModel(text, provider)..update(regionsOf(text));
    var changes = 0;
    void edit(SingleEditOperation edit) {
      text.applyEdits([edit]);
      changes = 0;
      final listener = text.onDidChangeDecorations.listen((_) => changes++);
      model.update(regionsOf(text));
      listener.dispose();
    }

    edit(.insert(const Position(3, 1), 'x\n'));
    edit(.insert(const Position(2, 4), 'x'));
    expect(changes, 0);
    expect(provider.shown, provider.expectedFor(model.regions));
    // Another first line, as long as before
    edit(const SingleEditOperation(range: Range(4, 1, 4, 2), text: 'y'));
    expect(changes, 0);
    // Its decoration begins in front of the letter now, and the region behind it.
    edit(const SingleEditOperation(range: Range(1, 2, 1, 2), text: 'x'));
    expect(changes, 1);
    expect(provider.shown, provider.expectedFor(model.regions));
  });

  group('The model asks for no decoration', () {
    late TextModel text;
    late _CountingText counting;
    late FoldingModel model;

    /// How often it has asked to find its regions again.
    int asked() {
      counting.asked = 0;
      model.update(regionsOf(text));
      return counting.asked;
    }

    void start() {
      text = open('a\n  b\n  c\n  d\ne\n  f');
      counting = _CountingText(text);
      model = createModel(counting, _OwnDecorations(text))
        ..update(regionsOf(text));
    }

    setUp(start);

    /// Each in another line than the one before.
    void edit(int times) {
      for (var i = 0; i < times; i++) {
        text.applyEdits([.insert(Position(2 + i % 2, 4), 'x')]);
      }
    }

    test('up to a number of edits', () {
      edit(1);
      expect(asked(), 0);
      edit(16);
      expect(asked(), 0);
      edit(17);
      expect(asked(), greaterThan(0));
      // And again when all was found anew
      edit(1);
      expect(asked(), 0);
    });

    test('however many letters come in one line', () {
      for (var i = 0; i < 40; i++) {
        text.applyEdits([.insert(const Position(2, 1), ' ')]);
      }
      expect(asked(), 0);
    });

    test('because of another end of the lines', () {
      edit(16);
      text.pushEol(.crlf);
      expect(asked(), 0);
    });

    test('when it was asked for regions before it heard of the edit', () {
      text = open('a\n  b\n  c\n  d\ne\n  f');
      counting = _CountingText(text);
      late final listener = text.onDidChangeContent.listen((_) {
        model.update(regionsOf(text));
      });
      addTearDown(() => listener.dispose());
      listener;
      model = createModel(counting, _OwnDecorations(text))
        ..update(regionsOf(text));
      edit(1);
      listener.dispose();
      edit(1);
      expect(asked(), 0);
    });
  });

  test(
    'regions that were found between two edits move with the second only',
    () {
      final text = open('a\n  b\nc\n  d');
      final model = createModel(text)..update(regionsOf(text));
      text.pushEditOperations(null, [.insert(const Position(1, 1), 'x\n')], (
        _,
      ) {
        // Nobody has heard of the first edit yet.
        model
          ..update(regionsOf(text))
          ..toggleCollapseState([model.regions.toRegion(1)]);
        text.applyEdits([.insert(const Position(1, 1), 'y\n')]);
        return null;
      });
      expect(text.getLinesContent(), ['y', 'x', 'a', '  b', 'c', '  d']);
      final state = model.getMemento().single;
      expect((state.startLineNumber, state.endLineNumber), (5, 6));
    },
  );

  group('A state', () {
    test('has the checksum of VS Code', () {
      // Computed by its getLinesChecksum
      final text = open('a\n  return 1;\n  z');
      final model = createModel(text)..update(regionsOf(text));
      model.toggleCollapseState([model.regions.toRegion(0)]);
      expect(model.getMemento().single.checksum, -352055);
    });

    test('comes back only for the lines that it has hidden', () {
      final text = open('a\n  b\n  c\nd\n  e');
      final model = createModel(text)..update(regionsOf(text));
      model.setCollapsedDown(isCollapsed: true);
      final state = model.getMemento();
      expect(state, hasLength(2));
      final other = open('a\n  b\n  x\nd\n  e');
      final found = createModel(other)
        ..update(regionsOf(other))
        ..applyMemento(state);
      expect('${found.regions}', '[ -] 1/3, [ +] 4/5');
    });

    test('is empty after the end', () {
      final text = open('a\n  b');
      final model = createModel(text)..update(regionsOf(text));
      model.toggleCollapseState([model.regions.toRegion(0)]);
      model.dispose();
      text.applyEdits([.insert(const Position(1, 1), 'x')]);
      expect(model.getMemento(), isEmpty);
      model.toggleAtLines([1]);
      expect(text.getAllDecorations(), isEmpty);
    });
  });

  test('a region to come back to is folded if nothing else is said', () {
    final text = open('a\n  b\nc\n  d');
    final model = createModel(text)
      ..update(regionsOf(text))
      ..applyMemento(const [FoldMemento(startLineNumber: 3, endLineNumber: 4)]);
    expect('${model.regions}', '[ -] 1/2, [ +] 3/4');
  });

  test('the hidden lines are told when there are some, as whole lines', () {
    final text = open('a\n  b\n  c\nd\n  e');
    final model = createModel(text);
    final hidden = HiddenRangeModel(model);
    addTearDown(hidden.dispose);
    final heard = <List<Range>>[];
    hidden.onDidChange.listen(heard.add);
    expect(hidden.isOutdated, false);
    model.update(regionsOf(text));
    expect(heard, isEmpty);
    model.toggleCollapseState([model.getRegionAtLine(1)!]);
    expect(heard, [
      [const Range(2, 1, 3, 1)],
    ]);
  });

  test('there is no next region behind the last one', () {
    int? next(String content, int lineNumber) {
      final text = open(content);
      final model = createModel(text)..update(regionsOf(text));
      return model.getNextFoldLine(lineNumber);
    }

    expect(next('a\n  b\nc\n  d', 1), 3);
    expect(next('a\n  b\nc\n  d', 3), isNull);
    // VS Code goes to the first line.
    expect(next('a\n  b\n  c\n    d', 3), isNull);
  });

  test('only the region at a line is toggled if nothing else is said', () {
    final text = open('a\n  b\n    c\n      d');
    final model = createModel(text)..update(regionsOf(text));
    model.toggleAtLines([1]);
    expect('${model.regions}', '[ +] 1/4, [ -] 2/4, [ -] 3/4');
    model
      ..toggleAtLines([1])
      ..toggleAtLines([1], levels: 2);
    expect('${model.regions}', '[ +] 1/4, [ +] 2/4, [ -] 3/4');
  });

  test('a region that is gone is not toggled', () {
    final text = open('a\n  b\nc\n  d');
    final model = createModel(text)..update(regionsOf(text));
    final last = model.regions.toRegion(1);
    text.applyEdits([
      const SingleEditOperation(range: Range(3, 1, 4, 4), text: ''),
    ]);
    model
      ..update(regionsOf(text))
      ..toggleCollapseState([last]);
    expect('${model.regions}', '[ -] 1/3');
  });

  test('nothing changes when another text is shown', () {
    final text = open('a\n  b');
    final provider = _OwnDecorations(text);
    final model = createModel(text, provider)..update(regionsOf(text));
    final region = model.regions.toRegion(0);
    provider.isShown = false;
    var changes = 0;
    model.onDidChange.listen((_) => changes++);
    model
      ..toggleCollapseState([region])
      ..update(.empty());
    expect('${model.regions}', '[ -] 1/2');
    expect(changes, 0);
  });

  test('the hidden lines are told before who asks for them in a listener', () {
    final text = open('a\n  b\nc\n  d');
    final model = createModel(text)..update(regionsOf(text));
    final hidden = HiddenRangeModel(model);
    addTearDown(hidden.dispose);
    final heard = <String>[];
    hidden.onDidChange.listen((ranges) {
      heard.add('$ranges');
      // Folds the other one as well.
      if (ranges.length == 1) {
        model.toggleCollapseState([model.regions.toRegion(1)]);
      }
    });
    model.toggleCollapseState([model.regions.toRegion(0)]);
    expect(heard, ['[[2,1 -> 2,1]]', '[[2,1 -> 2,1], [4,1 -> 4,1]]']);
    expect(hidden.hiddenRanges, hasLength(2));
  });
}

/// Keeps the decorations of one model apart from those of another.
class _OwnDecorations(final TextModel _text) implements IDecorationProvider {
  static final _looks = {
    for (final isCollapsed in [false, true])
      for (final isHidden in [false, true])
        for (final isManual in [false, true])
          (isCollapsed, isHidden, isManual): ModelDecorationOptions(
            description: '$isCollapsed $isHidden $isManual',
          ),
  };

  final _owner = Object();
  late final int _id = _owner.hashCode;
  bool isShown = true;

  @override
  ModelDecorationOptions getDecorationOptions({
    required bool isCollapsed,
    required bool isHidden,
    required bool isManual,
  }) => _looks[(isCollapsed, isHidden, isManual)]!;

  @override
  T? changeDecorations<T>(
    T Function(IModelDecorationsChangeAccessor accessor) change,
  ) => isShown ? _text.changeDecorations(change, ownerId: _id) : null;

  List<String> get shown => [
    for (final it in _text.getAllDecorations(ownerId: _id))
      '${it.range} ${it.options.description}',
  ]..sort();

  List<String> expectedFor(FoldingRegions regions) {
    var hiddenEnd = -1;
    final result = <String>[];
    for (var i = 0; i < regions.length; i++) {
      final start = regions.getStartLineNumber(i);
      final end = regions.getEndLineNumber(i);
      final look =
          _looks[(
            regions.isCollapsed(i),
            end <= hiddenEnd,
            regions.getSource(i) != .provider,
          )]!;
      final range = Range(
        start,
        _text.getLineMaxColumn(start),
        end,
        _text.getLineMaxColumn(end),
      );
      result.add('$range ${look.description}');
      if (regions.isCollapsed(i)) hiddenEnd = max(hiddenEnd, end);
    }
    return result..sort();
  }
}

/// Counts how often somebody asks where a decoration is.
class _CountingText(super._text) extends _SilentText {
  int asked = 0;

  @override
  Event<ModelContentChangedEvent> get onDidChangeContent =>
      _text.onDidChangeContent;

  @override
  Range? getDecorationRange(String id) {
    asked++;
    return super.getDecorationRange(id);
  }
}

/// Tells of no edit.
class _SilentText(final TextModel _text) implements ITextModel {
  @override
  Event<ModelContentChangedEvent> get onDidChangeContent => Event.none;
  @override
  int get versionId => _text.versionId;
  @override
  int get lineCount => _text.lineCount;
  @override
  String getLineContent(int lineNumber) => _text.getLineContent(lineNumber);
  @override
  int getLineMaxColumn(int lineNumber) => _text.getLineMaxColumn(lineNumber);
  @override
  Range? getDecorationRange(String id) => _text.getDecorationRange(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
