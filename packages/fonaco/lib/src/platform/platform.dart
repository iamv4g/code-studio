import 'package:donaco/donaco.dart' as donaco;
import 'package:flutter/foundation.dart';

import 'immediate_frames.dart';
import 'set_timeout_native.dart'
    if (dart.library.js_interop) 'set_timeout_web.dart';

/// Tells `donaco` what pure Dart cannot find out: on which system the user
/// works, and how to call a function soon.
///
/// Call it once, before anything of the editor is used. Without it file paths,
/// keys and the line ending of a new text follow the conventions of Linux.
///
/// It also switches [ImmediateFrames] on, so call it where `runApp` is called. An
/// application that does not want them switches them off after this.
void initializePlatform() {
  donaco.operatingSystem = operatingSystemOf(defaultTargetPlatform);
  if (kPlatformSetTimeout0 case final setTimeout0?) {
    donaco.setTimeout0 = setTimeout0;
  }
  ImmediateFrames.isEnabled = true;
}

/// The system whose conventions the editor follows on [platform].
///
/// The editor knows three. Upstream takes an iPad for a Mac too, and Android for
/// Linux, by what the browser says of itself.
donaco.OperatingSystem operatingSystemOf(TargetPlatform platform) =>
    switch (platform) {
      .macOS || .iOS => .macintosh,
      .windows => .windows,
      .linux || .android || .fuchsia => .linux,
    };
