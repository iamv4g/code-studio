import 'package:donaco/donaco.dart' show IDisposable;

/// The engines say themselves what is composed.
const IDisposable Function({
  required void Function(String text) onUpdate,
  required void Function() onEnd,
})?
kListenToComposition = null;
