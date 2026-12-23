import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/observable.dart';

/// Finds how long a chain of deriveds can be before the stack ends.
void main() {
  for (var i = 0; i < 40; i++) {
    _works(300);
  }
  var works = 100;
  var fails = 20000;
  while (fails - works > 10) {
    final length = (works + fails) ~/ 2;
    if (_works(length)) {
      works = length;
    } else {
      fails = length;
    }
  }
  print('longest chain of deriveds\t$works');
}

bool _works(int length) {
  var hasFailed = false;
  errorHandler.unexpectedErrorHandler = (_, _) => hasFailed = true;
  try {
    final source = ObservableValue(0);
    IObservable<int> last = source;
    for (var i = 0; i < length; i++) {
      final previous = last;
      last = derived((reader) => previous.read(reader) + 1);
    }
    final end = last;
    var seen = -1;
    final run = autorun((reader) => seen = end.read(reader));
    if (hasFailed || seen != length) {
      return false;
    }
    source.set(1, null);
    run.dispose();
    return !hasFailed && seen == length + 1;
  } on StackOverflowError {
    return false;
  }
}
