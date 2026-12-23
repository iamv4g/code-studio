import 'dart:async';

import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers `cancellation.ts`: sources that depend on each other and listeners of
/// their tokens.
///
/// What a token calls later, when it was cancelled before, is left to the
/// tests.
class CancellationScenario extends Scenario {
  const CancellationScenario();

  @override
  String get name => 'cancellation';

  @override
  Object? generate(Rng rng) => [
    for (var i = rng.below(24); i > 0; i--)
      [rng.below(12), rng.below(6), rng.below(6)],
  ];

  @override
  Object? run(Object? input) {
    final log = <Object?>[];
    runZoned(
      () => _run((input! as List<Object?>).cast(), log),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, _) => log.add('warning'),
      ),
    );
    return log;
  }

  static void _run(List<List<Object?>> input, List<Object?> log) {
    final lifetimes = [DisposableStore(), DisposableStore()];
    final sources = [CancellationTokenSource()];
    final tokens = [
      CancellationToken.none,
      CancellationToken.cancelled,
      sources[0].token,
    ];
    final listeners = <IDisposable>[];
    for (final operation in input) {
      final [action, i, j] = operation.cast<int>();
      final source = sources[i % sources.length];
      final token = tokens[i % tokens.length];
      final other = tokens[j % tokens.length];
      switch (action) {
        case 0:
          sources.add(CancellationTokenSource(j < 3 ? token : null));
        case 1:
          tokens.add(source.token);
        case 2 || 3:
          final any = CancellationToken.any([
            token,
            other,
            if (i > 3) tokens.last,
          ], lifetimes[j % 2]);
          log.add([for (final token in tokens) identical(token, any)]);
          tokens.add(any);
        case 4 || 5 || 6:
          final id = listeners.length;
          listeners.add(
            token.onCancellationRequested.listen((_) {
              log.add('listener $id');
              if (j == 1) sources[i % sources.length].cancel();
              if (j == 2) lifetimes[i % 2].dispose();
              if (j == 3) sources[i % sources.length].dispose();
              if (j == 4) listeners[i % listeners.length].dispose();
            }),
          );
        case 7:
          if (i < listeners.length) listeners[i].dispose();
        case 8 || 9:
          source.cancel();
        case 10:
          source.dispose(cancel: j < 3);
        case _:
          if (j < 2) {
            lifetimes[j].dispose();
          } else {
            tokens.add(cancelOnDispose(lifetimes[j % 2]));
          }
      }
      log.add([
        for (final token in tokens)
          [token.isCancellationRequested, _throws(token)],
      ]);
    }
    listeners.disposeAll();
  }

  static bool _throws(CancellationToken token) {
    try {
      token.throwIfCanceled();
      return false;
    } on CancellationError {
      return true;
    }
  }
}
