import '../../lifecycle.dart';
import '../base.dart';
import '../change_tracker.dart';
import 'autorun_impl.dart';

/// Runs immediately and whenever a transaction ends and an observed observable
/// changed.
///
/// [fn] should start with reading what it depends on.
IDisposable autorun(void Function(IReader reader) fn, {String? debugName}) =>
    AutorunObserver<Null>((reader, _) => fn(reader), debugName: debugName);

/// Like [autorun], but [changeTracker] collects the changes since the last run.
///
/// An observable that is not read before a change is not tracked.
IDisposable autorunHandleChanges<S>(
  void Function(IReader reader, S changeSummary) fn, {
  required IChangeTracker<S> changeTracker,
  String? debugName,
}) =>
    AutorunObserver<S>(fn, changeTracker: changeTracker, debugName: debugName);
