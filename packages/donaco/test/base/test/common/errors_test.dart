// Upstream: src/vs/base/test/common/errors.test.ts
//
// All tests of upstream cover members that are not ported; see
// `port/ledger/excused_tests.tsv`. The tests below are our own.

import 'dart:async';

import 'package:donaco/src/base/common/errors.dart';
import 'package:test/test.dart';

void main() {
  group('ErrorHandler', () {
    test('throws an unexpected error later by default', () async {
      final uncaught = Completer<(Object, StackTrace)>();
      final trace = StackTrace.fromString('the trace');
      final events = <String>[];
      runZonedGuarded(
        () {
          ErrorHandler().onUnexpectedError('text', trace);
          scheduleMicrotask(() => events.add('microtask'));
          events.add('continued');
        },
        (error, stackTrace) {
          events.add('uncaught');
          uncaught.complete((error, stackTrace));
        },
      );
      expect(events, ['continued']);

      final (error, stackTrace) = await uncaught.future;
      expect(error, 'text');
      expect('$stackTrace', contains('the trace'));
      // As `setTimeout`, not as a promise.
      expect(events, ['continued', 'microtask', 'uncaught']);
    });

    test('calls the handler first, then the listeners in order', () {
      final log = <String>[];
      final handler = ErrorHandler()
        ..unexpectedErrorHandler = (error, _) => log.add('handler $error');
      handler.addListener((error, _) => log.add('first $error'));
      handler.addListener((error, _) => log.add('second $error'));

      handler.onUnexpectedError(1);
      handler.onUnexpectedExternalError(2);
      expect(log, ['handler 1', 'first 1', 'second 1', 'handler 2']);
    });

    test('removes the last listener when one is unbound twice', () {
      final log = <String>[];
      final handler = ErrorHandler()..unexpectedErrorHandler = (_, _) {};
      final unbind = handler.addListener((_, _) => log.add('first'));
      handler.addListener((_, _) => log.add('second'));
      handler.addListener((_, _) => log.add('third'));

      unbind();
      handler.onUnexpectedError('text');
      expect(log, ['second', 'third']);

      log.clear();
      unbind();
      handler.onUnexpectedError('text');
      expect(log, ['second']);

      unbind();
      unbind();
      handler.onUnexpectedError('text');
      expect(log, ['second']);
    });

    test('passes the best stack trace there is', () {
      final handlerTraces = <StackTrace>[];
      final listenerTraces = <StackTrace>[];
      final handler = ErrorHandler()
        ..unexpectedErrorHandler = (_, trace) => handlerTraces.add(trace);
      handler.addListener((_, trace) => listenerTraces.add(trace));

      final given = StackTrace.fromString('given');
      final thrown = BugIndicatingError();
      try {
        throw thrown;
      } on BugIndicatingError {
        handler.onUnexpectedError(thrown, given);
        handler.onUnexpectedError(thrown);
        handler.onUnexpectedExternalError(thrown, given);
        handler.onUnexpectedExternalError(thrown);
      }
      expect(handlerTraces, [
        given,
        thrown.stackTrace,
        given,
        thrown.stackTrace,
      ]);
      expect(listenerTraces, [given, thrown.stackTrace]);

      // Neither of these has one of its own.
      handlerTraces.clear();
      handler.onUnexpectedError(BugIndicatingError());
      handler.onUnexpectedError('text');
      for (final trace in handlerTraces) {
        expect('$trace', isNotEmpty);
      }
    });
  });

  group('global functions', () {
    late List<(Object, StackTrace)> reported;
    late ErrorListener previous;

    setUp(() {
      reported = [];
      previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, trace) =>
          reported.add((error, trace));
    });
    tearDown(() => errorHandler.unexpectedErrorHandler = previous);

    test('ignore a cancellation, unless a bug is reported', () {
      onUnexpectedError(const CancellationError());
      onUnexpectedExternalError(const CancellationError());
      expect(reported, isEmpty);

      onBugIndicatingError(const CancellationError());
      expect(reported, hasLength(1));
    });

    test('pass the stack trace on', () {
      final trace = StackTrace.fromString('given');
      onUnexpectedError('a', trace);
      onUnexpectedExternalError('b', trace);
      onBugIndicatingError('c', trace);
      expect(reported, [('a', trace), ('b', trace), ('c', trace)]);
    });

    test('can handle the error of a future', () async {
      await Future<void>.error('text').catchError(onUnexpectedError);
      expect(reported.single.$1, 'text');
    });
  });

  test('the messages of the errors', () {
    expect(BugIndicatingError().message, 'An unexpected bug occurred.');
    expect(BugIndicatingError('').message, 'An unexpected bug occurred.');
    expect('${BugIndicatingError('text')}', 'BugIndicatingError: text');
    expect('${const CancellationError()}', 'Canceled');
  });
}
