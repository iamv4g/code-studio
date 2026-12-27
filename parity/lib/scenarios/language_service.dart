import 'dart:async';

import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/uri.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/services/language_service.dart';
import 'package:donaco/src/editor/common/services/languages_associations.dart';

import '../scenario.dart';

/// Covers `languageService.ts`, `languagesRegistry.ts` and
/// `languagesAssociations.ts`: languages that come and go, and what then is known
/// of them and of the files.
class LanguageServiceScenario extends Scenario {
  const LanguageServiceScenario();

  static const _ids = ['a', 'b', 'Ab', 'c', 'plaintext', 'none'];
  static const _names = ['Ay', 'AY', 'Bee', 'a', '', 'Tiếng Việt'];
  static const _mimeTypes = ['text/x', 'text/y', 'text/x-a', 'text/z'];
  static const _extensions = ['.a', '.A', '.d.a', 'b', '.b.a', '', '.việt'];
  static const _filenames = ['x.a', 'Make', 'make', 'y', ''];
  static const _patterns = [
    ...['*.a', '*.b.a', '?.a', '**/dir/*', '/dir/x*', 'M*', '{x,y}', ''],
    ...['**/*.a', '[xy].*', '.*'],
  ];
  static const _firstLines = [
    r'#!.*\bnode\b',
    '^#!',
    'x',
    '(',
    '',
    'a|b',
    '.*',
  ];
  static const _files = [
    ...[
      'file:///dir/x.a',
      'file:///X.A',
      'file:///dir/.d.a',
      'file:///other/y',
    ],
    ...['file:///Make', 'test:make.b.a', 'untitled:Untitled-1', 'file:///'],
    ...['http://host/dir/x.b?x.a#y', 'vscode-notebook-cell:/dir/x.a'],
    ...['data:text/plain;label:x.a;base64,AA==', 'data:;label:;a,', 'data:x.a'],
    ...[
      'data:;label:y;label:Make;description:x.a,',
      'file:///d/z.VI%E1%BB%86T',
    ],
  ];
  static const _lines = [
    ...['', '#!/usr/bin/node', '#! x', 'x', '\u{feff}x', 'yb', '\u{feff}'],
  ];

  @override
  String get name => 'languageService';

  static T _one<T>(Rng rng, List<T> all) => all[rng.below(all.length)];

  static List<T>? _some<T>(Rng rng, List<T> all) => rng.below(2) == 0
      ? null
      : [for (var i = rng.below(4); i > 0; i--) _one(rng, all)];

  static Map<String, Object?> _definition(Rng rng) => {
    'id': _one(rng, _ids),
    'extensions': _some(rng, _extensions),
    'filenames': _some(rng, _filenames),
    'filenamePatterns': _some(rng, _patterns),
    'firstLine': rng.below(2) == 0 ? _one(rng, _firstLines) : null,
    'aliases': _some(rng, _names),
    'mimetypes': _some(rng, _mimeTypes),
    'configuration': rng.below(3) == 0 ? 'file:///conf${rng.below(3)}' : null,
    'icon': rng.below(3) == 0 ? 'file:///icon${rng.below(3)}' : null,
  };

  static Object _association(Rng rng) => {
    'id': _one(rng, _ids),
    'mime': _one(rng, _mimeTypes),
    // The settings of a user cannot name a first line.
    'kind': const ['extension', 'filename', 'filenamePattern'][rng.below(3)],
    'value': rng.below(100),
  };

  static List<Object?> _step(Rng rng) => switch (rng.below(6)) {
    0 || 1 => ['register', _definition(rng)],
    2 => ['dispose', rng.below(3)],
    3 => [
      'configured',
      [for (var i = rng.below(3); i > 0; i--) _association(rng)],
    ],
    _ => [
      'dynamic',
      [for (var i = rng.below(4); i > 0; i--) _definition(rng)],
    ],
  };

  @override
  Object? generate(Rng rng) => {
    'selections': [
      for (var i = 0; i < 4; i++)
        switch (rng.below(4)) {
          0 => ['id', rng.below(8) == 0 ? null : _one(rng, _ids)],
          1 => ['mime', rng.below(8) == 0 ? null : _one(rng, _mimeTypes)],
          _ => [
            'file',
            rng.below(8) == 0 ? null : _one(rng, _files),
            rng.below(4) == 0 ? null : _one(rng, _lines),
          ],
        },
    ],
    'steps': [for (var i = 1 + rng.below(6); i > 0; i--) _step(rng)],
  };

  @override
  Object? run(Object? input) => runZoned(
    () => _run(input! as Map<String, Object?>),
    // It warns of a wrong expression.
    zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
  );
}

ResourceUri? _uri(Object? text) =>
    text == null ? null : ResourceUri.parse(text as String);

List<String>? _texts(Object? list) => (list as List<Object?>?)?.cast();

LanguageExtensionPoint _definitionOf(Object? raw) {
  raw as Map<String, Object?>;
  final icon = _uri(raw['icon']);
  return LanguageExtensionPoint(
    id: raw['id']! as String,
    extensions: _texts(raw['extensions']),
    filenames: _texts(raw['filenames']),
    filenamePatterns: _texts(raw['filenamePatterns']),
    firstLine: raw['firstLine'] as String?,
    aliases: _texts(raw['aliases']),
    mimetypes: _texts(raw['mimetypes']),
    configuration: _uri(raw['configuration']),
    icon: icon == null ? null : LanguageIcon(light: icon, dark: icon),
  );
}

LanguageAssociation _associationOf(Object? raw) {
  raw as Map<String, Object?>;
  String? of(String key, List<String> all) =>
      raw['kind'] == key ? all[(raw['value']! as int) % all.length] : null;
  return LanguageAssociation(
    id: raw['id']! as String,
    mime: raw['mime']! as String,
    extension: of('extension', LanguageServiceScenario._extensions),
    filename: of('filename', LanguageServiceScenario._filenames),
    filenamePattern: of('filenamePattern', LanguageServiceScenario._patterns),
  );
}

Object? _run(Map<String, Object?> input) {
  final service = LanguageService();
  final registrations = <IDisposable>[];
  final events = <Object?>[];
  service.onDidRequestBasicLanguageFeatures.listen(
    (id) => events.add(['basic', id]),
  );
  service.onDidRequestRichLanguageFeatures.listen(
    (id) => events.add(['rich', id]),
  );
  final selections = [
    for (final selection in input['selections']! as List<Object?>)
      switch (selection! as List<Object?>) {
        ['id', final String? id] => service.createById(id),
        ['mime', final String? mimeType] => service.createByMimeType(mimeType),
        [_, final uri, final String? firstLine] =>
          service.createByFilepathOrFirstLine(_uri(uri), firstLine),
        _ => throw ArgumentError.value(selection),
      },
  ];
  // The last one has no listener.
  final listeners = [
    for (final (i, selection) in selections.take(3).indexed)
      selection.onDidChange.listen((id) => events.add([i, id])),
  ];

  Object? take() {
    final taken = [...events];
    events.clear();
    return [
      taken,
      [for (final selection in selections) selection.languageId],
      service.registeredLanguageIds,
      [
        for (final it in service.sortedRegisteredLanguageNames)
          [it.languageName, it.languageId],
      ],
      [
        for (final id in LanguageServiceScenario._ids)
          [
            service.isRegisteredLanguageId(id),
            service.languageIdCodec.encodeLanguageId(id).value,
            service.getLanguageName(id),
            service.getMimeType(id),
            service.getExtensions(id),
            service.getFilenames(id),
            service.getIcon(id)?.light.toString(),
            [for (final uri in service.getConfigurationFiles(id)) '$uri'],
            service.getLanguageIdByLanguageName(id),
          ],
      ],
      [
        for (final name in LanguageServiceScenario._names)
          service.getLanguageIdByLanguageName(name),
        for (final mimeType in LanguageServiceScenario._mimeTypes)
          service.getLanguageIdByMimeType(mimeType),
      ],
      [
        for (final file in LanguageServiceScenario._files)
          for (final line in LanguageServiceScenario._lines)
            service.guessLanguageIdByFilepathOrFirstLine(_uri(file), line),
      ],
    ];
  }

  try {
    return [
      take(),
      for (final step in input['steps']! as List<Object?>)
        () {
          switch (step! as List<Object?>) {
            case ['register', final definition]:
              registrations.add(
                service.registerLanguage(_definitionOf(definition)),
              );
              service.requestBasicLanguageFeatures('a');
            case ['dispose', final int i]:
              if (i < registrations.length) {
                registrations.removeAt(i).dispose();
              }
              service.requestRichLanguageFeatures('b');
            case ['dynamic', final List<Object?> definitions]:
              service.dynamicLanguages = [...definitions.map(_definitionOf)];
            case ['configured', final List<Object?> associations]:
              service.configuredAssociations = associations.map(_associationOf);
          }
          return take();
        }(),
    ];
  } finally {
    for (final it in [...listeners, ...registrations, service]) {
      it.dispose();
    }
  }
}
