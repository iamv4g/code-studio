import 'package:stream_channel/stream_channel.dart';

import 'read_upstream.dart';

/// Reads the files on the VM, for a test that runs in a browser.
Future<void> hybridMain(StreamChannel<Object?> channel, Object? paths) async {
  channel.sink.add(await readUpstream((paths! as List<Object?>).cast()));
  await channel.sink.close();
}
