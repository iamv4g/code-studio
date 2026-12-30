// Upstream: src/vs/editor/test/common/services/languageService.test.ts
import 'dart:async';

import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/languages/modes_registry.dart';
import 'package:donaco/src/editor/common/services/language_service.dart';
import 'package:donaco/src/editor/common/services/languages_associations.dart';
import 'package:test/test.dart';

import '../test_text_model.dart';

/// Counts who listens to the change of the languages.
class CountingLanguageService() extends LanguageService {
  int listenerCount = 0;

  @override
  Event<void> get onDidChange => Event((listener) {
    listenerCount++;
    final listening = super.onDidChange.listen(listener);
    return toDisposable(() {
      listenerCount--;
      listening.dispose();
    });
  });
}

class _NoTokenizer(final void Function() _onAsked)
    implements ILazyTokenizationSupport<ITokenizationSupport> {
  @override
  Future<ITokenizationSupport?> get tokenizationSupport async {
    _onAsked();
    return null;
  }
}

void main() {
  group('LanguageService', () {
    CountingLanguageService createService() {
      final service = CountingLanguageService();
      addTearDown(() {
        expect(service.listenerCount, 0);
        service.dispose();
      });
      return service;
    }

    test('LanguageSelection does not leak a disposable', () {
      final languageService = createService();
      final languageSelection1 = languageService.createById(
        kPlaintextLanguageId,
      );
      expect(languageSelection1.languageId, kPlaintextLanguageId);
      final languageSelection2 = languageService.createById(
        kPlaintextLanguageId,
      );
      final listener = languageSelection2.onDidChange.listen((_) {});
      expect(languageSelection2.languageId, kPlaintextLanguageId);
      listener.dispose();
    });

    test('live text models share a registry listener and release it when disposed', () {
      // Upstream makes the models with its IModelService, which gives them the
      // selection in the same way and has none left at the end.
      final languageService = createService();
      final counts = [languageService.listenerCount];

      for (var cycle = 0; cycle < 2; cycle++) {
        final models = [
          for (var index = 0; index < 60; index++)
            createTextModel('text')..setLanguageSelection(switch (index % 3) {
              0 => languageService.createById(kPlaintextLanguageId),
              1 => languageService.createByMimeType('text/plain'),
              _ => languageService.createByFilepathOrFirstLine(
                ResourceUri.parse('test:language-selection-$cycle-$index'),
              ),
            }),
        ];
        counts.add(languageService.listenerCount);
        for (final model in models.take(30)) {
          model.dispose();
        }
        counts.add(languageService.listenerCount);
        for (final model in models.skip(30)) {
          model.dispose();
        }
        counts.add(languageService.listenerCount);
      }

      expect(counts, [0, 1, 1, 0, 1, 1, 0]);
    });

    const language = LanguageExtensionPoint(
      id: 'testLanguageSelection',
      extensions: ['.testLanguageSelection'],
      mimetypes: ['text/testLanguageSelection'],
      firstLine: '^#!testLanguageSelection',
    );

    for (final (name, create)
        in <(String, ILanguageSelection Function(LanguageService))>[
          ('ID', (service) => service.createById(language.id)),
          (
            'MIME type',
            (service) => service.createByMimeType(language.mimetypes!.first),
          ),
          (
            'file path',
            (service) => service.createByFilepathOrFirstLine(
              ResourceUri.parse('test:file.testLanguageSelection'),
            ),
          ),
          (
            'first line',
            (service) => service.createByFilepathOrFirstLine(
              ResourceUri.parse('test:file'),
              '#!testLanguageSelection',
            ),
          ),
        ]) {
      test('$name selections update after an initial read and after '
          'resubscribing', () {
        final languageService = createService();
        final selection = create(languageService);
        final subscribe = selection.onDidChange;
        final initial = selection.languageId;
        final counts = [languageService.listenerCount];
        final events = <String>[];
        final listener = MutableDisposable<IDisposable>();
        addTearDown(listener.dispose);
        listener.value = subscribe.listen(events.add);
        counts.add(languageService.listenerCount);

        languageService
          ..dynamicLanguages = [language]
          ..dynamicLanguages = [
            language,
            const LanguageExtensionPoint(id: 'unrelatedLanguageSelection'),
          ];
        final registered = selection.languageId;
        listener.clear();
        languageService.dynamicLanguages = [];
        final unobserved = selection.languageId;
        counts.add(languageService.listenerCount);

        listener.value = subscribe.listen(events.add);
        languageService
          ..dynamicLanguages = [language]
          ..dynamicLanguages = [];
        listener.clear();
        counts.add(languageService.listenerCount);

        expect(
          (initial, registered, unobserved),
          (kPlaintextLanguageId, language.id, kPlaintextLanguageId),
        );
        expect(events, [language.id, language.id, kPlaintextLanguageId]);
        expect(counts, [0, 1, 0, 0]);
      });
    }

    test(
      'language notifications tolerate removing and adding observed selections',
      () {
        final languageService = createService();
        final first = languageService.createById(language.id);
        final second = languageService.createById(language.id);
        final listener = MutableDisposable<IDisposable>();
        addTearDown(listener.dispose);
        final events = <String>[];
        void onSecond(String value) => events.add('second:$value');
        final firstListener = first.onDidChange.listen((value) {
          events.add('first:$value');
          listener
            ..clear()
            ..value = second.onDidChange.listen(onSecond);
        });
        listener.value = second.onDidChange.listen(onSecond);

        languageService.dynamicLanguages = [language];
        firstListener.dispose();
        languageService.dynamicLanguages = [];
        listener.clear();

        expect(events, [
          'first:${language.id}',
          'second:$kPlaintextLanguageId',
        ]);
        expect(languageService.listenerCount, 0);
      },
    );
  });

  group('of donaco', () {
    test('asks for the features of a language once', () {
      final service = LanguageService();
      addTearDown(service.dispose);
      final asked = <String>[];
      service.onDidRequestBasicLanguageFeatures.listen(
        (id) => asked.add('basic $id'),
      );
      service.onDidRequestRichLanguageFeatures.listen(
        (id) => asked.add('rich $id'),
      );
      service
        ..requestBasicLanguageFeatures('a')
        ..requestRichLanguageFeatures('a');
      expect(service.hasRequestedRichLanguageFeatures('a'), isTrue);
      expect(service.hasRequestedRichLanguageFeatures('b'), isFalse);
      service
        ..requestRichLanguageFeatures('b')
        ..requestRichLanguageFeatures('b')
        ..requestBasicLanguageFeatures('b');
      expect(asked, ['basic a', 'rich a', 'basic b', 'rich b']);
    });

    test('tells of no request after its end', () {
      final service = LanguageService();
      final asked = <String>[];
      service.onDidRequestBasicLanguageFeatures.listen(asked.add);
      service.onDidRequestRichLanguageFeatures.listen(asked.add);
      service
        ..dispose()
        ..requestRichLanguageFeatures('a');
      expect(asked, isEmpty);
    });

    test('tells of a tokenizer that cannot be made', () async {
      final service = LanguageService();
      addTearDown(service.dispose);
      final factory = tokenizationRegistry.registerFactory(
        'withoutTokenizer',
        _NoTokenizer(() => throw StateError('none')),
      );
      addTearDown(factory.dispose);
      final errors = <Object>[];
      runZonedGuarded(
        () => service.requestRichLanguageFeatures('withoutTokenizer'),
        (error, _) => errors.add(error),
      );
      await pumpEventQueue();
      expect(errors, [isStateError]);
    });

    test('makes the tokenizer of a language that is asked for', () async {
      final service = LanguageService();
      addTearDown(service.dispose);
      final made = Completer<void>();
      final factory = tokenizationRegistry.registerFactory(
        'withFactory',
        _NoTokenizer(made.complete),
      );
      addTearDown(factory.dispose);
      service.requestRichLanguageFeatures('withFactory');
      await made.future;
    });

    test('a selection knows the languages of all registries', () {
      final service = LanguageService();
      addTearDown(service.dispose);
      final selection = service.createByFilepathOrFirstLine(
        ResourceUri.file('/dir/x.ofAll'),
      );
      expect(selection.languageId, kPlaintextLanguageId);
      final registration = service.registerLanguage(
        const LanguageExtensionPoint(id: 'ofAll', extensions: ['.ofAll']),
      );
      expect(selection.languageId, 'ofAll');
      registration.dispose();
    });

    test('a selection follows the files that the user gives a language', () {
      final service = LanguageService();
      addTearDown(service.dispose);
      service.dynamicLanguages = const [
        LanguageExtensionPoint(id: 'one', extensions: ['.one']),
        LanguageExtensionPoint(id: 'two'),
      ];
      final selection = service.createByFilepathOrFirstLine(
        ResourceUri.file('/a.one'),
      );
      final events = <String>[];
      selection.onDidChange.listen(events.add);
      for (final id in ['two', 'gone']) {
        service.configuredAssociations = [
          LanguageAssociation(id: id, mime: '', filenamePattern: '*.one'),
        ];
      }
      service.configuredAssociations = [];
      expect(events, ['two', kPlaintextLanguageId, 'one']);
    });
  });
}
