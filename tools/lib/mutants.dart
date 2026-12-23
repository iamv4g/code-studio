/// Creates small faults in Dart source, to test whether the tests notice.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';

/// One fault.
class Mutant {
  Mutant({
    required this.offset,
    required this.length,
    required this.replacement,
    required this.id,
    required this.line,
  });

  final int offset;
  final int length;
  final String replacement;

  /// Identifies the fault without line numbers, so that it survives edits
  /// elsewhere in the file.
  final String id;
  final int line;

  String apply(String source) =>
      source.replaceRange(offset, offset + length, replacement);
}

const _operators = {
  '<': '<=',
  '<=': '<',
  '>': '>=',
  '>=': '>',
  '==': '!=',
  '!=': '==',
  '&&': '||',
  '||': '&&',
  '+': '-',
  '-': '+',
  '*': '~/',
  '~/': '*',
  '%': '~/',
  '&': '|',
  '|': '&',
  '<<': '>>',
  '>>': '<<',
  '>>>': '<<',
};

/// Calls that only matter for large values, which tests easily forget.
const _wraps = {'toSigned', 'toUnsigned'};

const _calls = {'min': 'max', 'max': 'min'};

/// Returns the faults that can be made in [source], in source order.
List<Mutant> createMutants(String source) {
  final result = parseString(content: source);
  final visitor = _MutantVisitor(source, result.lineInfo);
  result.unit.accept(visitor);
  final seen = <String, int>{};
  return [
    for (final (offset, length, replacement, id, line)
        in visitor.found..sort((a, b) => a.$1.compareTo(b.$1)))
      Mutant(
        offset: offset,
        length: length,
        replacement: replacement,
        id: '$id #${seen.update(id, (n) => n + 1, ifAbsent: () => 1)}',
        line: line,
      ),
  ];
}

class _MutantVisitor extends RecursiveAstVisitor<void> {
  _MutantVisitor(this._source, this._lineInfo);

  final String _source;
  final LineInfo _lineInfo;
  final found = <(int, int, String, String, int)>[];

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final operator = node.operator;
    if (_operators[operator.lexeme] case final replacement?) {
      _add(node, operator.offset, operator.length, replacement);
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitBooleanLiteral(BooleanLiteral node) {
    _add(node, node.offset, node.length, '${!node.value}');
  }

  @override
  void visitIntegerLiteral(IntegerLiteral node) {
    if (node.value case final value?) {
      _add(node, node.offset, node.length, '${value + 1}');
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName;
    if (_calls[name.name] case final replacement?) {
      _add(node, name.offset, name.length, replacement);
    }
    final target = node.target;
    if (target != null && _wraps.contains(name.name)) {
      _add(node, target.end, node.end - target.end, '');
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    if (node.operator.lexeme == '!') {
      _add(node, node.operator.offset, 1, '');
    }
    super.visitPrefixExpression(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    if (node.caseClause == null) _negate(node.expression);
    super.visitIfStatement(node);
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    _negate(node.condition);
    super.visitConditionalExpression(node);
  }

  void _negate(Expression condition) {
    final text = _source.substring(condition.offset, condition.end);
    _add(condition, condition.offset, condition.length, '!($text)');
  }

  void _add(AstNode node, int offset, int length, String replacement) {
    final before = _source.substring(node.offset, node.end);
    final start = offset - node.offset;
    final after = before.replaceRange(start, start + length, replacement);
    String oneLine(String text) => text.replaceAll(RegExp(r'\s+'), ' ');
    found.add((
      offset,
      length,
      replacement,
      '${_memberOf(node)}: ${oneLine(before)} => ${oneLine(after)}',
      _lineInfo.getLocation(offset).lineNumber,
    ));
  }

  String _memberOf(AstNode node) {
    for (AstNode? at = node; at != null; at = at.parent) {
      switch (at) {
        case MethodDeclaration(:final name):
          return name.lexeme;
        case ConstructorDeclaration(:final name):
          return name == null ? 'constructor' : 'constructor.${name.lexeme}';
        case FunctionDeclaration(:final name, parent: CompilationUnit()):
          return name.lexeme;
        case VariableDeclaration(
          :final name,
          parent: VariableDeclarationList(
            parent: FieldDeclaration() || TopLevelVariableDeclaration(),
          ),
        ):
          return name.lexeme;
      }
    }
    return '?';
  }
}

/// Selects a share of the faults, so that several machines can try them.
///
/// `2/4` is the second quarter of the list. The parts `1/4` to `4/4` have each
/// fault once, and their sizes differ by one at most.
class Part {
  Part(this.number, this.count) {
    if (number < 1 || number > count) {
      throw ArgumentError('There is no part $number of $count');
    }
  }

  factory Part.parse(String text) {
    final [number, count] = text.split('/');
    return Part(int.parse(number), int.parse(count));
  }

  final int number;
  final int count;

  List<T> of<T>(List<T> all) => all.sublist(
    all.length * (number - 1) ~/ count,
    all.length * number ~/ count,
  );
}
