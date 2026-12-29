import 'package:donaco/donaco.dart';
import 'package:fonaco/src/platform/page.dart';

/// A page of a browser with nothing but its focus.
class TestPage implements IPage {
  @override
  TestElement? focused;

  /// Those who hear of the focus.
  final listeners = <void Function()>{};

  @override
  IDisposable onFocus(void Function() callback) {
    listeners.add(callback);
    return toDisposable(() => listeners.remove(callback));
  }
}

/// An element of [_page], to which [_selector] fits.
class TestElement(final TestPage _page, final String _selector)
    implements IPageElement {
  /// How often the editor has given it the focus.
  int count = 0;

  @override
  bool matches(String selectors) => selectors.split(', ').contains(_selector);

  @override
  void focus({required bool preventScroll}) {
    if (!preventScroll) {
      throw StateError('The page may not scroll to the field.');
    }
    count++;
    takeFocus();
  }

  /// Gets the focus, but not from the editor.
  void takeFocus() {
    _page.focused = this;
    for (final listener in [..._page.listeners]) {
      listener();
    }
  }
}
