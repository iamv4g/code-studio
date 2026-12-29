import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/platform/listen_to_composition_native.dart'
    if (dart.library.js_interop) 'package:fonaco/src/platform/listen_to_composition_web.dart';

import '../support/page_events_native.dart'
    if (dart.library.js_interop) '../support/page_events_web.dart';

void main() {
  test('only a browser tells what is composed', () {
    expect(kListenToComposition, kIsWeb ? isNotNull : isNull);
  });

  test('a page tells what is composed until nobody listens', () {
    final heard = <String?>[];
    final listener = kListenToComposition!(
      onUpdate: heard.add,
      onEnd: () => heard.add(null),
    );
    sendCompositionEvent('compositionstart', '');
    sendCompositionEvent('compositionupdate', 'n');
    sendCompositionEvent('compositionupdate', '你');
    sendCompositionEvent('compositionend', '你');
    expect(heard, ['n', '你', null]);
    heard.clear();
    listener.dispose();
    sendCompositionEvent('compositionupdate', 'n');
    sendCompositionEvent('compositionend', 'n');
    expect(heard, isEmpty);
  }, skip: !kIsWeb);
}
