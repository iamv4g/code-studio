// Upstream: src/vs/base/test/common/cancellation.test.ts
import 'dart:async';

import 'package:donaco/src/base/common/cancellation.dart';
import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('CancellationToken', () {
    final store = ensureNoDisposablesAreLeakedInTestSuite();

    test('None', () {
      expect(CancellationToken.none.isCancellationRequested, isFalse);
      expect(
        CancellationToken.none.onCancellationRequested.listen((_) {}),
        same(Disposable.none),
      );
    });

    test('cancel before token', () {
      final source = CancellationTokenSource();
      expect(source.token.isCancellationRequested, isFalse);
      source.cancel();

      expect(source.token.isCancellationRequested, isTrue);

      final done = Completer<void>();
      source.token.onCancellationRequested.listen(done.complete);
      expect(done.isCompleted, isFalse);
      return done.future;
    });

    test('cancel happens only once', () {
      final source = CancellationTokenSource();
      expect(source.token.isCancellationRequested, isFalse);

      var cancelCount = 0;

      store.add(
        source.token.onCancellationRequested.listen((_) => cancelCount += 1),
      );

      source.cancel();
      source.cancel();

      expect(cancelCount, 1);
    });

    test('cancel calls all listeners', () {
      var count = 0;

      final source = CancellationTokenSource();
      store.add(source.token.onCancellationRequested.listen((_) => count++));
      store.add(source.token.onCancellationRequested.listen((_) => count++));
      store.add(source.token.onCancellationRequested.listen((_) => count++));

      source.cancel();
      expect(count, 3);
    });

    test('token stays the same', () {
      var source = CancellationTokenSource();
      var token = source.token;
      expect(source.token, same(token)); // doesn't change on get

      source.cancel();
      expect(source.token, same(token)); // doesn't change after cancel

      source.cancel();
      expect(source.token, same(token)); // doesn't change after 2nd cancel

      source = CancellationTokenSource();
      source.cancel();
      token = source.token;
      expect(source.token, same(token)); // doesn't change on get
    });

    test('dispose calls no listeners', () {
      var count = 0;

      final source = CancellationTokenSource();
      store.add(source.token.onCancellationRequested.listen((_) => count++));

      source.dispose();
      source.cancel();
      expect(count, 0);
    });

    test('dispose calls no listeners (unless told to cancel)', () {
      var count = 0;

      final source = CancellationTokenSource();
      store.add(source.token.onCancellationRequested.listen((_) => count++));

      source.dispose(cancel: true);
      // source.cancel();
      expect(count, 1);
    });

    test('dispose does not cancel', () {
      final source = CancellationTokenSource();
      source.dispose();
      expect(source.token.isCancellationRequested, isFalse);
    });

    test('parent cancels child', () {
      final parent = CancellationTokenSource();
      final child = CancellationTokenSource(parent.token);

      var count = 0;
      store.add(child.token.onCancellationRequested.listen((_) => count++));

      parent.cancel();

      expect(count, 1);
      expect(child.token.isCancellationRequested, isTrue);
      expect(parent.token.isCancellationRequested, isTrue);

      child.dispose();
      parent.dispose();
    });

    test('any handles empty and already cancelled inputs', () {
      final lifetime = store.add(DisposableStore());
      final active = store.add(CancellationTokenSource());
      final cancelled = store.add(CancellationTokenSource());
      final cancelledToken = cancelled.token;
      cancelled.cancel();

      expect(
        [
          CancellationToken.any([], lifetime),
          CancellationToken.any([.none, .none], lifetime),
          CancellationToken.any([.cancelled], lifetime),
          CancellationToken.any([active.token, cancelledToken], lifetime),
          CancellationToken.any([cancelledToken, active.token], lifetime),
        ],
        [
          same(CancellationToken.none),
          same(CancellationToken.none),
          same(CancellationToken.cancelled),
          same(CancellationToken.cancelled),
          same(CancellationToken.cancelled),
        ],
      );
    });

    test('any keeps a single distinct active input tied to its parent after lifetime disposal', () {
      final lifetime = store.add(DisposableStore());
      final source = store.add(CancellationTokenSource());
      final tokens = [
        CancellationToken.any([source.token], lifetime),
        CancellationToken.any([
          .none,
          source.token,
          source.token,
          .none,
        ], lifetime),
      ];
      final notifications = [0, 0];
      for (final (index, token) in tokens.indexed) {
        store.add(
          token.onCancellationRequested.listen((_) => notifications[index]++),
        );
      }

      lifetime.dispose();
      final cancelledOnDispose = [
        for (final token in tokens) token.isCancellationRequested,
      ];
      source.cancel();

      expect(tokens, [same(source.token), same(source.token)]);
      expect(cancelledOnDispose, [false, false]);
      expect(
        [for (final token in tokens) token.isCancellationRequested],
        [true, true],
      );
      expect(notifications, [1, 1]);
    });

    for (final firstToCancel in [0, 1]) {
      test(
        'any cancels once when parent ${firstToCancel + 1} cancels first',
        () {
          final lifetime = store.add(DisposableStore());
          final parents = [
            store.add(CancellationTokenSource()),
            store.add(CancellationTokenSource()),
          ];
          final token = CancellationToken.any([
            parents[0].token,
            .none,
            parents[1].token,
            parents[0].token,
          ], lifetime);
          final initiallyCancelled = token.isCancellationRequested;
          var notifications = 0;
          store.add(
            token.onCancellationRequested.listen((_) => notifications++),
          );

          parents[firstToCancel].cancel();
          final cancelledByFirstParent = token.isCancellationRequested;
          final otherParentCancelled =
              parents[1 - firstToCancel].token.isCancellationRequested;
          parents[1 - firstToCancel].cancel();

          expect(initiallyCancelled, isFalse);
          expect(cancelledByFirstParent, isTrue);
          expect(otherParentCancelled, isFalse);
          expect(notifications, 1);
        },
      );
    }

    test('any stops forwarding multiple inputs after lifetime disposal without cancelling them', () {
      final lifetime = store.add(DisposableStore());
      final parents = [
        store.add(CancellationTokenSource()),
        store.add(CancellationTokenSource()),
      ];
      final token = CancellationToken.any([
        for (final parent in parents) parent.token,
      ], lifetime);
      var notifications = 0;
      store.add(token.onCancellationRequested.listen((_) => notifications++));

      lifetime.dispose();
      final parentsCancelledOnDispose = [
        for (final parent in parents) parent.token.isCancellationRequested,
      ];
      for (final parent in parents) {
        parent.cancel();
      }

      expect(parentsCancelledOnDispose, [false, false]);
      expect(token.isCancellationRequested, isFalse);
      expect(notifications, 0);
    });

    test('any delivers cancellation when a listener disposes its lifetime', () {
      final lifetime = store.add(DisposableStore());
      final first = store.add(CancellationTokenSource());
      final second = store.add(CancellationTokenSource());
      final token = CancellationToken.any([
        first.token,
        second.token,
      ], lifetime);
      final notifications = <String>[];
      store.add(
        token.onCancellationRequested.listen((_) {
          notifications.add('cleanup');
          lifetime.dispose();
        }),
      );
      store.add(
        token.onCancellationRequested.listen(
          (_) => notifications.add('observer'),
        ),
      );

      first.cancel();
      second.cancel();

      expect(notifications, ['cleanup', 'observer']);
    });

    test('throwIfCanceled throws only for cancelled tokens', () {
      final source = store.add(CancellationTokenSource());
      CancellationToken.none.throwIfCanceled();
      source.token.throwIfCanceled();

      source.cancel();

      for (final token in [source.token, CancellationToken.cancelled]) {
        expect(token.throwIfCanceled, throwsA(isA<CancellationError>()));
      }
    });
  });

  // The tests below are our own.

  test('a listener of a cancelled token can still be removed', () async {
    final log = <String>[];
    CancellationToken.cancelled.onCancellationRequested
        .listen((_) => log.add('removed'))
        .dispose();
    CancellationToken.cancelled.onCancellationRequested.listen(
      (_) => log.add('kept'),
    );
    scheduleMicrotask(() => log.add('microtask'));
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(log, ['microtask', 'kept']);
  });

  test('a source without a token uses the constants', () {
    final cancelled = CancellationTokenSource()..cancel();
    expect(cancelled.token, same(CancellationToken.cancelled));
    cancelled.dispose();
    expect(cancelled.token, same(CancellationToken.cancelled));

    final disposed = CancellationTokenSource()..dispose();
    expect(disposed.token, same(CancellationToken.none));
    disposed.cancel();
    expect(disposed.token, same(CancellationToken.none));
  });

  test('a source that is disposed of does not follow its parent', () {
    final parent = CancellationTokenSource();
    final child = CancellationTokenSource(parent.token);
    final token = child.token;
    child.dispose();
    parent.cancel();
    expect(token.isCancellationRequested, isFalse);
  });

  test('cancelOnDispose', () {
    final store = DisposableStore();
    final token = cancelOnDispose(store);
    expect(token.isCancellationRequested, isFalse);
    store.dispose();
    expect(token.isCancellationRequested, isTrue);
  });

  test('after the end an event that was read before keeps no listener', () {
    throwIfDisposablesAreLeaked(() {
      final source = CancellationTokenSource();
      final event = source.token.onCancellationRequested;
      source.cancel();
      event.listen((_) {});
    });
    throwIfDisposablesAreLeaked(() {
      final lifetime = DisposableStore();
      final token = CancellationToken.any([_Token(), _Token()], lifetime);
      final event = token.onCancellationRequested;
      lifetime.dispose();
      event.listen((_) {});
    });
  });

  test('any stops listening when the first one is cancelled', () {
    final tokens = [_Token(), _Token()];
    final lifetime = DisposableStore();
    final any = CancellationToken.any(tokens, lifetime);
    expect(tokens.map((token) => token.emitter.hasListeners), [true, true]);
    tokens[1].emitter.fire(null);
    expect(any.isCancellationRequested, isTrue);
    expect(tokens.map((token) => token.emitter.hasListeners), [false, false]);
    lifetime.dispose();
  });

  test('cancelOnDispose with a store that is disposed of leaks nothing', () {
    expect(
      () => throwIfDisposablesAreLeaked(
        () => cancelOnDispose(DisposableStore()..dispose()),
      ),
      prints(contains('already been disposed of')),
    );
  });
}

/// Shows whether something listens.
class _Token implements CancellationToken {
  final emitter = Emitter<void>();

  @override
  bool get isCancellationRequested => false;

  @override
  Event<void> get onCancellationRequested => emitter.event;

  @override
  void throwIfCanceled() {}
}
