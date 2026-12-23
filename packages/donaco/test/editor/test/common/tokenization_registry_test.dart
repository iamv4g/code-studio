import 'dart:async';

import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/tokenization_registry.dart';
import 'package:test/test.dart';

import '../../../base/test/common/utils.dart';

// No upstream test covers this file on its own. The scenario
// `tokenizationRegistry` has what is not asynchronous.
void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();
  late TokenizationRegistry<String> registry;
  late List<List<String>> changes;

  setUp(() {
    registry = TokenizationRegistry();
    changes = [];
    store.add(
      registry.onDidChange.listen(
        (event) => changes.add(event.changedLanguages),
      ),
    );
  });

  test('a factory is only asked when it is needed, and once', () async {
    final factory = _Factory();
    final registration = store.add(registry.registerFactory('a', factory));
    expect(registry.isResolved('a'), isFalse);
    expect(factory.count, 0);

    final first = registry.getOrCreate('a');
    final second = registry.getOrCreate('a');
    factory.support.complete('support');
    expect(await first, 'support');
    expect(await second, 'support');
    expect(await registry.getOrCreate('a'), 'support');
    expect(factory.count, 1);
    expect(registry.isResolved('a'), isTrue);
    expect(changes, [
      ['a'],
    ]);

    registration.dispose();
    expect(registry.get('a'), isNull);
    expect(changes, hasLength(2));
  });

  test('a factory without a support is not asked again', () async {
    final factory = _Factory();
    store.add(registry.registerFactory('a', factory));
    factory.support.complete(null);
    expect(await registry.getOrCreate('a'), isNull);
    expect(registry.isResolved('a'), isTrue);
    expect(await registry.getOrCreate('a'), isNull);
    expect(factory.count, 1);
  });

  test('a support that comes too late is not registered', () async {
    final old = _Factory();
    final oldRegistration = store.add(registry.registerFactory('a', old));
    final pending = registry.getOrCreate('a');
    final factory = _Factory();
    store.add(registry.registerFactory('a', factory));
    old.support.complete('old');
    expect(await pending, isNull);
    // The first factory is not the current one anymore.
    oldRegistration.dispose();
    factory.support.complete('new');
    expect(await registry.getOrCreate('a'), 'new');
  });

  test('a language without a factory', () async {
    expect(registry.isResolved('a'), isTrue);
    expect(await registry.getOrCreate('a'), isNull);
    expect(tokenizationRegistry.get('no language'), isNull);
  });
}

class _Factory() implements ILazyTokenizationSupport<String> {
  final Completer<String?> support = Completer();
  int count = 0;

  @override
  Future<String?> get tokenizationSupport {
    count++;
    return support.future;
  }
}
