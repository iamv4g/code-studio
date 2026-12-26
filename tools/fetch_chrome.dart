/// Fetches the pinned browser without a window into `parity/build/chrome`, and
/// prints where its program is.
///
/// Usage: dart run tools/fetch_chrome.dart
library;

import 'dart:io';

import 'lib/pinned_chrome.dart';

Future<void> main() async {
  try {
    stdout.writeln(await PinnedChrome.read().fetch());
  } on ChromeException catch (error) {
    stderr.writeln(error.message);
    exit(1);
  }
}
