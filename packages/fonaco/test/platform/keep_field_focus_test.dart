import 'package:donaco/donaco.dart' show IDisposable;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/platform/keep_field_focus.dart';
import 'package:fonaco/src/platform/page.dart';

import '../support/page_field_native.dart'
    if (dart.library.js_interop) '../support/page_field_web.dart';
import '../support/test_page.dart';

/// What the engine has in the page beside the field: the element of the whole view
/// and the text field that a screen reader finds.
const _kView = 'flutter-view';
const _kReaderField = '[data-semantics-role=text-field]';

void main() {
  late TestPage page;
  late TestElement field;

  setUp(() {
    page = TestPage();
    field = TestElement(page, '.flt-text-editing')..takeFocus();
  });

  /// Lets the timers run.
  Future<void> wait() => Future.delayed(Duration.zero);

  for (final selector in [_kView, _kReaderField]) {
    test('the field gets the focus back from $selector', () async {
      final keeper = keepFieldFocus(page, isWanted: () => true)!;
      final other = TestElement(page, selector)..takeFocus();
      // The engine takes the field before out of the page in a timer.
      expect(page.focused, other);
      await wait();
      expect(page.focused, field);
      expect(field.count, 1);

      other.takeFocus();
      await wait();
      expect(field.count, 2);

      keeper.dispose();
      other.takeFocus();
      await wait();
      expect(page.focused, other);
      expect(page.listeners, isEmpty);
    });
  }

  test('an element that is not of the engine keeps the focus', () async {
    keepFieldFocus(page, isWanted: () => true);
    final other = TestElement(page, 'input')..takeFocus();
    await wait();
    expect(page.focused, other);
    // Also when the engine had it only on the way.
    TestElement(page, _kView).takeFocus();
    other.takeFocus();
    await wait();
    expect(page.focused, other);
    TestElement(page, _kView).takeFocus();
    page.focused = null;
    await wait();
    expect(page.focused, isNull);
    expect(field.count, 0);
  });

  test('nothing takes the focus back that nobody wants any more', () async {
    var isWanted = true;
    keepFieldFocus(page, isWanted: () => isWanted);
    final view = TestElement(page, _kView)..takeFocus();
    // Another text field gets its connection some microtasks later.
    await null;
    await null;
    isWanted = false;
    await wait();
    expect(page.focused, view);
  });

  test('only a field of the engine is kept', () {
    page.focused = null;
    expect(keepFieldFocus(page, isWanted: () => true), isNull);
    TestElement(page, _kReaderField).takeFocus();
    expect(keepFieldFocus(page, isWanted: () => true), isNull);
    expect(page.listeners, isEmpty);
  });

  test('only a browser has a page', () {
    expect(kPage, kIsWeb ? isNotNull : isNull);
  });

  test('the page of a browser gives the focus back too', () async {
    // The field is so far down that the page would scroll to it.
    final part = PageField('div', {'style': 'height: 50px; overflow: auto'});
    final field = PageField('textarea', {
      'class': 'flt-text-editing x',
      'style': 'display: block; margin-top: 500px',
    }, parent: part);
    final view = PageField('flutter-view', {'tabindex': '-1'});
    final reader = PageField('textarea', {'data-semantics-role': 'text-field'});
    final other = PageField('input', {});
    IDisposable? keeper;
    try {
      field.focus();
      expect(part.scrollTop, greaterThan(0));
      keeper = keepFieldFocus(kPage!, isWanted: () => true);
      for (final (element, keepsIt) in [
        (view, false),
        (reader, false),
        (other, true),
      ]) {
        element.focus();
        expect(element.hasFocus, isTrue);
        part.scrollTop = 0;
        await wait();
        expect(element.hasFocus, keepsIt);
        expect(field.hasFocus, !keepsIt);
        expect(part.scrollTop, 0);
      }
      keeper!.dispose();
      view.focus();
      await wait();
      expect(view.hasFocus, isTrue);
    } finally {
      keeper?.dispose();
      for (final element in [part, view, reader, other]) {
        element.remove();
      }
    }
  }, skip: !kIsWeb);
}
