import 'dart:math';

import 'package:donaco/src/base/common/cancellation.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/editor/common/core/edit_operation.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:donaco/src/editor/contrib/folding/browser/region_provider.dart';
import 'package:test/test.dart';

import '../../../../test/common/modes/test_language_configuration_service.dart';
import '../../../../test/common/test_text_model.dart';

const _lines = [
  ...['a', '  b', '    c', '\tt', '', '   ', '#region', '  #endregion', '//'],
];

FoldingRules _rules({bool offSide = false}) => FoldingRules(
  offSide: offSide,
  markers: FoldingMarkers(
    start: RegExp(r'^\s*#region'),
    end: RegExp(r'^\s*#endregion'),
  ),
);

({
  TextModel text,
  IndentRangeProvider provider,
  TestLanguageConfigurationService configurations,
})
_open(String content, [FoldingRules? rules]) {
  final configurations = TestLanguageConfigurationService();
  addTearDown(configurations.dispose);
  final registration = configurations.register(
    'a',
    LanguageConfiguration(folding: rules ?? _rules()),
  );
  addTearDown(registration.dispose);
  final text = createTextModel(
    content,
    languageId: 'a',
    languageConfigurationService: configurations,
  );
  addTearDown(text.dispose);
  final provider = IndentRangeProvider(
    text,
    configurations,
    FoldingLimit(() => 5000),
  );
  addTearDown(provider.dispose);
  return (text: text, provider: provider, configurations: configurations);
}

void main() {
  String read(IndentRangeProvider provider) =>
      '${provider.compute(CancellationToken.none)}';
  String readAnew(ITextModel text, [FoldingRules? rules]) =>
      '${computeRanges(text, offSide: (rules ??= _rules()).offSide, markers: rules.markers)}';

  test('after any edits it finds the same as anew', () {
    final random = Random(7);
    String content(int lines) =>
        [for (var i = 0; i < lines; i++) _lines[random.nextInt(_lines.length)]]
            .join('\n');
    for (var round = 0; round < 60; round++) {
      final (:text, :provider, configurations: _) = _open(content(20));
      var found = 0;
      for (var step = 0; step < 25; step++) {
        switch (random.nextInt(12)) {
          case 0:
            text.setValue(content(random.nextInt(30)));
          case 1:
            text.undo();
          case 2:
            text.redo();
          case 3:
            // Two events in one.
            text.changeDecorations((_) {});
            text.pushEditOperations(null, [
              const SingleEditOperation(
                range: Range(1, 1, 1, 1),
                text: '  x\n',
              ),
            ], null);
          default:
            final edits = <SingleEditOperation>[];
            var line = 1 + random.nextInt(4);
            while (line <= text.lineCount && edits.length < 5) {
              final end = min(line + random.nextInt(3), text.lineCount);
              edits.add(
                SingleEditOperation(
                  range: Range(
                    line,
                    1 + random.nextInt(text.getLineMaxColumn(line)),
                    end,
                    text.getLineMaxColumn(end),
                  ),
                  text: content(random.nextInt(4)),
                ),
              );
              line = end + 1 + random.nextInt(9);
            }
            text.pushEditOperations(null, edits, null);
        }
        if (random.nextBool()) {
          final regions = read(provider);
          expect(regions, readAnew(text));
          if (regions.isNotEmpty) found++;
        }
      }
      expect(found, greaterThan(0));
    }
  });

  test('a large insertion and a deletion in front of it', () {
    final (:text, :provider, configurations: _) = _open('a\n  b\nc\n  d\ne');
    expect(read(provider), '[ -] 1/2, [ -] 3/4');
    text.applyEdits([
      SingleEditOperation(range: const Range(4, 1, 4, 1), text: '  x\n' * 500),
    ]);
    expect(read(provider), '[ -] 1/2, [ -] 3/504');
    text.applyEdits([
      const SingleEditOperation(range: Range(1, 1, 3, 1), text: ''),
    ]);
    expect(read(provider), '[ -] 1/502');
    text.applyEdits([
      const SingleEditOperation(range: Range(503, 1, 503, 1), text: '  '),
    ]);
    expect(read(provider), '[ -] 1/503');
  });

  test('another size of a tab counts at once', () {
    final (:text, :provider, configurations: _) = _open('  a\n\tb\n  c');
    text.updateOptions(tabSize: 4);
    expect(read(provider), '[ -] 1/2');
    text.updateOptions(tabSize: 2);
    expect(read(provider), '');
  });

  test('other rules of the language count at once', () {
    final (:text, :provider, :configurations) = _open('#region\na\n#end\n\nb');
    expect(read(provider), '');
    configurations.register(
      'a',
      LanguageConfiguration(
        folding: FoldingRules(
          markers: FoldingMarkers(
            start: RegExp('#region'),
            end: RegExp('#end'),
          ),
        ),
      ),
    );
    expect(read(provider), '[ -] 1/3');
    text.dispose();
  });

  test('who asks before it has heard of an edit gets the new regions', () {
    final (:text, :provider, configurations: _) = _open('a\n  b\nc');
    final found = <String>[];
    // In front of the one of the provider, which listens from the first question on.
    final listener = text.onDidChangeContent.listen(
      (_) => found.add(read(provider)),
    );
    addTearDown(listener.dispose);
    expect(read(provider), '[ -] 1/2');
    text.applyEdits([
      const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\n  y\n'),
    ]);
    expect(found, ['[ -] 1/2, [ -] 3/4']);
    expect(read(provider), found.single);
  });

  test('after an edit it reads only the lines that have changed', () {
    final (:text, provider: _, :configurations) = _open('a\n  b\n' * 50);
    final counting = _CountingText(text);
    final provider = IndentRangeProvider(
      counting,
      configurations,
      FoldingLimit(() => 5000),
    );
    addTearDown(provider.dispose);
    List<int> reads() {
      expect(read(provider), readAnew(text));
      final reads = [...counting.reads];
      counting.reads.clear();
      return reads;
    }

    void Function() edit(Range range, String inserted) =>
        () => text.pushEditOperations(null, [
          SingleEditOperation(range: range, text: inserted),
        ], null);
    expect(reads(), hasLength(101));
    expect(reads(), isEmpty);
    for (final (act, expected) in [
      (edit(const Range(7, 1, 7, 1), 'x'), [7]),
      (edit(const Range(9, 1, 9, 1), 'x\ny'), [10, 9]),
      (edit(const Range(3, 1, 5, 1), ''), [3]),
      (text.undo, hasLength(lessThan(10))),
      (text.redo, hasLength(lessThan(10))),
      (() => text.setEol(.crlf), isEmpty),
      (edit(const Range(1, 1, 1, 1), 'x'), [1]),
      (() => text.setValue('a\n  b'), [2, 1]),
    ]) {
      act();
      expect(reads(), expected);
    }
  });

  test('the same regions after an edit that changes no indentation', () {
    final (:text, :provider, configurations: _) = _open('a\n  b\n    c');
    final regions = provider.compute(CancellationToken.none);
    void type(Range range, String inserted) =>
        text.applyEdits([SingleEditOperation(range: range, text: inserted)]);
    type(const Range(2, 4, 2, 4), 'x');
    type(const Range(3, 1, 3, 2), ' ');
    expect(provider.compute(CancellationToken.none), same(regions));
    type(const Range(2, 1, 2, 1), ' ');
    final others = provider.compute(CancellationToken.none);
    expect(others, isNot(same(regions)));
    expect('$others', '$regions');
    type(const Range(3, 1, 3, 6), '#region');
    type(const Range(3, 8, 3, 8), 'x');
    expect(read(provider), '[ -] 1/2');
  });

  test('a large text is read in parts', () async {
    final (:text, :provider, :configurations) = _open('a\n  b\n' * 12000);
    final found = provider.compute(CancellationToken.none);
    expect(found, isA<Future<FoldingRegions?>>());
    text.applyEdits([
      const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\n'),
      const SingleEditOperation(range: Range(20000, 1, 20000, 3), text: ''),
    ]);
    expect('${await found}', readAnew(text));
    expect(provider.compute(CancellationToken.none), isA<FoldingRegions>());

    final other = IndentRangeProvider(
      text,
      configurations,
      FoldingLimit(() => 5000),
    );
    final source = CancellationTokenSource();
    final cancelled = other.compute(source.token);
    source.cancel();
    expect(await cancelled, isNull);
    final unwanted = other.compute(CancellationToken.none);
    other.dispose();
    expect(await unwanted, isNull);
  });

  test('of two markers in a line the first one counts', () {
    FoldingRules rules({required bool caseSensitive}) => FoldingRules(
      markers: FoldingMarkers(
        start: RegExp('<'),
        end: RegExp('>', caseSensitive: caseSensitive),
      ),
    );
    final text = createTextModel('a\n<>\nb\n><\nc');
    addTearDown(text.dispose);
    expect(readAnew(text, rules(caseSensitive: true)), '[ -] 2/4');
    // With other flags the start is looked for first, as in VS Code.
    expect(readAnew(text, rules(caseSensitive: false)), '');
  });

  test('deep regions are the first to go when there are too many', () {
    final text = createTextModel(
      ['a', '${' ' * 999}b', '${' ' * 1000}c', '${' ' * 1001}d'].join('\n'),
    );
    addTearDown(text.dispose);
    for (final (limit, expected) in [
      (3, '[ -] 1/4, [ -] 2/4, [ -] 3/4'),
      (2, '[ -] 1/4, [ -] 2/4'),
      (1, '[ -] 1/4'),
    ]) {
      expect(
        '${computeRanges(text, offSide: false, limit: FoldingLimit(() => limit))}',
        expected,
      );
    }
  });

  test('tells when there are more than the limit', () {
    var most = 1;
    final limit = FoldingLimit(() => most);
    addTearDown(limit.dispose);
    final heard = <(int, int?)>[];
    limit.onDidChange.listen((_) => heard.add((limit.computed, limit.limited)));
    final text = createTextModel('a\n  b\nc\n  d');
    addTearDown(text.dispose);
    void compute() => computeRanges(text, offSide: false, limit: limit);
    compute();
    compute();
    most = 2;
    compute();
    expect(heard, [(2, 1), (2, null)]);
  });
}

/// Tells which lines were read.
class _CountingText(final TextModel _text) implements ITextModel {
  final List<int> reads = [];

  @override
  String getLineContent(int lineNumber) {
    reads.add(lineNumber);
    return _text.getLineContent(lineNumber);
  }

  @override
  int get lineCount => _text.lineCount;
  @override
  int get versionId => _text.versionId;
  @override
  String get languageId => _text.languageId;
  @override
  TextModelResolvedOptions get options => _text.options;
  @override
  Event<ModelContentChangedEvent> get onDidChangeContent =>
      _text.onDidChangeContent;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
