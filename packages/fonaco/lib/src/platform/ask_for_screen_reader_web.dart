import 'dart:ui';

/// A page cannot ask for a screen reader. Flutter shows a button to one, which turns
/// the semantics on. An application that turns them on itself does so for all.
Future<bool> askForScreenReader() async =>
    PlatformDispatcher.instance.semanticsEnabled;
