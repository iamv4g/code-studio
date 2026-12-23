import 'dart:math';

/// Not created before the first use: in a browser without a source of secure
/// numbers it throws.
final _random = Random.secure();

/// Returns a new random UUID (version 4).
String generateUuid() {
  final data = [for (var i = 0; i < 16; i++) _random.nextInt(256)];

  // set version bits
  data[6] = (data[6] & 0x0f) | 0x40;
  data[8] = (data[8] & 0x3f) | 0x80;

  final result = StringBuffer();
  for (final (i, byte) in data.indexed) {
    if (i case 4 || 6 || 8 || 10) {
      result.write('-');
    }
    result.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return result.toString();
}

/// Namespace should be 3 letters, e.g. `abc-<uuid>`.
String prefixedUuid(String namespace) => '$namespace-${generateUuid()}';
