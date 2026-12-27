import 'notification_message.dart';

/// Tells the user something, without waiting for an answer.
abstract interface class INotificationService {
  void warn(String message);

  void error(Object error);

  /// Shows a warning with buttons for what the user can do about it.
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  );
}
