@TestOn('vm')
library;

import 'dart:io';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart' show SearchParams;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/platform/expression_searcher.dart';

void main() {
  ExpressionSearch search(String pattern, String text) => ExpressionSearch(
    SearchParams(pattern, isRegex: true, matchCase: true, wordSeparators: null),
    text: text,
    scopes: [(0, text.length)],
  );

  final searcher = expressionSearcherInBackground!;
  int running() => IsolateExpressionSearcher.runningCount;

  Future<void> untilNoneRuns() async {
    final clock = Stopwatch()..start();
    while (running() > 0 && clock.elapsedMilliseconds < 5000) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(running(), 0);
  }

  test('finds in another isolate, which goes then', () async {
    final found = await searcher.start(search('a+b', 'xaab\nab')).result;
    expect(
      [
        for (var i = 0; i < found!.length; i++)
          (found.starts[i], found.ends[i]),
      ],
      [(1, 4), (5, 7)],
    );
    await untilNoneRuns();
  });

  /// The processor time of this process, in milliseconds.
  int processorTime() {
    if (Platform.isLinux) {
      final parts = File('/proc/self/stat').readAsStringSync().split(') ').last;
      final [user, system] = parts.split(' ').sublist(11, 13);
      return (int.parse(user) + int.parse(system)) * 10;
    }
    final time = Process.runSync('ps', ['-o', 'time=', '-p', '$pid']).stdout;
    var seconds = 0.0;
    for (final part in (time as String).trim().split(':')) {
      seconds = seconds * 60 + double.parse(part);
    }
    return (seconds * 1000).round();
  }

  group('A search that is stopped burns no time any more:', () {
    for (final (pattern, text) in [
      (r'^(a+)+$', '${'a' * 200}b'),
      (r'^(a|aa)*$', '${'a' * 200}b'),
      (r'(a*)*\1b', '${'a' * 300}c'),
      (r'.*.*.*x', 'a' * 100000),
    ]) {
      test(pattern, () async {
        var isDone = false;
        final before = processorTime();
        final search_ = searcher.start(search(pattern, text));
        search_.result.then((_) => isDone = true).ignore();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(running(), 1);
        final whileRunning = processorTime() - before;
        expect(whileRunning, greaterThan(200));

        search_.stop();
        await untilNoneRuns();
        final stopped = processorTime();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(processorTime() - stopped, lessThan(whileRunning / 2));
        expect(isDone, isFalse);
      }, skip: Platform.isWindows ? 'no quick way to read the time' : false);
    }
  });

  test('can be stopped before it has begun', () async {
    searcher.start(search(r'^(a+)+$', '${'a' * 200}b')).stop();
    expect(running(), 1);
    await untilNoneRuns();
  });

  test('a search that fails ends without a result', () async {
    final broken = ExpressionSearch(
      search('a', '').params,
      text: 'a',
      scopes: const [(0, 5)],
    );
    expect(await searcher.start(broken).result, isNull);
    await untilNoneRuns();
  });
}
