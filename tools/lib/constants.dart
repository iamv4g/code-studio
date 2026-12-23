/// Keeps the prefix `k` on the constants of a file, and only there.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// `kMaxUint8` and `_kMaxUint8`, but not `key`.
final _prefixed = RegExp('^_?k[A-Z0-9]');

/// Finds constants of the file without the prefix `k` in [source], and
/// constants of a class that have it.
List<String> checkConstantNames(String source) {
  final visitor = _ConstantVisitor();
  parseString(content: source).unit.accept(visitor);
  return visitor.problems;
}

class _ConstantVisitor extends RecursiveAstVisitor<void> {
  final problems = <String>[];

  @override
  void visitTopLevelVariableDeclaration(TopLevelVariableDeclaration node) {
    if (!node.variables.isConst) return;
    for (final variable in node.variables.variables) {
      final name = variable.name.lexeme;
      if (!_prefixed.hasMatch(name)) {
        problems.add('the constant $name of the file needs the prefix k');
      }
    }
  }

  @override
  void visitFieldDeclaration(FieldDeclaration node) {
    if (!node.fields.isConst) return;
    for (final variable in node.fields.variables) {
      final name = variable.name.lexeme;
      if (_prefixed.hasMatch(name)) {
        problems.add('the constant $name of a class may not have the prefix k');
      }
    }
  }
}
