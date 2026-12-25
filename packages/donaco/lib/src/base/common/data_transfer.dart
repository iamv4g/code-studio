import 'dart:typed_data';

import 'uri.dart';

/// A file that is pasted or dropped.
abstract interface class IDataTransferFile {
  String get name;

  /// Its address, if the system tells it.
  ResourceUri? get uri;

  Future<Uint8List> data();
}

/// One form of what is pasted or dropped.
abstract interface class IDataTransferItem {
  /// The text, which is empty for a file.
  Future<String> asString();

  /// The file, or null for a text.
  IDataTransferFile? asFile();
}

/// What is pasted or dropped, in several forms by their MIME types. The case
/// of a type does not matter.
abstract interface class IReadonlyVSDataTransfer {
  /// The number of the types.
  int get size;

  /// All items with their types. A type can have several.
  Iterable<(String mimeType, IDataTransferItem item)> get entries;

  /// Whether there is an item of the type [mimeType] itself.
  bool has(String mimeType);

  /// Whether there is an item that fits [pattern], which can be a type or one
  /// such as `image/*`. `files` stands for any file.
  bool matches(String pattern);

  /// The first item of the type [mimeType].
  IDataTransferItem? get(String mimeType);
}
