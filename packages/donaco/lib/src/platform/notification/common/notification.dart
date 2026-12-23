/// Tells the user something, without waiting for an answer.
abstract interface class INotificationService {
  void warn(String message);

  void error(Object error);
}
