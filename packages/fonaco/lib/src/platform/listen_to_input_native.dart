import 'package:donaco/donaco.dart' show IDisposable;

/// The engines say themselves what is typed and composed.
const IDisposable Function({
  required void Function({required bool isCancelled}) onInput,
  required void Function(String text) onUpdate,
  required void Function() onEnd,
})?
kListenToInput = null;
