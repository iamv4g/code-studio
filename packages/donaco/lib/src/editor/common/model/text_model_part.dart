import 'package:meta/meta.dart';

import '../../../base/common/lifecycle.dart';

/// A part of a text model, which may not be used after it was disposed.
class TextModelPart() extends Disposable {
  bool _isDisposed = false;

  @override
  void dispose() {
    super.dispose();
    _isDisposed = true;
  }

  @protected
  void assertNotDisposed() {
    if (_isDisposed) {
      throw StateError('TextModelPart is disposed!');
    }
  }
}
