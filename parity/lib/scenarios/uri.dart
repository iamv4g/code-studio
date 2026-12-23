import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers `uri.ts` on a system that is not Windows. Upstream chooses the
/// system when it is loaded, so that Windows is left to the tests.
class UriScenario extends Scenario {
  const UriScenario();

  @override
  String get name => 'uri';

  static const _schemes = ['file', 'http', 'HTTPS', 'a', 'x+y', '', '+', 'a b'];
  static const _parts = [
    '/', '/', '/', ':', '@', '?', '#', '[', ']', '%', '%25', '%C3%B6', '%C3', //
    '%EF%BB%BF', '%zz', '%4', 'C:', 'c:', 'a', 'Bc', '~', '.', '..', '-', '_',
    ' ', "'", '"', r'\', '+', '&', '=', '\u00e9', '\u{1F600}', '\ud800',
    '\n', '<', '\u0000',
    // Bytes that are only right in some places.
    '%41', '%80', '%90', '%A0', '%BF', '%C2', '%E0', '%E1', '%ED', '%F0', '%F4',
  ];

  static String _text(Rng rng, int max) => [
    for (var i = rng.below(max); i > 0; i--) _parts[rng.below(_parts.length)],
  ].join();

  @override
  Object? generate(Rng rng) => {
    'text':
        '${_schemes[rng.below(5)]}:${const ['', '//'][rng.below(2)]}'
        '${_text(rng, 10)}',
    'file': _text(rng, 8),
    'components': [
      _schemes[rng.below(_schemes.length)],
      // Often without an authority, and mostly with a path that fits.
      if (rng.below(2) == 0) '' else _text(rng, 5),
      '${const ['', '/', '/'][rng.below(3)]}${_text(rng, 6)}',
      _text(rng, 4),
      _text(rng, 4),
    ],
    'isStrict': rng.below(2) == 0,
    'fragments': [for (var i = rng.below(3); i > 0; i--) _text(rng, 5)],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final text = input['text']! as String;
    final isStrict = input['isStrict']! as bool;
    final fragments = (input['fragments']! as List<Object?>).cast<String>();
    final [scheme, authority, path, query, fragment] =
        (input['components']! as List<Object?>).cast<String>();
    final all = [
      () => ResourceUri.parse(text, strict: isStrict),
      () => ResourceUri.parse(text.substring(text.indexOf(':') + 1)),
      () => ResourceUri.file(input['file']! as String),
      () => ResourceUri(
        scheme: scheme,
        authority: authority,
        path: path,
        query: query,
        fragment: fragment,
        strict: isStrict,
      ),
      () => ResourceUri.parse(text).copyWith(scheme: scheme, path: path),
      () =>
          ResourceUri.parse(text)
              .copyWith(authority: authority, query: query, fragment: fragment),
      () => ResourceUri.parse(text).joinPath(fragments),
      () => ResourceUri.fromJson({
        'scheme': scheme,
        'authority': authority,
        'path': path,
        'query': query,
        'fragment': fragment,
      }),
    ];
    return [
      for (final create in all)
        _attempt(() {
          final uri = create();
          return [
            uri.scheme,
            uri.authority,
            uri.path,
            uri.query,
            uri.fragment,
            uri.fsPath,
            uri.toFsPath(keepDriveLetterCasing: true),
            uri.toString(skipEncoding: true),
            _attempt(uri.toString),
            uri.toJson(),
          ];
        }),
    ];
  }

  static Object? _attempt(Object? Function() body) {
    try {
      return body();
    } on FormatException catch (error) {
      return error.message;
    } on StateError catch (error) {
      return error.message;
    }
  }
}
