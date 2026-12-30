import 'dart:typed_data';

import 'grammar/grammar.dart';
import 'grammar_source.dart';
import 'packed_grammar.dart';
import 'raw_grammar.dart';
import 'rule.dart';

/// Loads grammars, each with all that it includes.
class GrammarRegistry({
  /// Reads the text of the grammar with a scope, or gives null if there is none. It
  /// is JSON, or a property list in XML.
  required final Future<String?> Function(String scopeName) _read,

  /// Reads what [packGrammar] gave for the grammar with a scope, or gives null if there
  /// is nothing. It is asked first, and only without a pack that can be used is the text
  /// read. The pack has to be made from the text that would be read now, and by the
  /// application itself: its programs run as they are. The bytes are used for as long
  /// as the grammar is, so that nobody may change them.
  final Future<Uint8List?> Function(String scopeName)? _readPacked,

  /// Is told of a pack that cannot be used, because it is not whole or from another
  /// version, or because the reading had an error. All goes on with the text.
  final void Function(String scopeName, Object error)? _onUnusablePack,

  /// The scopes of the grammars whose rules are added to those of one.
  final List<String> Function(String scopeName)? _injectionsOf,

  /// Is told of an included grammar that is not valid, when it is read or when a line
  /// comes to it. All goes on without its rules.
  final void Function(FormatException error)? _onInvalid,
}) {
  final Map<String, Future<IGrammarSource?>> _sources = {};
  final Map<String, Future<Grammar?>> _grammars = {};
  final ExpressionCache _expressions = ExpressionCache();

  /// The grammar with the scope [scopeName], or null if there is none. It is the
  /// same one each time.
  ///
  /// Throws a [FormatException] when what was read for it is no grammar. It can be asked
  /// for again after that, as after an error of the reading.
  Future<Grammar?> load(String scopeName) => _once(_grammars, scopeName, _load);

  Future<Grammar?> _load(String scopeName) async {
    final file = await _source(scopeName);
    if (file == null) return null;
    final injected = _injectionsOf?.call(scopeName) ?? const [];
    final sources = {scopeName: file};
    var next = {...injected, ...file.included};
    while (next.isNotEmpty) {
      final names = next.where((name) => !sources.containsKey(name)).toList();
      final found = await Future.wait(names.map(_includedSource));
      next = {};
      for (final (index, source) in found.indexed) {
        if (source == null) continue;
        sources[names[index]] = source;
        next.addAll(source.included);
      }
    }
    final RawGrammar grammar;
    try {
      grammar = file.grammar;
    } on FormatException {
      final _ = _sources.remove(scopeName);
      rethrow;
    }
    return Grammar(
      grammar,
      _Repository(sources, injected, _leaveOut),
      _expressions,
    );
  }

  /// An included grammar is not valid. The next one that includes it reads it again.
  void _leaveOut(String scopeName, FormatException error) {
    final _ = _sources.remove(scopeName);
    _onInvalid?.call(error);
  }

  Future<IGrammarSource?> _includedSource(String scopeName) async {
    try {
      return await _source(scopeName);
    } on FormatException catch (error) {
      _leaveOut(scopeName, error);
      return null;
    }
  }

  Future<IGrammarSource?> _source(String scopeName) =>
      _once(_sources, scopeName, (scopeName) async {
        if (await _packed(scopeName) case final packed?) return packed;
        final text = await _read(scopeName);
        return text == null ? null : GrammarText(text, scopeName: scopeName);
      });

  /// Null if there is no pack that can be used.
  Future<IGrammarSource?> _packed(String scopeName) async {
    try {
      final bytes = await _readPacked?.call(scopeName);
      return bytes == null ? null : PackedGrammar(bytes, _expressions);
    } on Object catch (error) {
      _onUnusablePack?.call(scopeName, error);
      return null;
    }
  }

  /// What [make] gives for [name], which is asked again only after an error.
  static Future<T> _once<T>(
    Map<String, Future<T>> known,
    String name,
    Future<T> Function(String name) make,
  ) => known[name] ??= () async {
    try {
      return await make(name);
    } on Object {
      final _ = known.remove(name);
      rethrow;
    }
  }();
}

/// The grammars that one of them can reach.
class _Repository(
  final Map<String, IGrammarSource> _sources,
  final List<String> _injected,
  final void Function(String scopeName, FormatException error) _leaveOut,
) implements IGrammarRepository {
  @override
  bool has(String scopeName) => _sources.containsKey(scopeName);

  @override
  RawGrammar? lookup(String scopeName) {
    try {
      return _sources[scopeName]?.grammar;
    } on FormatException catch (error) {
      _sources.remove(scopeName);
      _leaveOut(scopeName, error);
      return null;
    }
  }

  /// Only the one of the file is asked for.
  @override
  List<String> injections(String scopeName) => _injected;
}
