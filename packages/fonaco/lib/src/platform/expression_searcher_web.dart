import 'package:donaco/donaco.dart';

/// Null in a browser, where nothing can run beside the editor without a script of the
/// application. A search holds it up there as long as it takes, as in VS Code.
IExpressionSearcher? get expressionSearcherInBackground => null;
