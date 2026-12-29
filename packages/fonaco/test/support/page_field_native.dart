/// Only a page has elements.
class PageField(String tag, Map<String, String> attributes) {
  this {
    throw UnsupportedError('There is no page.');
  }

  bool get hasFocus => false;
  void focus() {}
  void remove() {}
}
