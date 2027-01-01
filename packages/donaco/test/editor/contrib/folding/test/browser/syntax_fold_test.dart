// Upstream: src/vs/editor/contrib/folding/test/browser/syntaxFold.test.ts
import 'dart:async';

import 'package:donaco/src/base/common/cancellation.dart';
import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/region_provider.dart';
import 'package:donaco/src/editor/contrib/folding/browser/syntax_range_provider.dart';
import 'package:test/test.dart';

import '../../../../test/common/test_text_model.dart';

class TestFoldingRangeProvider(
  final ITextModel _model,
  final FutureOr<List<FoldingRange>?> Function() _answer,
) with FoldingRangeProviderDefaults {
  final _onDidChange = Emitter<void>();

  @override
  Event<void> get onDidChange => _onDidChange.event;

  void change() => _onDidChange.fire(null);

  bool get hasListeners => _onDidChange.hasListeners;

  @override
  ProviderResult<List<FoldingRange>> provideFoldingRanges(
    ITextModel model,
    CancellationToken token,
  ) => model == _model ? _answer() : null;
}

/// Gives always the same answer.
class _Fallback(final FoldingRegions _regions) implements IRegionProvider {
  bool isDisposed = false;

  @override
  FoldingRegions compute(CancellationToken token) => _regions;

  @override
  void dispose() => isDisposed = true;
}

void main() {
  FoldingRange r(int start, int end, [FoldingRangeKind? kind]) =>
      FoldingRange(start, end, kind: kind);

  List<(int, int)>? linesOf(FoldingRegions? regions) => regions == null
      ? null
      : [
          for (var i = 0; i < regions.length; i++)
            (regions.getStartLineNumber(i), regions.getEndLineNumber(i)),
        ];

  ITextModel createText(int lineCount) {
    final text = createTextModel('\n' * (lineCount - 1));
    addTearDown(text.dispose);
    return text;
  }

  SyntaxRangeProvider createProvider(
    ITextModel text,
    List<FutureOr<List<FoldingRange>?> Function()> answers, {
    int limit = 5000,
    IRegionProvider? fallback,
  }) {
    final provider = SyntaxRangeProvider(
      text,
      [for (final answer in answers) TestFoldingRangeProvider(text, answer)],
      FoldingLimit(() => limit),
      fallback: fallback,
      onDidChange: () {},
    );
    addTearDown(provider.dispose);
    return provider;
  }

  test('Limit by nesting level', () async {
    final lines = [
      /* 1*/ '{',
      /* 2*/ '  A',
      /* 3*/ '  {',
      /* 4*/ '    {',
      /* 5*/ '      B',
      /* 6*/ '    }',
      /* 7*/ '    {',
      /* 8*/ '      A',
      /* 9*/ '      {',
      /* 10*/ '         A',
      /* 11*/ '      }',
      /* 12*/ '      {',
      /* 13*/ '        {',
      /* 14*/ '          {',
      /* 15*/ '             A',
      /* 16*/ '          }',
      /* 17*/ '        }',
      /* 18*/ '      }',
      /* 19*/ '    }',
      /* 20*/ '  }',
      /* 21*/ '}',
      /* 22*/ '{',
      /* 23*/ '  A',
      /* 24*/ '}',
    ];

    final r1 = r(1, 20); //0
    final r2 = r(3, 19); //1
    final r3 = r(4, 5); //2
    final r4 = r(7, 18); //2
    final r5 = r(9, 10); //3
    final r6 = r(12, 17); //4
    final r7 = r(13, 16); //5
    final r8 = r(14, 15); //6
    final r9 = r(22, 23); //0

    final model = createTextModel(lines.join('\n'));
    addTearDown(model.dispose);
    final ranges = [r1, r2, r3, r4, r5, r6, r7, r8, r9];
    final providers = [TestFoldingRangeProvider(model, () => ranges)];

    Future<void> assertLimit(
      int maxEntries,
      List<FoldingRange> expectedRanges,
      String message,
    ) async {
      final foldingRangesLimit = FoldingLimit(() => maxEntries);
      final syntaxRangeProvider = SyntaxRangeProvider(
        model,
        providers,
        foldingRangesLimit,
        onDidChange: () {},
      );
      addTearDown(syntaxRangeProvider.dispose);
      final actual = await syntaxRangeProvider.compute(CancellationToken.none);
      expect(
        foldingRangesLimit.limited,
        9 <= maxEntries ? null : maxEntries,
        reason: 'limited',
      );
      expect(linesOf(actual), [
        for (final FoldingRange(:start, :end) in expectedRanges) (start, end),
      ], reason: message);
    }

    await assertLimit(1000, [r1, r2, r3, r4, r5, r6, r7, r8, r9], '1000');
    await assertLimit(9, [r1, r2, r3, r4, r5, r6, r7, r8, r9], '9');
    await assertLimit(8, [r1, r2, r3, r4, r5, r6, r7, r9], '8');
    await assertLimit(7, [r1, r2, r3, r4, r5, r6, r9], '7');
    await assertLimit(6, [r1, r2, r3, r4, r5, r9], '6');
    await assertLimit(5, [r1, r2, r3, r4, r9], '5');
    await assertLimit(4, [r1, r2, r3, r9], '4');
    await assertLimit(3, [r1, r2, r9], '3');
    await assertLimit(2, [r1, r9], '2');
    await assertLimit(1, [r1], '1');
    await assertLimit(0, [], '0');
  });

  group('Ours:', () {
    test('providers that answer at once give no future', () {
      final provider = createProvider(createText(9), [
        () => [r(2, 4)],
        () => null,
      ]);
      final regions = provider.compute(CancellationToken.none);
      expect(linesOf(regions as FoldingRegions?), [(2, 4)]);
    });

    test('the better provider counts at the same line, '
        'also when it answers last', () async {
      final provider = createProvider(createText(9), [
        () => Future.delayed(
          const Duration(milliseconds: 1),
          () => [r(5, 9), r(1, 3, .comment)],
        ),
        () async => [r(1, 9, .imports), r(4, 9)],
      ]);
      final regions = (await provider.compute(CancellationToken.none))!;
      expect(linesOf(regions), [(1, 3), (4, 9), (5, 9)]);
      expect(regions.getKind(0), FoldingRangeKind.comment);
    });

    test('ranges that are not in the text are left out', () {
      final provider = createProvider(createText(9), [
        () => [r(0, 3), r(2, 2), r(4, 3), r(5, 9), r(6, 10)],
      ]);
      expect(
        linesOf(provider.compute(CancellationToken.none) as FoldingRegions?),
        [(5, 9)],
      );
    });

    test('of too many ranges those deeper than 30 levels go first', () {
      // Each one lies in the one before.
      List<(int, int)>? keep(int count, int limit) => linesOf(
        createProvider(createText(80), [
          () => [for (var i = 1; i <= count; i++) r(i, 81 - i)],
        ], limit: limit).compute(CancellationToken.none) as FoldingRegions?,
      );
      expect(keep(33, 33), hasLength(33));
      // Of the levels from 0 to 30 each has one, and there is room for one more.
      expect(keep(33, 32), hasLength(31));
    });

    test('an error of a provider is reported, the others count', () async {
      final errors = <Object>[];
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      final provider = createProvider(createText(9), [
        () => throw 'at once',
        () async => throw 'later',
        () => [r(2, 4)],
      ]);
      expect(linesOf(await provider.compute(CancellationToken.none)), [(2, 4)]);
      expect(errors, ['at once', 'later']);
    });

    test('without an answer the fallback is asked, '
        'not with an empty one', () async {
      final fallback = _Fallback(.fromRanges(const [FoldRange(1, 2)]));
      final text = createText(9);
      final none = createProvider(text, [() => null], fallback: fallback);
      expect(linesOf(await none.compute(CancellationToken.none)), [(1, 2)]);
      final empty = createProvider(text, [() => []], fallback: fallback);
      expect(linesOf(await empty.compute(CancellationToken.none)), <Object>[]);
      none.dispose();
      expect(fallback.isDisposed, true);
    });

    test('an answer after the cancellation or '
        'the end of the text is dropped', () async {
      final text = createText(9);
      final fallback = _Fallback(.fromRanges(const [FoldRange(1, 2)]));
      for (final answer in [
        null,
        [r(2, 4)],
      ]) {
        final answers = Completer<List<FoldingRange>?>();
        final provider = createProvider(text, [
          () => answers.future,
        ], fallback: fallback);
        final source = CancellationTokenSource();
        addTearDown(source.dispose);
        final regions = provider.compute(source.token);
        source.cancel();
        answers.complete(answer);
        expect(await regions, null);
      }
      final answers = Completer<List<FoldingRange>?>();
      final provider = createProvider(text, [
        () => answers.future,
      ], fallback: fallback);
      final regions = provider.compute(CancellationToken.none);
      text.dispose();
      answers.complete([r(2, 4)]);
      expect(await regions, null);
    });

    test('tells when a provider has other ranges, until its end', () {
      final text = createText(9);
      final source = TestFoldingRangeProvider(text, () => null);
      var changes = 0;
      final provider = SyntaxRangeProvider(
        text,
        [source],
        FoldingLimit(() => 10),
        onDidChange: () => changes++,
      );
      source.change();
      expect(changes, 1);
      provider.dispose();
      expect(source.hasListeners, false);
    });
  });
}
