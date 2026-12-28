import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'ask_for_screen_reader_native.dart'
    if (dart.library.js_interop) 'ask_for_screen_reader_web.dart';

/// Whether somebody listens with a screen reader, as far as the system says.
///
/// [SemanticsBinding.semanticsEnabled] does not say it: any program can turn that
/// on, and on Linux it is always on. While it is off nobody listens, and nothing is
/// asked.
///
/// To hear of a change takes a class made at run time on macOS, and on Linux a
/// connection that stays. So the system is asked again when it may have changed, by
/// [refresh] and by itself while there are listeners. Nothing runs in between.
class SystemScreenReader({
  @visibleForTesting final Future<bool> Function() _ask = askForScreenReader,
}) extends ChangeNotifier
    with WidgetsBindingObserver
    implements ValueListenable<bool> {
  /// That of the application.
  static final instance = SystemScreenReader();

  bool _value = false;
  bool _isAsking = false;
  bool _hasToAskAgain = false;
  bool _isObserving = false;

  /// False while there was no listener yet.
  @override
  bool get value => _value;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (!_isObserving) {
      _isObserving = true;
      WidgetsBinding.instance
        ..addObserver(this)
        ..addSemanticsEnabledListener(refresh);
      refresh();
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _stopWithoutListeners();
  }

  /// One that leaves while it is told is only counted out afterwards.
  @override
  void notifyListeners() {
    super.notifyListeners();
    _stopWithoutListeners();
  }

  void _stopWithoutListeners() {
    if (_isObserving && !hasListeners) {
      _isObserving = false;
      WidgetsBinding.instance
        ..removeObserver(this)
        ..removeSemanticsEnabledListener(refresh);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == .resumed) {
      refresh();
    }
  }

  @override
  void didChangeAccessibilityFeatures() => refresh();

  /// Asks again, for one who knows a moment at which it may have changed.
  void refresh() {
    final WidgetsBinding(:accessibilityFeatures, :semanticsEnabled) =
        WidgetsBinding.instance;
    if (!hasListeners) {
      return;
    }
    if (accessibilityFeatures.accessibleNavigation) {
      // The engines for phones say it, and in a browser it goes with the semantics.
      _setValue(true);
    } else if (!semanticsEnabled) {
      _setValue(false);
    } else if (_isAsking) {
      _hasToAskAgain = true;
    } else {
      unawaited(_askSystem());
    }
  }

  Future<void> _askSystem() async {
    _isAsking = true;
    var answer = false;
    try {
      answer = switch (defaultTargetPlatform) {
        _ when kIsWeb => await _ask(),
        .macOS || .windows || .linux => await _ask(),
        .android || .iOS || .fuchsia => false,
      };
    } on Object {
      // Nobody can do anything about it.
    }
    _isAsking = false;
    if (_hasToAskAgain) {
      _hasToAskAgain = false;
      refresh();
    } else if (hasListeners && WidgetsBinding.instance.semanticsEnabled) {
      _setValue(answer);
    }
  }

  void _setValue(bool value) {
    if (value != _value) {
      _value = value;
      notifyListeners();
    }
  }
}
