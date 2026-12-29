import 'dart:convert';

import 'grammar/grammar.dart';
import 'grammar/grammar_dependencies.dart';
import 'plist.dart';
import 'raw_grammar.dart';
import 'rule.dart';

/// Loads grammars, each with all that it includes.
class GrammarRegistry({
  /// Reads the text of the grammar with a scope, or gives null if there is none. It
  /// is JSON, or a property list in XML.
  required final Future<String?> Function(String scopeName) _read,

  /// The scopes of the grammars whose rules are added to those of one.
  final List<String> Function(String scopeName)? _injectionsOf,

  /// Is told of an included grammar that is not valid, when it is read or when a line
  /// comes to it. All goes on without its rules.
  final void Function(FormatException error)? _onInvalid,
}) {
  final Map<String, Future<_Source?>> _sources = {};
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

  Future<_Source?> _includedSource(String scopeName) async {
    try {
      return await _source(scopeName);
    } on FormatException catch (error) {
      _leaveOut(scopeName, error);
      return null;
    }
  }

  Future<_Source?> _source(String scopeName) =>
      _once(_sources, scopeName, (scopeName) async {
        final text = await _read(scopeName);
        return text == null ? null : _Source(scopeName, text);
      });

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

/// What was read for a grammar. It becomes a grammar when a line reaches it, which
/// for most of those that a grammar includes never happens.
class _Source(final String _scopeName, String text) {
  /// Without the mark for the order of bytes that a file can begin with.
  String? _text = text.startsWith('\ufeff') ? text.substring(1) : text;
  final _Form _form = .of(text, _scopeName);

  /// The scopes of all grammars that it can include. This does not read the whole
  /// form, which would take several times as long.
  late final Set<String> included = {
    for (final include in _form.includesOf(_text!))
      if (IncludeReference.parse(include)
          case TopLevelReference(:final scopeName) ||
              TopLevelRepositoryReference(:final scopeName))
        scopeName,
  };

  /// Throws a [FormatException] if it is not valid.
  late final RawGrammar grammar = () {
    final Object? result;
    try {
      result = _form.decode(_text!);
    } on FormatException catch (error) {
      throw FormatException(
        'The grammar $_scopeName is not valid: ${error.message}',
        error.source,
        error.offset,
      );
    }
    if (result is! Map<String, Object?>) {
      throw FormatException('The grammar $_scopeName is not one');
    }
    _text = null;
    return RawGrammar(result);
  }();
}

/// How a grammar is written.
class _Form(final Object? Function(String text) decode, final RegExp _include) {
  static final _json = _Form(
    jsonDecode,
    RegExp(r'"include"\s*:\s*("(?:[^"\\]|\\.)*")'),
  );

  static final _propertyList = _Form(
    readPropertyList,
    RegExp(
      r'<\s*key\s*>include</[^>]*>(?:\s|<!--.*?-->)*'
      r'(<\s*string\s*>(?:[^<]|<(?!/))*</[^>]*>)',
      dotAll: true,
    ),
  );

  /// Upstream goes by the ending of the file, which is not known here.
  static _Form of(String text, String scopeName) {
    final start = _start.firstMatch(text)?[1];
    return switch (start) {
      '{' => _json,
      '<' => _propertyList,
      _ => throw FormatException(
        'The grammar $scopeName is neither JSON nor a property list',
      ),
    };
  }

  static final _start = RegExp(r'^\ufeff?\s*([{<])');

  /// What stands behind each `include`. One that is not valid is left out: it is in a
  /// comment, or the whole text is not valid.
  Iterable<String> includesOf(String text) sync* {
    for (final match in _include.allMatches(text)) {
      final String include;
      try {
        include = decode(match[1]!)! as String;
      } on FormatException {
        continue;
      }
      yield include;
    }
  }
}

/// The grammars that one of them can reach.
class _Repository(
  final Map<String, _Source> _sources,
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
