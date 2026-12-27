/// The functions that have been called since the last [clearMarks].
///
/// Only a copy of `donaco` for `parity/bin/called.dart` sets them, see
/// `tools/lib/reach.dart`.
library;

import 'dart:typed_data';

/// Has a 1 for the number of each function that was called.
Uint8List marks = Uint8List(0);

void clearMarks(int count) => marks = Uint8List(count);
