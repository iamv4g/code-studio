import 'package:collection/collection.dart';

import '../../../base/common/console.dart';
import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/strings.dart';
import '../../../base/common/uri.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../languages/language.dart';
import '../languages/modes_registry.dart';
import 'languages_associations.dart';

const _kNullLanguageId = 'vs.editor.nullLanguage';

class LanguageIdCodec() implements ILanguageIdCodec {
  final List<String> _languages = [];
  final Map<String, LanguageId> _numbers = {};

  this {
    // The numbers of LanguageId.
    register(_kNullLanguageId);
    register(kPlaintextLanguageId);
  }

  /// Gives [languageId] a number, if it has none.
  void register(String languageId) {
    // A token has no room for more. Such a language counts as an unknown one.
    if (_languages.length <= kLanguageIdMask) {
      _numbers.putIfAbsent(languageId, () {
        _languages.add(languageId);
        return LanguageId(_languages.length - 1);
      });
    }
  }

  @override
  LanguageId encodeLanguageId(String languageId) =>
      _numbers[languageId] ?? .nullLanguage;

  @override
  String decodeLanguageId(LanguageId languageId) =>
      _languages.elementAtOrNull(languageId.value) ?? _kNullLanguageId;
}

/// The languages that are known, with their names and their files.
///
/// They are put together from the definitions when somebody asks for them, so
/// that it costs little to register many one after the other.
class LanguagesRegistry({
  final bool _usesModesRegistry = true,
  final bool _warnsOnOverwrite = false,
}) extends Disposable {
  this {
    registerDisposable(_onDidChange);
    if (_usesModesRegistry) {
      _update();
      registerDisposable(
        modesRegistry.onDidChangeLanguages.listen((_) => _update()),
      );
    }
  }

  final _onDidChange = Emitter<void>(
    leakWarningThreshold: 200,
    leakWarningName: 'LanguagesRegistry._onDidChange',
  );
  Event<void> get onDidChange => _onDidChange.event;

  final LanguageIdCodec languageIdCodec = LanguageIdCodec();

  /// Those of [modesRegistry] at the last change. It does not tell that one has
  /// gone.
  List<LanguageExtensionPoint> _definitions = const [];

  /// Languages beside those of [modesRegistry], which come and go together.
  List<LanguageExtensionPoint> get dynamicLanguages => _dynamicLanguages;
  List<LanguageExtensionPoint> _dynamicLanguages = const [];
  set dynamicLanguages(List<LanguageExtensionPoint> value) {
    _dynamicLanguages = List.unmodifiable(value);
    _update();
  }

  /// The files that the user has given a language, which wins over what the
  /// languages say.
  set configuredAssociations(Iterable<LanguageAssociation> value) {
    _configured = LanguageAssociations();
    value.forEach(_configured.add);
    _onDidChange.fire(null);
  }

  LanguageAssociations _configured = LanguageAssociations();

  _Languages? _known;
  _Languages get _languages => _known ??= _Languages([
    ..._definitions,
    ..._dynamicLanguages,
  ], warnsOnOverwrite: _warnsOnOverwrite);

  void _update() {
    _known = null;
    if (_usesModesRegistry) {
      _definitions = [...modesRegistry.languages];
    }
    for (final LanguageExtensionPoint(:id) in _definitions) {
      languageIdCodec.register(id);
    }
    for (final LanguageExtensionPoint(:id) in _dynamicLanguages) {
      languageIdCodec.register(id);
    }
    _onDidChange.fire(null);
  }

  /// Registers a language for all registries.
  IDisposable registerLanguage(LanguageExtensionPoint definition) =>
      modesRegistry.registerLanguage(definition);

  bool isRegisteredLanguageId(String languageId) =>
      _languages.byId.containsKey(languageId);

  List<String> get registeredLanguageIds => _languages.byId.keys.toList();

  List<LanguageNameIdPair> get sortedRegisteredLanguageNames {
    final names = [
      for (final MapEntry(key: languageName, value: languageId)
          in _languages.byName.entries)
        LanguageNameIdPair(languageName: languageName, languageId: languageId),
    ];
    // Names that differ only in their case keep their order.
    mergeSort(
      names,
      compare: (a, b) => compareIgnoreCase(a.languageName, b.languageName),
    );
    return names;
  }

  String? getLanguageName(String languageId) =>
      _languages.byId[languageId]?.name;

  String? getMimeType(String languageId) =>
      _languages.byId[languageId]?.mimeTypes.first;

  List<String> getExtensions(String languageId) =>
      .unmodifiable(_languages.byId[languageId]?.extensions ?? const []);

  List<String> getFilenames(String languageId) =>
      .unmodifiable(_languages.byId[languageId]?.filenames ?? const []);

  LanguageIcon? getIcon(String languageId) => _languages.byId[languageId]?.icon;

  List<ResourceUri> getConfigurationFiles(String languageId) => .unmodifiable(
    _languages.byId[languageId]?.configurationFiles ?? const [],
  );

  String? getLanguageIdByLanguageName(String languageName) =>
      _languages.byLowerCaseName[languageName.toLowerCase()];

  String? getLanguageIdByMimeType(String? mimeType) =>
      _languages.byMimeType[mimeType];

  String? guessLanguageIdByFilepathOrFirstLine(
    ResourceUri? resource, [
    String? firstLine,
  ]) => LanguageAssociations.find(
    [_configured, _languages.associations],
    resource,
    firstLine ?? '',
  )?.id;
}

/// What [LanguagesRegistry] has made of the definitions.
class _Languages(
  List<LanguageExtensionPoint> definitions, {
  required final bool _warnsOnOverwrite,
}) {
  final LanguageAssociations associations = LanguageAssociations();
  final Map<String, _Language> byId = {};
  final Map<String, String> byName = {};

  /// With all aliases, and the ids themselves.
  final Map<String, String> byLowerCaseName = {};
  final Map<String, String> byMimeType = {};

  this {
    for (final definition in definitions) {
      final language = byId[definition.id] ??= _Language();
      _associate(definition, language.merge(definition));
    }
    for (final MapEntry(key: id, value: language) in byId.entries) {
      if (language.name case final name?) {
        byName[name] = id;
      }
      for (final alias in language.aliases) {
        byLowerCaseName[alias.toLowerCase()] = id;
      }
      for (final mimeType in language.mimeTypes) {
        byMimeType[mimeType] = id;
      }
    }
  }

  void _associate(LanguageExtensionPoint definition, String mime) {
    final LanguageExtensionPoint(
      :id,
      :extensions,
      :filenames,
      :filenamePatterns,
      :firstLine,
    ) = definition;
    void add({
      String? extension,
      String? filename,
      String? filenamePattern,
      RegExp? firstLine,
    }) => associations.add(
      LanguageAssociation(
        id: id,
        mime: mime,
        extension: extension,
        filename: filename,
        filenamePattern: filenamePattern,
        firstLine: firstLine,
      ),
      onOverwrite: _warnsOnOverwrite
          ? (what) => consoleWarn(
              'Overwriting $what to now point to mime <<$mime>>',
              .current,
            )
          : null,
    );

    for (final extension in extensions ?? const <String>[]) {
      add(extension: extension);
    }
    for (final filename in filenames ?? const <String>[]) {
      add(filename: filename);
    }
    for (final filenamePattern in filenamePatterns ?? const <String>[]) {
      add(filenamePattern: filenamePattern);
    }
    if (firstLine != null && firstLine.isNotEmpty) {
      final source = firstLine.startsWith('^') ? firstLine : '^$firstLine';
      try {
        final regExp = RegExp(source);
        if (!regExpLeadsToEndlessLoop(regExp)) {
          add(firstLine: regExp);
        }
      } on FormatException catch (error, stackTrace) {
        consoleWarn(
          '[$id]: Invalid regular expression `$source`: $error',
          stackTrace,
        );
      }
    }
  }
}

/// A language, from all of its definitions.
class _Language() {
  String? name;
  LanguageIcon? icon;
  final List<String> aliases = [];
  final List<String> mimeTypes = [];
  final List<String> extensions = [];
  final List<String> filenames = [];
  final List<ResourceUri> configurationFiles = [];

  /// Adds what [definition] says. The result is its type of file.
  String merge(LanguageExtensionPoint definition) {
    final LanguageExtensionPoint(:id, :configuration) = definition;
    final types = definition.mimetypes ?? const [];
    final mime = switch (types) {
      [final first, ...] when first.isNotEmpty => first,
      _ => 'text/x-$id',
    };
    mimeTypes.addAll({...types.where((it) => it.isNotEmpty), mime});

    if (definition.extensions case final added?) {
      // The definition with a configuration appears to be the primary one.
      extensions.insertAll(
        configuration == null ? extensions.length : 0,
        added,
      );
    }
    filenames.addAll(definition.filenames ?? const []);
    aliases
      ..add(id)
      ..addAll((definition.aliases ?? const []).where((it) => it.isNotEmpty));
    switch (definition.aliases) {
      case null:
        name ??= id;
      case []:
        // This definition gives no name.
        break;
      case [final first, ...]:
        name = first.isEmpty ? id : first;
    }
    if (configuration != null) {
      configurationFiles.add(configuration);
    }
    icon ??= definition.icon;
    return mime;
  }
}
