import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_item.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import 'suggest_items.dart';

CompletionItem _item(String label) =>
    CompletionItem(label: label, kind: .method, insertText: label);

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const position = Position(1, 3);
  late CancellationTokenSource source;
  setUp(() => source = CancellationTokenSource());
  tearDown(() => source.dispose());

  test('the ranges have to be in the line of the cursor', () {
    bool isInvalid(Range? range, [Range? insertRange]) => SuggestItem(
      CompletionItem(
        label: 'foo',
        kind: .method,
        insertText: 'foo',
        range: range,
        insertRange: insertRange,
      ),
      SuggestAnswer(
        TestProvider.of([]),
        CompletionList([]),
        const Position(2, 3),
      ),
      defaultRange: const Range(2, 1, 2, 3),
      defaultInsertRange: const Range(2, 1, 2, 3),
    ).isInvalid;
    const here = Range(2, 1, 2, 3);
    expect(isInvalid(null), isFalse);
    expect(isInvalid(here), isFalse);
    expect(isInvalid(here, here), isFalse);
    expect(isInvalid(here, const Range(2, 1, 2, 2)), isFalse);
    for (final elsewhere in const [
      Range(1, 1, 2, 3),
      Range(2, 1, 3, 3),
      Range(1, 1, 1, 3),
    ]) {
      expect(isInvalid(elsewhere), isTrue);
      expect(isInvalid(elsewhere, here), isTrue);
      expect(isInvalid(here, elsewhere), isTrue);
    }
    expect(isInvalid(here, const Range(2, 2, 2, 3)), isTrue);
  });

  test('each letter has a bit, and the other characters share six', () {
    expect(charactersOf('a'), 1);
    expect(charactersOf('bz'), 1 << 1 | 1 << 25);
    expect(charactersOf('a', from: 1), 0);
    expect(charactersOf('abc', from: 1, to: 2), 1 << 1);
    expect(charactersOf('ab', to: 9), 1 | 1 << 1);
    expect(
      [
        for (var unit = 0x30; unit < 0x30 + 12; unit += 2)
          String.fromCharCode(unit),
      ].map(charactersOf),
      [for (var i = 0; i < 6; i++) 1 << (26 + i)],
    );
    expect(
      [
        for (final next in ['`', '{']) charactersOf(next) >> 26,
      ],
      [1, 1 << 1],
    );
    expect(charactersOf('σ'), charactersOf('ς'));
  });

  test('a letter whose lower case is longer', () {
    List<String> found(String typed) => createCompletionModel(
      [
        for (final label in ['info', 'is', 'İs', 'x'])
          createSuggestItem(label, 0),
      ],
      typed,
      characterCountDelta: typed.length,
    ).items.labels;
    expect(found('İ'), ['İs', 'info', 'is']);
    expect(found('İn'), ['İs']);
  });

  group('resolving', () {
    test('another label does not change what was found', () async {
      final item = const CompletionItem(
        label: 'foo',
        kind: .method,
        insertText: 'foo',
      );
      final provider = TestProvider(
        (_, _, _, _) => null,
        resolve: (_, _) => const CompletionItem(
          label: 'foobar(x)',
          kind: .method,
          insertText: 'foo',
        ),
      );
      final it = SuggestItem(
        item,
        SuggestAnswer(provider, CompletionList([item]), const Position(1, 1)),
        defaultRange: const Range(1, 1, 1, 1),
        defaultInsertRange: const Range(1, 1, 1, 1),
      );
      await it.resolve(CancellationToken.none);
      expect(it.completion.label, 'foobar(x)');
      final model = createCompletionModel([it], 'f', characterCountDelta: 1);
      expect(model.items.single.matches, [(start: 0, end: 1)]);
      expect(it.label, 'foo');
    });

    SuggestItem itemOf(
      ProviderResult<CompletionItem> Function(
        CompletionItem,
        CancellationToken,
      )?
      resolve,
    ) {
      final completion = _item('a');
      return SuggestItem(
        completion,
        SuggestAnswer(
          TestProvider((_, _, _, _) => null, resolve: resolve),
          CompletionList([completion]),
          position,
        ),
        defaultRange: const Range(1, 1, 1, 3),
        defaultInsertRange: const Range(1, 1, 1, 3),
      );
    }

    test('there is nothing to ask for', () {
      expect(itemOf(null).isResolved, isTrue);
    });

    test('the provider is asked once, and its item counts', () async {
      var calls = 0;
      final item = itemOf((item, _) async {
        calls++;
        return item.copyWith(detail: 'more');
      });
      expect(item.isResolved, isFalse);
      await [item.resolve(source.token), item.resolve(.none)].wait;
      await item.resolve(.none);
      expect(item.isResolved, isTrue);
      expect(item.completion.detail, 'more');
      expect(calls, 1);
    });

    test('it goes on as long as somebody waits', () async {
      final answers = <Completer<CompletionItem?>>[];
      final tokens = <CancellationToken>[];
      final item = itemOf((_, token) {
        tokens.add(token);
        answers.add(Completer());
        return answers.last.future;
      });
      final other = CancellationTokenSource();
      unawaited(item.resolve(source.token));
      unawaited(item.resolve(other.token));
      source.cancel();
      expect(tokens.single.isCancellationRequested, isFalse);
      other.cancel();
      expect(tokens.single.isCancellationRequested, isTrue);

      // The next one asks again, and the old answer is late.
      final again = item.resolve(.none);
      answers.first.complete(_item('old'));
      answers.last.complete(_item('new'));
      await again;
      expect(item.completion.label, 'new');
      expect(answers, hasLength(2));
    });

    group('after all have given up', () {
      late List<Completer<CompletionItem?>> answers;
      late SuggestItem item;
      setUp(() {
        answers = [];
        item = itemOf((_, _) => (answers..add(Completer())).last.future);
        unawaited(item.resolve(source.token));
        source.cancel();
      });

      test('an item that comes all the same counts', () async {
        answers.single.complete(_item('late'));
        await pumpEventQueue();
        expect(item.completion.label, 'late');
        expect(item.isResolved, isTrue);
      });

      test('the provider is asked again if it had none', () async {
        answers.single.complete(null);
        await pumpEventQueue();
        expect(item.isResolved, isFalse);
        unawaited(item.resolve(.none));
        expect(answers, hasLength(2));
        answers.last.complete(null);
        await pumpEventQueue();
        expect(item.isResolved, isTrue);
      });

      for (final old in ['item', 'nothing', 'the end']) {
        test('$old does not end the next question', () async {
          final again = item.resolve(.none);
          switch (old) {
            case 'item':
              answers.first.complete(_item('old'));
            case 'nothing':
              answers.first.complete(null);
            default:
              answers.first.completeError(const CancellationError());
          }
          await pumpEventQueue();
          expect(item.completion.label, 'a');
          expect(item.isResolved, isFalse);
          unawaited(item.resolve(.none));
          expect(answers, hasLength(2));
          answers.last.complete(_item('new'));
          await again;
          expect(item.completion.label, 'new');
        });
      }
    });

    test('a provider that gives up itself is asked again', () async {
      var calls = 0;
      final item = itemOf((_, _) {
        calls++;
        throw const CancellationError();
      });
      await item.resolve(.none);
      expect(item.isResolved, isFalse);
      await item.resolve(.none);
      expect(calls, 2);
    });

    test('after an error the item stays as it is', () async {
      final errors = expectReportedErrors();
      final item = itemOf((_, _) => throw 'broken');
      await item.resolve(.none);
      expect(errors, ['broken']);
      expect(item.isResolved, isTrue);
      expect(item.completion.label, 'a');
    });
  });
}
