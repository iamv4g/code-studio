/// Only a page has elements.
class PageField(
  String tag,
  Map<String, String> attributes, {
  PageField? parent,
}) {
  new ofView() : this('', const {});

  double scrollTop = 0;

  this {
    throw UnsupportedError('There is no page.');
  }

  bool get hasFocus => false;
  void focus() {}
  void remove() {}
}
