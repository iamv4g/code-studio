import 'package:donaco/donaco.dart';
import 'package:flutter/scheduler.dart';

/// Calls [callback] at the start of the next frame, before anything is laid out
/// and drawn, unless the result is disposed before.
IDisposable scheduleAtNextFrame(void Function() callback) {
  final binding = SchedulerBinding.instance;
  final id = binding.scheduleFrameCallback((_) => callback());
  return toDisposable(() => binding.cancelFrameCallbackWithId(id));
}
