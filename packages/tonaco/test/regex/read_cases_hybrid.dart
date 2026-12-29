import 'package:stream_channel/stream_channel.dart';

import 'read_cases.dart';

/// Runs on the VM for a test in a browser, which cannot read files.
Future<void> hybridMain(StreamChannel<Object?> channel) async {
  channel.sink.add(await readCases());
  await channel.sink.close();
}
