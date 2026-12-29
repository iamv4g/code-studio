import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/platform/listen_to_input_native.dart'
    if (dart.library.js_interop) 'package:fonaco/src/platform/listen_to_input_web.dart';

import '../support/page_events_native.dart'
    if (dart.library.js_interop) '../support/page_events_web.dart';

void main() {
  test('only a browser has a page that tells what is typed', () {
    expect(kListenToInput, kIsWeb ? isNotNull : isNull);
  });

  test('a page tells what is typed and composed until nobody listens', () {
    final heard = <String?>[];
    final listener = kListenToInput!(
      onInput: ({required isCancelled}) =>
          heard.add(isCancelled ? 'cancelled' : 'typed'),
      onUpdate: heard.add,
      onEnd: () => heard.add(null),
    );
    sendCompositionEvent('compositionstart', '');
    sendCompositionEvent('compositionupdate', 'n');
    sendCompositionEvent('beforeinput', 'n');
    sendCompositionEvent('beforeinput', 'x', isCancelled: true);
    sendCompositionEvent('compositionupdate', '你');
    sendCompositionEvent('compositionend', '你');
    expect(heard, ['n', 'typed', 'cancelled', '你', null]);
    heard.clear();
    listener.dispose();
    sendCompositionEvent('beforeinput', 'n');
    sendCompositionEvent('compositionupdate', 'n');
    sendCompositionEvent('compositionend', 'n');
    expect(heard, isEmpty);
  }, skip: !kIsWeb);
}
