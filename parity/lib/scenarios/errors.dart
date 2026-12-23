import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers `errors.ts`, except for the handler that throws later.
///
/// The input is a list of operations. The result is what the handler and the
/// listeners saw.
class ErrorsScenario extends Scenario {
  const ErrorsScenario();

  @override
  String get name => 'errors';

  @override
  Object? generate(Rng rng) => {
    'operations': [
      for (var i = rng.below(12); i > 0; i--) [rng.below(8), rng.below(4)],
    ],
    'message': const [null, '', 'text'][rng.below(3)],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final log = <String>[];
    final handler = ErrorHandler()
      ..unexpectedErrorHandler = (error, _) => log.add('first: $error');
    final unbind = <void Function()>[];
    var count = 0;

    // Some listeners change the list while it is being called.
    void add(int kind) {
      final id = count++;
      late final void Function() remove;
      remove = handler.addListener((error, _) {
        log.add('$id: $error');
        if (kind == 1) remove();
        if (kind == 2 && count < 20) add(0);
      });
      unbind.add(remove);
    }

    for (final operation in input['operations']! as List<Object?>) {
      final [action, argument] = (operation! as List<Object?>).cast<int>();
      switch (action) {
        case 0 || 1 || 2:
          add(argument);
        case 3:
          // Also twice for the same listener.
          if (argument < unbind.length) unbind[argument]();
        case 4 || 5:
          handler.onUnexpectedError('error $argument');
        case 6:
          handler.onUnexpectedExternalError('external $argument');
        case _:
          final previous = handler.unexpectedErrorHandler;
          handler.unexpectedErrorHandler = (error, stackTrace) {
            log.add('next: $error');
            if (argument == 0) previous(error, stackTrace);
          };
      }
    }
    return [
      log,
      _runGlobal(),
      BugIndicatingError(input['message'] as String?).message,
    ];
  }

  static List<String> _runGlobal() {
    final log = <String>[];
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) =>
        log.add('handler: $error');
    final unbind = errorHandler.addListener(
      (error, _) => log.add('listener: $error'),
    );
    for (final error in ['text', const CancellationError()]) {
      onUnexpectedError(error);
      onUnexpectedExternalError(error);
      onBugIndicatingError(error);
    }
    unbind();
    errorHandler.unexpectedErrorHandler = previous;
    return log;
  }
}
