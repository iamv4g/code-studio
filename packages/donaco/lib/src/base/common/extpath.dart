import 'path.dart';
import 'strings.dart';

/// Whether [parentCandidate] is [path] or one of the folders around it, with
/// the separator of the user's system.
bool isEqualOrParent(
  String path,
  String parentCandidate, {
  required bool ignoreCase,
}) {
  if (path == parentCandidate) {
    return true;
  }

  if (path.isEmpty || parentCandidate.isEmpty) {
    return false;
  }

  final PathStyle(:separator, :normalize) = .platform;
  if (path.contains('..') || parentCandidate.contains('..')) {
    path = normalize(path);
    parentCandidate = normalize(parentCandidate);
  }

  if (ignoreCase) {
    if (!startsWithIgnoreCase(path, parentCandidate)) {
      return false;
    }
    final end = parentCandidate.length;
    return end == path.length || // same path, different casing
        path.startsWith(
          separator,
          parentCandidate.endsWith(separator) ? end - 1 : end,
        );
  }

  return path.startsWith(
    parentCandidate.endsWith(separator)
        ? parentCandidate
        : '$parentCandidate$separator',
  );
}
