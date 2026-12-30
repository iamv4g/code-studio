import 'dart:async';
import 'dart:typed_data';

import 'package:avide_textmate/avide_textmate.dart';
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import 'editor.dart';

void main() {
  late EditorServices services;
  late List<String> read;
  late List<Object> errors;

  setUp(() {
    services = createServices();
    read = [];
    errors = [];
  });

  /// Colors with [grammars] until the test ends.
  TextMateColoring createColoring({
    Map<String, String?> grammars = kGrammars,
    Future<String?> Function(String scopeName)? readGrammar,
    Future<Uint8List?> Function(String scopeName)? readPackedGrammar,
    void Function(String scopeName, Object error)? onUnusablePack,
    Map<String, List<String>> injections = const {},
    TextMateTheme? theme,
    int maxLineLength = 20000,
  }) {
    final coloring = TextMateColoring(
      languages: services.languages,
      readGrammar: (scopeName) async {
        read.add(scopeName);
        return await (readGrammar?.call(scopeName) ?? grammars[scopeName]);
      },
      readPackedGrammar: readPackedGrammar,
      onUnusablePack: onUnusablePack,
      injectionsOf: (scopeName) => injections[scopeName] ?? const [],
      theme: theme ?? dark,
      onError: (error, _) => errors.add(error),
      maxLineLength: maxLineLength,
    );
    addTearDown(coloring.dispose);
    return coloring;
  }

  ITextModel open(String text, {String language = 'toy'}) {
    final model = services.createText(text, language: language);
    addTearDown(model.dispose);
    return model;
  }

  Future<ITextModel> openColored(String text) async {
    createColoring().add(kToyLanguage);
    final model = open(text);
    await settle();
    return model;
  }

  test('colors a text', () async {
    final model = await openColored('if x # y\n"a"');
    expect(
      model.colorsOf(1),
      'if #0000ff bold,  x  #111111, # y #00ff00 italic',
    );
    expect(model.colorsOf(2), '"a" #ff0000');
    expect(model.typesOf(1), 'if other toy,  x  other toy, # y comment toy');
    expect(model.typesOf(2), '"a" string toy');
    expect(errors, isEmpty);
  });

  test('reads a grammar when the first text needs it, and once', () async {
    final coloring = createColoring()..add(kToyLanguage);
    await settle();
    expect(read, isEmpty);
    open('if');
    open('end');
    await settle();
    expect(read, ['source.toy', 'source.calc']);
    coloring.add(const TextMateLanguage('calc', scopeName: 'source.calc'));
    await settle();
    expect(read, hasLength(2));
    final model = open('1', language: 'calc');
    await settle();
    expect(model.colorsOf(1), '1 #ff00ff');
    expect(read, hasLength(2));
  });

  test('takes a grammar as a pack, and the text without one', () async {
    final unusable = <String>[];
    createColoring(
      readPackedGrammar: (scopeName) async {
        final pack = packGrammar(kGrammars[scopeName]!);
        return scopeName == 'source.toy' ? pack : pack.sublist(1);
      },
      onUnusablePack: (scopeName, error) => unusable.add('$scopeName $error'),
    ).add(kToyLanguage);
    final model = open('if x<calc>1</calc>');
    await settle();
    expect(
      model.colorsOf(1),
      'if #0000ff bold,  x<calc> #111111, 1 #ff00ff, </calc> #111111',
    );
    expect(read, ['source.calc']);
    expect(unusable, ['source.calc FormatException: The pack is not whole']);
    expect(errors, isEmpty);
  });

  test('says nothing of a pack after the end', () async {
    final pack = Completer<Uint8List?>();
    final coloring = createColoring(
      readPackedGrammar: (_) => pack.future,
      onUnusablePack: (scopeName, _) => fail(scopeName),
    )..add(kToyLanguage);
    open('if');
    await settle();
    coloring.dispose();
    pack.complete(Uint8List(1));
    await settle();
    expect(errors, isEmpty);
  });

  test('an edit in the middle changes the lines behind it', () async {
    final model = await openColored('if\nif\nif\nif');
    expect(model.colorsOf(4), 'if #0000ff bold');
    model.replace(const Range(2, 1, 2, 1), '/*');
    expect(model.colorsOf(4), 'if #00ff00 italic');
    expect(model.colorsOf(1), 'if #0000ff bold');
    model.replace(const Range(3, 1, 3, 1), 'x*/ ');
    expect(model.colorsOf(3), 'x*/ #00ff00 italic,   #111111, if #0000ff bold');
    expect(model.colorsOf(4), 'if #0000ff bold');
    model.replace(const Range(1, 3, 2, 3), '\n"');
    expect(model.colorsOf(2), '"if #ff0000');
    expect(model.colorsOf(4), 'if #ff0000');
    while (model.canUndo) {
      await model.undo();
    }
    expect(model.getValue(), 'if\nif\nif\nif');
    expect(model.colorsOf(4), 'if #0000ff bold');
  });

  test('goes on by itself in a text that an editor shows', () async {
    createColoring().add(kToyLanguage);
    final model = open('/*${'\nif' * 5000}');
    final editor = CodeEditor(services, text: model);
    addTearDown(editor.dispose);
    final watch = Stopwatch()..start();
    while (!model.tokenization.hasAccurateTokensForLine(5001) ||
        !model.tokenization.hasTokens) {
      expect(watch.elapsed.inSeconds, lessThan(20));
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(model.colorsOf(5001, isForced: false), 'if #00ff00 italic');
  });

  group('a language within another one', () {
    test('has its own colors and its own name', () async {
      final asked = <String>[];
      final listener = services.languages.onDidRequestBasicLanguageFeatures
          .listen(asked.add);
      addTearDown(listener.dispose);
      final model = await openColored('if\n<calc>if 1</calc>\n<calc>2</calc>');
      model.colorsOf(1);
      expect(asked, ['toy']);
      expect(
        model.colorsOf(2),
        '<calc> #111111, if  #111111, 1 #ff00ff, </calc> #111111',
      );
      expect(
        model.typesOf(2),
        '<calc> other toy, if  other calc, 1 other calc, </calc> other toy',
      );
      model.colorsOf(3);
      expect(asked, ['toy', 'calc']);
    });

    test('has its own brackets', () async {
      services.languageConfigurations
        ..register(
          'toy',
          const LanguageConfiguration(brackets: [(open: '(', close: ')')]),
        )
        ..register(
          'calc',
          const LanguageConfiguration(brackets: [(open: '[', close: ']')]),
        );
      final model = await openColored('( [ ) ] <calc>[ ( ] )</calc>');
      model.tokenization.forceTokenization(1);
      expect(
        [
          for (final column in [1, 3, 15, 17])
            model.bracketPairs
                .matchBracket(Position(1, column))
                ?.$2
                .startColumn,
        ],
        [5, null, 19, null],
      );
    });

    test('is left out when nobody has registered it', () async {
      createColoring().add(
        const TextMateLanguage(
          'toy',
          scopeName: 'source.toy',
          embeddedLanguages: {'meta.embedded.calc': 'nothing'},
        ),
      );
      final model = open('<calc>1</calc>');
      await settle();
      expect(
        model.typesOf(1),
        '<calc> other toy, 1 other toy, </calc> other toy',
      );
    });
  });

  group('brackets', () {
    Future<ITextModel> openWith(TextMateLanguage language) async {
      final registration = services.languageConfigurations.register(
        'toy',
        const LanguageConfiguration(brackets: [(open: '(', close: ')')]),
      );
      addTearDown(registration.dispose);
      createColoring().add(language);
      final model = open('("){)}"<calc>)</calc>)');
      await settle();
      model.tokenization.forceTokenization(1);
      return model;
    }

    int? partner(ITextModel model) =>
        model.bracketPairs.matchBracket(const Position(1, 1))?.$2.startColumn;

    test('in a comment or a string do not count', () async {
      final model = await openWith(
        const TextMateLanguage('toy', scopeName: 'source.toy'),
      );
      expect(partner(model), 14);
    });

    test('do not count where the language says it', () async {
      final model = await openWith(
        const TextMateLanguage(
          'toy',
          scopeName: 'source.toy',
          unbalancedBrackets: ['meta.embedded.calc'],
        ),
      );
      expect(partner(model), 22);
    });

    test('count only where the language says it', () async {
      final model = await openWith(
        const TextMateLanguage(
          'toy',
          scopeName: 'source.toy',
          balancedBrackets: ['keyword'],
        ),
      );
      expect(partner(model), isNull);
    });

    test('count in a string that is none for the language', () async {
      final model = await openWith(
        const TextMateLanguage(
          'toy',
          scopeName: 'source.toy',
          tokenTypes: {'meta.template': StandardTokenType.other},
        ),
      );
      expect(
        model.typesOf(1),
        startsWith('( other toy, ") string toy, {)} other toy, " string toy'),
      );
      expect(partner(model), 5);
    });
  });

  group('another theme', () {
    final light = themeOf([
      {
        'scope': 'keyword',
        'settings': {'foreground': '#abcdef'},
      },
    ]);

    test('colors all lines anew', () async {
      final coloring = createColoring()..add(kToyLanguage);
      final model = open('/*\nif*/ if');
      await settle();
      expect(model.colorsOf(2), startsWith('if*/ #00ff00 italic'));
      var changes = 0;
      final listener = model.onDidChangeTokens.listen((event) {
        if (event.ranges.first case (fromLineNumber: 1, toLineNumber: 2)) {
          changes++;
        }
      });
      addTearDown(listener.dispose);
      coloring.theme = light;
      expect(coloring.theme, light);
      expect(changes, 1);
      expect(model.colorsOf(2), 'if*/ #111111,   #111111, if #abcdef');
      expect(model.typesOf(2), 'if*/ comment toy,   other toy, if other toy');
      expect(
        tokenizationRegistry.defaultBackground?.formatHex(),
        color('#eeeeee').formatHex(),
      );
    });

    test('is there at once in the lines that an editor shows', () async {
      final coloring = createColoring()..add(kToyLanguage);
      final model = open('if\nif');
      await settle();
      final view = model.onBeforeAttached()
        ..setVisibleLines([
          (startLineNumber: 1, endLineNumber: 2),
        ], stabilized: true);
      addTearDown(() => model.onBeforeDetached(view));
      expect(model.colorsOf(2, isForced: false), 'if #0000ff bold');
      coloring.theme = light;
      expect(model.colorsOf(1, isForced: false), 'if #abcdef');
      expect(model.colorsOf(2, isForced: false), 'if #abcdef');
    });

    test('that is the same one changes nothing', () async {
      final coloring = createColoring()..add(kToyLanguage);
      final model = open('if');
      await settle();
      var changes = 0;
      final listener = tokenizationRegistry.onDidChange.listen(
        (_) => changes++,
      );
      addTearDown(listener.dispose);
      coloring.theme = dark;
      expect(changes, 0);
      expect(model.colorsOf(1), 'if #0000ff bold');
    });

    test('counts for a grammar that comes later', () async {
      final ready = Completer<String>();
      final coloring = createColoring(readGrammar: (_) => ready.future)
        ..add(const TextMateLanguage('toy', scopeName: 'source.toy'));
      final model = open('if');
      coloring.theme = light;
      ready.complete(kToy);
      await settle();
      expect(model.colorsOf(1), 'if #abcdef');
    });

    test('may have fonts, which are not shown yet', () async {
      createColoring(
        theme: themeOf([
          {
            'scope': 'keyword',
            'settings': {
              'foreground': '#abcdef',
              'fontFamily': 'Serif',
              'fontSize': 2,
              'lineHeight': 1.5,
            },
          },
        ]),
      ).add(kToyLanguage);
      final model = open('if x');
      await settle();
      expect(model.colorsOf(1), 'if #abcdef,  x #111111');
    });
  });

  group('a grammar that comes late', () {
    test('colors a text that is open in two editors', () async {
      final model = open('if x');
      final editors = [
        for (var i = 0; i < 2; i++) CodeEditor(services, text: model),
      ];
      final told = [0, 0];
      for (final (i, editor) in editors.indexed) {
        addTearDown(editor.dispose);
        editor.onDidChangeTokens.listen((_) => told[i]++);
      }
      await settle();
      expect(model.colorsOf(1), startsWith('if x'));
      createColoring().add(kToyLanguage);
      await settle();
      // Nobody asks for right tokens here: both editors were told.
      expect(told, [greaterThan(0), greaterThan(0)]);
      expect(model.colorsOf(1), 'if #0000ff bold,  x #111111');
      for (final editor in editors) {
        final tokens = editor.viewModel.getViewLineData(1).tokens;
        expect(tokens.count, 2);
        expect(tokens.getPresentation(0).bold, isTrue);
      }
    });

    test('takes the place of one that was there', () async {
      final coloring = createColoring(
        grammars: {
          ...kGrammars,
          'other': '{"patterns": [{"match": "x", "name": "keyword"}]}',
        },
      );
      final first = coloring.add(kToyLanguage);
      final model = open('if x');
      await settle();
      expect(model.colorsOf(1), 'if #0000ff bold,  x #111111');
      coloring.add(const TextMateLanguage('toy', scopeName: 'other'));
      await settle();
      expect(model.colorsOf(1), 'if  #111111, x #0000ff bold');
      first.dispose();
      expect(model.colorsOf(1), 'if  #111111, x #0000ff bold');
    });
  });

  group('a grammar that', () {
    Future<ITextModel> openWith(
      Future<String?> Function(String scopeName) readGrammar,
    ) async {
      createColoring(readGrammar: readGrammar)
        ..add(kToyLanguage)
        ..add(const TextMateLanguage('calc', scopeName: 'source.calc'));
      final model = open('if 1');
      final other = open('1', language: 'calc');
      await settle();
      expect(other.colorsOf(1), '1 #ff00ff');
      return model;
    }

    test('cannot be read leaves its language without colors', () async {
      final model = await openWith(
        (scopeName) async => scopeName == 'source.toy'
            ? throw StateError('no file')
            : kGrammars[scopeName],
      );
      expect(errors.single, isA<StateError>());
      expect(model.tokenization.getLineTokens(1).count, 1);
      expect(model.tokenization.hasTokens, isFalse);
    });

    test('is not valid leaves its language without colors', () async {
      final model = await openWith(
        (scopeName) async =>
            scopeName == 'source.toy' ? '{"patterns": ' : kGrammars[scopeName],
      );
      expect(errors.single, isA<FormatException>());
      expect(model.tokenization.hasTokens, isFalse);
    });

    test('is not there leaves its language without colors', () async {
      final model = await openWith(
        (scopeName) async =>
            scopeName == 'source.toy' ? null : kGrammars[scopeName],
      );
      expect(errors, isEmpty);
      expect(model.tokenization.hasTokens, isFalse);
    });

    test('is included and not valid is left out', () async {
      createColoring(grammars: {'source.toy': kToy, 'source.calc': '{'})
          .add(kToyLanguage);
      final model = open('if <calc>1</calc>');
      await settle();
      expect(
        model.colorsOf(1),
        'if #0000ff bold,  <calc> #111111, 1 #111111, </calc> #111111',
      );
      await settle();
      expect(errors.single, isA<FormatException>());
    });

    test('is included and cannot be read leaves both without', () async {
      createColoring(
        readGrammar: (scopeName) async => scopeName == 'source.calc'
            ? throw StateError('no file')
            : kGrammars[scopeName],
      ).add(kToyLanguage);
      final model = open('if');
      await settle();
      expect(errors.single, isA<StateError>());
      expect(model.tokenization.hasTokens, isFalse);
    });

    test('shows its error only in a line tells it after the line', () async {
      late final ITextModel other;
      var isTold = false;
      final coloring = TextMateColoring(
        languages: services.languages,
        readGrammar: (scopeName) async =>
            scopeName == 'source.calc' ? '{"patterns": [}' : kToy,
        theme: dark,
        onError: (_, _) {
          isTold = true;
          other.tokenization.forceTokenization(1);
        },
      )..add(kToyLanguage);
      addTearDown(coloring.dispose);
      other = open('"');
      final model = open('x');
      await settle();
      model.replace(const Range(1, 1, 1, 2), '<calc>1</calc> if "s"');
      expect(
        model.colorsOf(1),
        endsWith('</calc>  #111111, if #0000ff bold,   #111111, "s" #ff0000'),
      );
      expect(isTold, isFalse);
      await settle();
      expect(isTold, isTrue);
    });

    test('shows its error in a line says nothing after the end', () async {
      final coloring = createColoring(
        grammars: {'source.toy': kToy, 'source.calc': '{"patterns": [}'},
      )..add(kToyLanguage);
      final model = open('x');
      await settle();
      model
        ..replace(const Range(1, 1, 1, 2), '<calc>1</calc>')
        ..tokenization.forceTokenization(1);
      coloring.dispose();
      await settle();
      expect(errors, isEmpty);
    });

    test('failed can be tried again', () async {
      var isBroken = true;
      final coloring = createColoring(
        readGrammar: (scopeName) async =>
            isBroken ? throw StateError('no file') : kGrammars[scopeName],
      );
      final registration = coloring.add(kToyLanguage);
      final model = open('if');
      await settle();
      expect(errors, hasLength(1));
      isBroken = false;
      registration.dispose();
      coloring.add(kToyLanguage);
      await settle();
      expect(model.colorsOf(1), 'if #0000ff bold');
      expect(errors, hasLength(1));
    });
  });

  group('a language that is not registered', () {
    const later = TextMateLanguage('later', scopeName: 'source.toy');

    void register() {
      final registration = services.languages.registerLanguage(
        const LanguageExtensionPoint(id: 'later'),
      );
      addTearDown(registration.dispose);
    }

    test('has no colors until it is', () async {
      createColoring().add(later);
      final model = open('if')..setLanguage('later');
      await settle();
      expect(read, isEmpty);
      expect(model.tokenization.hasTokens, isFalse);
      register();
      await settle();
      expect(model.colorsOf(1), 'if #0000ff bold');
      expect(model.typesOf(1), 'if other later');
    });

    test('has no tokenizer for who asks for one', () async {
      createColoring().add(later);
      expect(await tokenizationRegistry.getOrCreate('later'), isNull);
      register();
      expect(await tokenizationRegistry.getOrCreate('later'), isNotNull);
    });

    test('and is not the one that comes', () async {
      createColoring().add(later);
      open('if').setLanguage('later');
      final registration = services.languages.registerLanguage(
        const LanguageExtensionPoint(id: 'another'),
      );
      addTearDown(registration.dispose);
      await settle();
      expect(read, isEmpty);
      register();
      await settle();
      expect(read, ['source.toy', 'source.calc']);
    });

    test('is not waited for after the end', () async {
      final added = createColoring().add(later);
      final model = open('if')..setLanguage('later');
      await settle();
      added.dispose();
      register();
      await settle();
      expect(read, isEmpty);
      expect(model.tokenization.hasTokens, isFalse);
    });
  });

  test('takes in the rules of grammars that are injected', () async {
    createColoring(
      grammars: {
        ...kGrammars,
        'todo':
            '{"injectionSelector": "L:comment", '
            '"patterns": [{"match": "TODO", "name": "keyword.todo"}]}',
      },
      injections: {
        'source.toy': ['todo'],
      },
    ).add(kToyLanguage);
    final model = open('TODO /* TODO */');
    await settle();
    expect(
      model.colorsOf(1),
      'TODO  #111111, /*  #00ff00 italic, TODO #0000ff bold, '
      ' */ #00ff00 italic',
    );
  });

  test('a line that is too long has no colors, and the next one has', () async {
    createColoring(maxLineLength: 10).add(kToyLanguage);
    final model = open('/*\nif    end\nif     end\n*/ if');
    await settle();
    expect(model.colorsOf(2), 'if    end #00ff00 italic');
    expect(model.colorsOf(3), 'if     end #111111');
    expect(model.colorsOf(4), '*/ #00ff00 italic,   #111111, if #0000ff bold');
  });

  test(
    'without a limit of the app a line has at most 19999 characters',
    () async {
      final coloring = TextMateColoring(
        languages: services.languages,
        readGrammar: (scopeName) async => kGrammars[scopeName],
        theme: dark,
      )..add(kToyLanguage);
      addTearDown(coloring.dispose);
      final model = open('${'x' * 19996} if\n${'x' * 19997} if');
      await settle();
      expect(model.colorsOf(1), endsWith(' #111111, if #0000ff bold'));
      expect(model.colorsOf(2), endsWith('x if #111111'));
    },
  );

  group('the end', () {
    test('of a language takes its colors away', () async {
      final coloring = createColoring();
      final registration = coloring.add(kToyLanguage);
      coloring.add(const TextMateLanguage('calc', scopeName: 'source.calc'));
      final model = open('if');
      final other = open('1', language: 'calc');
      await settle();
      expect(model.colorsOf(1), 'if #0000ff bold');
      registration.dispose();
      model.colorsOf(1);
      expect(model.tokenization.hasTokens, isFalse);
      expect(other.colorsOf(1), '1 #ff00ff');
      // A theme does not bring them back.
      coloring.theme = themeOf(const []);
      model.colorsOf(1);
      expect(model.tokenization.hasTokens, isFalse);
      expect(other.colorsOf(1), '1 #111111');
    });

    test('of all takes all colors away', () async {
      final coloring = createColoring()..add(kToyLanguage);
      final model = open('if');
      await settle();
      expect(model.colorsOf(1), 'if #0000ff bold');
      coloring.dispose();
      model.colorsOf(1);
      expect(model.tokenization.hasTokens, isFalse);
      expect(tokenizationRegistry.get('toy'), isNull);
    });

    test('of the last one does not bring back the one before', () async {
      final coloring = createColoring()..add(kToyLanguage);
      final last = coloring.add(kToyLanguage);
      final model = open('if');
      await settle();
      expect(model.colorsOf(1), 'if #0000ff bold');
      last.dispose();
      model.colorsOf(1);
      expect(model.tokenization.hasTokens, isFalse);
    });

    group('of a language', testOn: 'vm', () {
      /// Whether nobody holds what [reference] is for.
      Future<bool> isGone(WeakReference<Object> reference) async {
        // Only new objects make the garbage collector run.
        final other = <List<int>>[];
        for (var i = 0; i < 500 && reference.target != null; i++) {
          other.add(.filled(200000, i));
          if (other.length > 60) other.clear();
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        return reference.target == null;
      }

      Future<IDisposable> show(
        TextMateColoring coloring,
        TextMateLanguage language,
      ) async {
        final added = coloring.add(language);
        final model = services.createText('if', language: 'toy');
        await settle();
        expect(model.colorsOf(1), 'if #0000ff bold');
        model.dispose();
        return added;
      }

      test('lets its tokenizer go', () async {
        final coloring = createColoring();
        final added = await show(coloring, kToyLanguage);
        final tokenizer = WeakReference(tokenizationRegistry.get('toy')!);
        added.dispose();
        expect(await isGone(tokenizer), isTrue);
        // Who still has these two does not hold it.
        added.dispose();
        expect(coloring.theme, dark);
      });

      test('lets all of it go', () async {
        final coloring = createColoring();
        Future<WeakReference<Object>> showAndEnd() async {
          const id = 'toy';
          // ignore: prefer_const_constructors, a constant is never let go.
          final language = TextMateLanguage(id, scopeName: 'source.toy');
          (await show(coloring, language)).dispose();
          return WeakReference(language);
        }

        expect(await isGone(await showAndEnd()), isTrue);
        expect(coloring.theme, dark);
      });
    });

    test('of all by a listener while a language is added', () async {
      final coloring = createColoring()..add(kToyLanguage);
      final model = open('if');
      await settle();
      expect(model.colorsOf(1), 'if #0000ff bold');
      final listener = tokenizationRegistry.onDidChange.listen(
        (_) => coloring.dispose(),
      );
      addTearDown(listener.dispose);
      coloring.add(kToyLanguage);
      await settle();
      expect(tokenizationRegistry.get('toy'), isNull);
      expect(model.tokenization.hasTokens, isFalse);
    });

    test('of all is the end also for what comes after it', () async {
      final first = createColoring()..dispose();
      createColoring().add(kToyLanguage);
      final model = open('if');
      await settle();
      first
        ..theme = themeOf(const [])
        ..add(const TextMateLanguage('calc', scopeName: 'source.calc'));
      expect(model.colorsOf(1), 'if #0000ff bold');
      read.clear();
      final other = open('1', language: 'calc');
      await settle();
      expect(read, isEmpty);
      expect(other.tokenization.hasTokens, isFalse);
    });

    for (final (name, isAll) in [('a language', false), ('all', true)]) {
      for (final isBroken in [false, true]) {
        test('of $name while ${isBroken ? 'an error' : 'its grammar'} is on '
            'its way', () async {
          final ready = Completer<String>();
          final coloring = createColoring(readGrammar: (_) => ready.future);
          final registration = coloring.add(kToyLanguage);
          final model = open('if');
          await settle();
          expect(read, ['source.toy']);
          (isAll ? coloring : registration).dispose();
          if (isBroken) {
            ready.completeError(StateError('no file'));
          } else {
            ready.complete(kToy);
          }
          await settle();
          expect(errors, isEmpty);
          expect(tokenizationRegistry.get('toy'), isNull);
          expect(model.tokenization.hasTokens, isFalse);
        });
      }
    }

    test('of all while an included grammar is on its way', () async {
      final ready = Completer<String>();
      final coloring = createColoring(
        readGrammar: (scopeName) async =>
            scopeName == 'source.toy' ? kToy : await ready.future,
      )..add(kToyLanguage);
      open('if');
      await settle();
      expect(read, ['source.toy', 'source.calc']);
      coloring.dispose();
      ready.complete('{');
      await settle();
      expect(errors, isEmpty);
    });
  });
}
