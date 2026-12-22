import 'dart:typed_data';

import '../../../base/common/uint.dart';

/// A fast character classifier that uses a compact array for ASCII values.
class CharacterClassifier {
  CharacterClassifier(int defaultValue) : this._(toUint8(defaultValue));

  CharacterClassifier._(this._defaultValue)
    : _asciiMap = _createAsciiMap(_defaultValue);

  /// Maintain a compact (fully initialized ASCII map for quickly classifying
  /// ASCII characters - used more often in code).
  final Uint8List _asciiMap;

  /// The entire map (sparse array).
  final Map<int, int> _map = {};

  final int _defaultValue;

  static Uint8List _createAsciiMap(int defaultValue) =>
      Uint8List(256)..fillRange(0, 256, defaultValue);

  void set(int charCode, int value) {
    value = toUint8(value);

    if (charCode >= 0 && charCode < 256) {
      _asciiMap[charCode] = value;
    } else {
      _map[charCode] = value;
    }
  }

  int get(int charCode) {
    if (charCode >= 0 && charCode < 256) {
      return _asciiMap[charCode];
    } else {
      // Upstream uses `||`, so that a stored 0 also gives the default.
      final value = _map[charCode];
      return value == null || value == 0 ? _defaultValue : value;
    }
  }

  void clear() {
    _asciiMap.fillRange(0, 256, _defaultValue);
    _map.clear();
  }
}

class CharacterSet {
  final _actual = CharacterClassifier(0);

  void add(int charCode) => _actual.set(charCode, 1);

  bool has(int charCode) => _actual.get(charCode) == 1;

  void clear() => _actual.clear();
}
