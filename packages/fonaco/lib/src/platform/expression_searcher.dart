import 'dart:async';
import 'dart:isolate';

import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// Searches in another isolate, for `EditorServices.expressionSearcher`.
IExpressionSearcher? get expressionSearcherInBackground =>
    const IsolateExpressionSearcher();

/// Gives each search an isolate of its own. Killing it is the only way to stop a
/// [RegExp].
class const IsolateExpressionSearcher() implements IExpressionSearcher {
  /// The isolates that are there now.
  @visibleForTesting
  static int get runningCount => _runningCount;
  static int _runningCount = 0;

  @override
  IRunningSearch start(ExpressionSearch search) => _IsolateSearch(search);
}

class _IsolateSearch(ExpressionSearch search) implements IRunningSearch {
  final _result = Completer<FoundPlaces?>();
  final _port = RawReceivePort();
  Isolate? _isolate;
  bool _isStopped = false;

  this {
    IsolateExpressionSearcher._runningCount++;
    _port.handler = (Object? message) {
      switch (message) {
        case final FoundPlaces found:
          _finish(found);
        case null:
          // The isolate is gone.
          _port.close();
          IsolateExpressionSearcher._runningCount--;
          _finish(null);
        case _:
          // An error, such as too deep a recursion. The end follows.
          _finish(null);
      }
    };
    unawaited(_spawn(search));
  }

  Future<void> _spawn(ExpressionSearch search) async {
    try {
      final isolate = await Isolate.spawn(
        _run,
        (search, _port.sendPort),
        onError: _port.sendPort,
        onExit: _port.sendPort,
        debugName: 'search',
      );
      _isolate = isolate;
      if (_isStopped) isolate.kill(priority: Isolate.immediate);
    } on IsolateSpawnException {
      _port.close();
      IsolateExpressionSearcher._runningCount--;
      _finish(null);
    }
  }

  /// `exit` hands over the places without a copy.
  static void _run((ExpressionSearch, SendPort) message) {
    final (search, port) = message;
    Isolate.exit(port, search.run());
  }

  void _finish(FoundPlaces? found) {
    if (!_isStopped && !_result.isCompleted) _result.complete(found);
  }

  @override
  Future<FoundPlaces?> get result => _result.future;

  @override
  void stop() {
    _isStopped = true;
    _isolate?.kill(priority: Isolate.immediate);
  }
}
