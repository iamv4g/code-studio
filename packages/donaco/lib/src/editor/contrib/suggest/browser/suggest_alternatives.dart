import '../../../../base/common/lifecycle.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import 'suggest_list.dart';

/// The other items of the list from which one was taken. Tab puts the next one in its
/// place, until the cursor moves or the text changes.
class SuggestAlternatives(final CodeEditor _editor) implements IDisposable {
  ({SelectedSuggestion taken, void Function(SelectedSuggestion next) take})?
  _choice;
  final _listeners = DisposableStore();
  bool _isTaking = false;

  bool get isNotEmpty => _choice != null;

  @override
  void dispose() => clear();

  void clear() {
    _choice = null;
    _listeners.clear();
  }

  /// The user has [taken] an item, and [take] puts another one there.
  void offer(
    SelectedSuggestion taken,
    void Function(SelectedSuggestion next) take,
  ) {
    clear();
    if (_after(taken, 1) == null) return;
    _choice = (taken: taken, take: take);
    void onDidChange(Object _) {
      if (!_isTaking) clear();
    }

    _listeners
      ..add(_editor.onDidChangeCursor.listen(onDidChange))
      ..add(_editor.onDidChangeText.listen(onDidChange))
      // To take the item back would take back this change, and not the item.
      ..add(_editor.text.onDidChangeContent.listen(onDidChange));
  }

  /// Leaves out those that change the text somewhere else.
  static SelectedSuggestion? _after(SelectedSuggestion taken, int step) {
    final (item: _, :index, :list) = taken;
    final items = list.items;
    for (var i = 1; i < items.length; i++) {
      final next = (index + i * step) % items.length;
      if (items[next].completion.additionalTextEdits == null) {
        return (item: items[next], index: next, list: list);
      }
    }
    return null;
  }

  void takeNext() => _take(1);
  void takePrevious() => _take(-1);

  void _take(int step) {
    final choice = _choice;
    if (choice == null) return;
    final next = _after(choice.taken, step);
    if (next == null) return;
    _choice = (taken: next, take: choice.take);
    _isTaking = true;
    try {
      choice.take(next);
    } finally {
      _isTaking = false;
    }
  }
}
