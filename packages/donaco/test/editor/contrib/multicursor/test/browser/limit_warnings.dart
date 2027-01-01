import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

/// Writes `limit` into a list when the user hears that there are too many cursors.
class LimitWarnings(final List<String> _said) implements INotificationService {
  @override
  void warn(String message) => _said.add(message);

  @override
  void error(Object error) => fail('$error');

  @override
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  ) => _said.add('limit');
}
