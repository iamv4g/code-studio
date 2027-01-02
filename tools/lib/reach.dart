/// Knows which scenarios call which function of the port, so that a fault is
/// tried only with those that can notice it.
///
/// The program is the same until it calls the function with the fault for the
/// first time. A scenario that never calls it without the fault never does so
/// with it, and so has the same results.
///
/// That holds only when the calls were found without what other scenarios left
/// behind: `parity/bin/called.dart` gives each one an isolate of its own.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Where the body of a function is in the file without marks.
typedef MarkedBody = ({String file, int start, int end});

/// Gives each function a number, and code that marks it when it is called.
class FunctionMarker {
  /// By the number of the function.
  final List<MarkedBody> bodies = [];

  /// Returns the [source] of [file] with a mark at the start of each body.
  ///
  /// It has none for what is no body: a constant, the value of a field, the
  /// default value of a parameter, the list of initializers of a constructor.
  String mark(String file, String source) {
    final result = parseString(content: source);
    final visitor = _BodyVisitor(file, bodies);
    result.unit.accept(visitor);
    if (visitor.edits.isEmpty) return source;
    final directives = result.unit.directives;
    final start =
        directives
            .where((it) => it is ImportDirective || it is ExportDirective)
            .firstOrNull
            ?.offset ??
        directives.whereType<LibraryDirective>().firstOrNull?.end ??
        0;
    visitor.edits.add((
      offset: start,
      length: 0,
      text: "\nimport '$_marks' as \$marks;\n",
    ));
    var marked = source;
    for (final (:offset, :length, :text)
        in visitor.edits..sort((a, b) => b.offset.compareTo(a.offset))) {
      marked = marked.replaceRange(offset, offset + length, text);
    }
    return marked;
  }

  static const _marks = 'package:code_studio_parity/marks.dart';
}

class _BodyVisitor(final String _file, final List<MarkedBody> _bodies)
    extends RecursiveAstVisitor<void> {
  final edits = <({int offset, int length, String text})>[];

  /// Not further down: what is inside of a body belongs to it.
  @override
  void visitMethodDeclaration(MethodDeclaration node) =>
      _mark(node.body, hasResult: !node.isSetter && !_isVoid(node.returnType));

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) =>
      _mark(node.body, hasResult: node.factoryKeyword != null);

  @override
  void visitPrimaryConstructorBody(PrimaryConstructorBody node) =>
      _mark(node.body, hasResult: false);

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) => _mark(
    node.functionExpression.body,
    hasResult: !node.isSetter && !_isVoid(node.returnType),
  );

  static bool _isVoid(TypeAnnotation? type) => type?.toSource() == 'void';

  void _mark(FunctionBody body, {required bool hasResult}) {
    final mark = '\$marks.marks[${_bodies.length}] = 1;';
    switch (body) {
      case BlockFunctionBody(:final block):
        edits.add((offset: block.leftBracket.end, length: 0, text: ' $mark'));
      case ExpressionFunctionBody(
        :final functionDefinition,
        :final expression,
        :final semicolon,
      ):
        final isReturned = hasResult && expression is! ThrowExpression;
        edits
          ..add((
            offset: functionDefinition.offset,
            length: functionDefinition.length,
            text: '{ $mark ${isReturned ? 'return ' : ''}(',
          ))
          ..add((offset: expression.end, length: 0, text: ')'))
          ..add((
            offset: body.end,
            length: 0,
            text: semicolon == null ? '; }' : ' }',
          ));
      default:
        return;
    }
    _bodies.add((file: _file, start: body.offset, end: body.end));
  }
}

/// Which scenarios call which of the functions that a [FunctionMarker] marked.
class Reach {
  /// Reads what `parity/bin/called.dart` has [printed] for [bodies].
  Reach(this.bodies, this.printed)
    : _called = {
        for (final line in printed.split('\n'))
          if (line.split('\t') case [final name, final numbers])
            name: {
              for (final number in numbers.split(' '))
                if (number.isNotEmpty) int.parse(number),
            },
      };

  final List<MarkedBody> bodies;
  final String printed;
  final Map<String, Set<int>> _called;

  /// The scenarios that can notice a fault at [offset] of [file], or null if that
  /// can be any: it is not in the body of a function.
  Set<String>? scenariosFor(String file, int offset) {
    final number = bodies.indexWhere(
      (body) => body.file == file && body.start <= offset && offset < body.end,
    );
    if (number == -1) return null;
    return {
      for (final MapEntry(key: name, value: numbers) in _called.entries)
        if (numbers.contains(number)) name,
    };
  }
}
