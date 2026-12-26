import 'package:donaco/donaco.dart' show IDisposable;

/// Outside of a browser nothing delays a timer, so that the one of `donaco`
/// stays.
const IDisposable Function(void Function() callback)? kPlatformSetTimeout0 =
    null;
