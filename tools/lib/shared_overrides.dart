/// Finds calls that the Dart VM can send to the wrong class, see
/// `port/notes/vm.md`: those on `this` with an argument for which subclasses
/// have a type of their own, in place of a type parameter of the base.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// A call on `this` that passes [parameter] to [target], where [override] has
/// another type for it. [classes] have this override and can be `this`.
typedef SharedOverride = ({
  String place,
  String target,
  String override,
  String parameter,
  Set<String> classes,
});

/// The classes with an override, each with the names of all that it is.
typedef _Classes = Map<String, Set<String>>;

/// For each method that can be called: the overrides that several classes share
/// and that have another type for a parameter.
typedef _Overrides = Map<String, Map<(String, String), _Classes>>;

/// Overrides that do no harm, with the reason.
const _harmless = {
  'dart:collection#_UnmodifiableMapMixin.[]=':
      'It only throws, the same for every class.',
};

/// Looks through the Dart files in [directories], and through the libraries
/// outside of them that their classes inherit from.
Future<List<SharedOverride>> findSharedOverrides(
  List<String> directories,
) async {
  final paths = [for (final path in directories) Directory(path).absolute.path];
  final collection = AnalysisContextCollection(includedPaths: paths);
  final libraries = <Uri, LibraryElement>{};
  for (final AnalysisContext(:contextRoot, :currentSession)
      in collection.contexts) {
    for (final path in contextRoot.analyzedFiles()) {
      if (!path.endsWith('.dart')) continue;
      final uri = currentSession.uriConverter.pathToUri(path);
      // The parts of a library come with it.
      if (await currentSession.getLibraryByUri('$uri')
          case LibraryElementResult(:final element)) {
        libraries[element.uri] = element;
      }
    }
  }
  final classes = [for (final library in libraries.values) ...library.classes];
  final enums = [for (final library in libraries.values) ...library.enums];
  final overrides = _overridesOf([
    for (final element in classes)
      if (!element.isAbstract) element,
    ...enums,
  ]);
  for (final element in [...classes, ...enums]) {
    for (final InterfaceType(element: InterfaceElement(:library))
        in element.allSupertypes) {
      libraries[library.uri] ??= library;
    }
  }

  // To resolve what is in the methods takes much of the time. The calls can only
  // be where one of the classes is, or something that it inherits from.
  final concerned = {
    for (final found in overrides.values)
      for (final classes in found.values)
        for (final names in classes.values)
          for (final name in names) Uri.parse(name.split('#').first),
  };
  final found = <SharedOverride>[];
  for (final library in libraries.values) {
    if (!concerned.contains(library.uri)) continue;
    final result = await library.session.getResolvedLibraryByElement(library);
    if (result is! ResolvedLibraryResult) continue;
    for (final unit in result.units) {
      unit.unit.accept(
        _CallsOnThis((offset, receiver, target, passed) {
          for (final MapEntry(key: (override, parameter), value: classes)
              in (overrides[_nameOf(target)] ?? const {}).entries) {
            if (!passed.contains(parameter)) continue;
            final line = unit.lineInfo.getLocation(offset).lineNumber;
            final sharing = {
              for (final MapEntry(key: name, value: all) in classes.entries)
                if (all.contains(_nameOfClass(receiver))) name,
            };
            if (sharing.length < 2) continue;
            found.add((
              place: '${library.uri}:$line',
              target: _nameOf(target),
              override: override,
              parameter: parameter,
              classes: sharing,
            ));
          }
        }),
      );
    }
  }
  return found;
}

String _nameOfClass(InstanceElement element) =>
    '${element.library.uri}#${element.name}';

String _nameOf(MethodElement method) =>
    '${_nameOfClass(method.enclosingElement! as InstanceElement)}'
    '.${method.name}';

_Overrides _overridesOf(List<InterfaceElement> classes) {
  final _Overrides result = {};
  for (final element in classes) {
    final all = [
      element,
      for (final type in element.allSupertypes) type.element,
    ];
    final methods = <String, List<MethodElement>>{};
    for (final owner in all) {
      for (final method in owner.methods) {
        if (!method.isStatic) (methods[method.name!] ??= []).add(method);
      }
    }
    late final names = {for (final owner in all) _nameOfClass(owner)};
    for (final MapEntry(key: name, value: declared) in methods.entries) {
      if (declared.length < 2) continue;
      final own =
          (element.getMethod(name) ??
                  element.lookUpConcreteMethod(name, element.library))
              ?.baseElement;
      // A fake of a test can leave it to `noSuchMethod`.
      if (own == null) continue;
      for (final (i, parameter) in own.formalParameters.indexed) {
        final isChecked = declared.any((method) {
          final same = _parameterAt(method, parameter, i);
          return same != null && _dependsOnClass(same.type);
        });
        if (!isChecked) continue;
        for (final target in declared) {
          final other = _parameterAt(target, parameter, i);
          if (target == own || other == null || other.type == parameter.type) {
            continue;
          }
          final key = (_nameOf(own), other.isNamed ? other.name! : '$i');
          ((result[_nameOf(target)] ??= {})[key] ??= {})[_nameOfClass(
                element,
              )] =
              names;
        }
      }
    }
  }
  return {
    for (final MapEntry(key: target, value: found) in result.entries)
      if ({
            for (final MapEntry(:key, value: classes) in found.entries)
              if (classes.length > 1 && !_harmless.containsKey(key.$1))
                key: classes,
          }
          case final shared when shared.isNotEmpty)
        target: shared,
  };
}

FormalParameterElement? _parameterAt(
  MethodElement method,
  FormalParameterElement parameter,
  int index,
) => parameter.isNamed
    ? method.formalParameters
          .where((other) => other.isNamed && other.name == parameter.name)
          .firstOrNull
    : method.formalParameters
          .where((other) => other.isPositional)
          .elementAtOrNull(index);

/// Whether a caller that knows the class only by a supertype can pass a wrong
/// object: a type parameter of the class is there, other than as what a
/// function takes.
bool _dependsOnClass(DartType type, {bool isTaken = false}) => switch (type) {
  TypeParameterType(:final element) =>
    !isTaken && element.enclosingElement is InterfaceElement,
  FunctionType(:final returnType, :final formalParameters) =>
    _dependsOnClass(returnType, isTaken: isTaken) ||
        formalParameters.any(
          (parameter) => _dependsOnClass(parameter.type, isTaken: !isTaken),
        ),
  InterfaceType(:final typeArguments) => typeArguments.any(
    (argument) => _dependsOnClass(argument, isTaken: isTaken),
  ),
  RecordType(:final positionalFields, :final namedFields) =>
    positionalFields.any(
          (field) => _dependsOnClass(field.type, isTaken: isTaken),
        ) ||
        namedFields.any(
          (field) => _dependsOnClass(field.type, isTaken: isTaken),
        ),
  _ => false,
};

/// Reports each call of a method or an operator on `this`, with the class that
/// it is in and the parameters that it passes.
class _CallsOnThis(
  final void Function(
    int offset,
    InterfaceElement receiver,
    MethodElement target,
    Set<String> passed,
  )
  _report,
) extends RecursiveAstVisitor<void> {
  void _add(AstNode node, Element? element, Set<String> passed) {
    if (element?.baseElement case final MethodElement method
        when !method.isStatic && method.enclosingElement is InterfaceElement) {
      // In an extension `this` is an argument like any other.
      final receiver = node
          .thisOrAncestorOfType<CompilationUnitMember>()
          ?.declaredFragment
          ?.element;
      if (receiver is InterfaceElement) {
        _report(node.offset, receiver, method, passed);
      }
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.realTarget case null || ThisExpression()) {
      var index = 0;
      _add(node.methodName, node.methodName.element, {
        for (final argument in node.argumentList.arguments)
          if (argument is NamedArgument) argument.name.lexeme else '${index++}',
      });
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    if (node.leftOperand is ThisExpression) _add(node, node.element, {'0'});
    super.visitBinaryExpression(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    if (node.realTarget is ThisExpression) {
      _add(node, node.element, {'0'});
      if (node.parent case final AssignmentExpression parent) {
        _add(node, parent.writeElement, {'0', '1'});
      }
    }
    super.visitIndexExpression(node);
  }
}
