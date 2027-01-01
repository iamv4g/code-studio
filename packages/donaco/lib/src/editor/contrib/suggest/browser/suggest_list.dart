import 'dart:async';
import 'dart:math' as math;

import '../../../../base/common/cancellation.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../nls.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import 'completion_model.dart';
import 'suggest_item.dart';
import 'suggest_memory.dart';

const _kNls = Nls('vs/editor/contrib/suggest/browser/suggestWidget');

/// An item of a list, and where it is there.
typedef SelectedSuggestion = ({
  SuggestItem item,
  int index,
  CompletionModel list,
});

/// What a view shows of the suggestions.
enum SuggestListState {
  hidden,

  /// The user has asked, and waits for the providers.
  loading,

  /// The user has asked, and there is nothing.
  empty,
  open,

  /// Nothing fits what was typed last, and the items are those from before.
  frozen,

  /// As [open], and the keys go to the details of the item with the focus.
  details,
}

/// Where the user wants to go in the details of an item.
enum SuggestDetailsMove { pageUp, pageDown, top, bottom }

/// The suggestions as the user sees them: which items there are, which one has the focus
/// and which of them are in view.
///
/// It knows nothing of pixels. A view draws [items] from [scrollTop] on, tells with
/// [visibleCount] how many have room, and looks again after [onDidChange].
class SuggestList(final CodeEditor _editor, final SuggestMemory _memory)
    extends Disposable {
  CompletionModel? _list;
  Timer? _loading;

  /// Of the question for more about the item with the focus.
  CancellationTokenSource? _details;

  late final _onDidChange = registerDisposable(Emitter<void>());

  /// Something is to be drawn in another way.
  Event<void> get onDidChange => _onDidChange.event;

  late final _onDidFocus = registerDisposable(Emitter<SelectedSuggestion>());
  Event<SelectedSuggestion> get onDidFocus => _onDidFocus.event;

  late final _onDidSelect = registerDisposable(Emitter<SelectedSuggestion>());

  /// The user has taken an item with the mouse.
  Event<SelectedSuggestion> get onDidSelect => _onDidSelect.event;

  late final _onDidMoveInDetails = registerDisposable(
    Emitter<SuggestDetailsMove>(),
  );
  Event<SuggestDetailsMove> get onDidMoveInDetails => _onDidMoveInDetails.event;

  SuggestListState get state => _state;
  SuggestListState _state = .hidden;

  bool get isVisible => _state != .hidden;

  /// What to say instead of showing items, null if there are some.
  String? get message => switch (_state) {
    .loading => _kNls.localize('suggestWidget.loading', 'Loading...'),
    .empty => _kNls.localize('suggestWidget.noSuggestions', 'No suggestions.'),
    _ => null,
  };

  /// Where the list belongs in the text.
  Position get position => _position;
  Position _position = const Position(1, 1);

  /// What is shown. Nobody can change it, and there is another one after a letter.
  List<SuggestItem> get items => _items;
  List<SuggestItem> _items = const [];

  /// The length of the longest label, for the width.
  int get longestLabel => _list?.longestLabel ?? 0;

  /// Null if no item has the focus, so that Enter begins a line.
  int? get focusedIndex => _focusedIndex;
  int? _focusedIndex;

  /// The item that Enter takes.
  SelectedSuggestion? get focused => switch ((_list, _focusedIndex)) {
    (final list?, final index?) => (
      item: _items[index],
      index: index,
      list: list,
    ),
    _ => null,
  };

  @override
  void dispose() {
    super.dispose();
    _loading?.cancel();
    _details?.cancel();
    _details = null;
  }

  // region What the controller says

  /// Somebody has asked. If that was the user, they are told after [delay] that the
  /// providers work.
  void showTriggered({required bool isAuto, required Duration delay}) {
    if (isVisible) return;
    _position = _editor.position;
    _loading?.cancel();
    _loading = isAuto
        ? null
        : Timer(delay, () {
            _loading = null;
            _setState(.loading);
            _onDidChange.fire(null);
          });
  }

  /// Shows the items of [list], with the focus on the one at [index].
  void show(
    CompletionModel list, {
    required int index,
    required bool isAuto,
    bool isFrozen = false,
    bool hasFocus = true,
  }) {
    _loading?.cancel();
    _loading = null;
    _position = _editor.position;
    if (isFrozen && isVisible && _state != .empty) {
      _stopResolving();
      _list = list;
      _setState(.frozen);
      _onDidChange.fire(null);
      return;
    }

    _forget();
    final items = list.items;
    if (items.isEmpty) {
      _setState(isAuto ? .hidden : .empty);
      _onDidChange.fire(null);
      return;
    }
    _list = list;
    _items = items;
    _setState(isFrozen ? .frozen : .open);
    // A part of the one before shows that there are more.
    scrollTop = index == 0 ? 0 : index - 0.33;
    if (hasFocus) {
      _focus(index);
    } else {
      _onDidChange.fire(null);
    }
  }

  void hide() {
    _loading?.cancel();
    _loading = null;
    if (!isVisible) return;
    _forget();
    _setState(.hidden);
    _onDidChange.fire(null);
  }

  void _forget() {
    _stopResolving();
    _list = null;
    _items = const [];
    _focusedIndex = null;
    _scrollTop = 0;
  }

  void _setState(SuggestListState state) {
    if (state == _state) return;
    final before = _state;
    _state = state;
    if (state == .hidden) _isExplaining = false;
    if (message case final message?) _editor.announce(message);
    // Not when it closes: the user can have gone elsewhere.
    if (before == .details && state != .hidden) _editor.focus();
  }

  // endregion

  // region Which items are in view

  /// How many items have room. The view sets it, also to a part of one more.
  double get visibleCount => _visibleCount;
  double _visibleCount = 12;
  set visibleCount(double value) {
    _visibleCount = math.max(1, value);
    scrollTop = _scrollTop;
  }

  /// How many items are above the first line of the view.
  double get scrollTop => _scrollTop;
  double _scrollTop = 0;
  set scrollTop(double value) =>
      _scrollTop = value.clamp(0, math.max(0, _items.length - _visibleCount));

  void _reveal(int index) {
    if (index < _scrollTop) {
      scrollTop = index.toDouble();
    } else if (index + 1 > _scrollTop + _visibleCount) {
      scrollTop = index + 1 - _visibleCount;
    }
  }

  /// The first one of which all is to be seen, up to a part of a pixel.
  int get _firstOfPage =>
      (_scrollTop - 0.05).ceil().clamp(0, _items.length - 1);
  int get _lastOfPage =>
      ((_scrollTop + _visibleCount).floor() - 1).clamp(0, _items.length - 1);

  // endregion

  // region Where the user goes

  void _focus(int index) {
    final item = _items[index];
    final isSame = index == _focusedIndex;
    _focusedIndex = index;
    if (_state == .details) _setState(.open);
    if (!isSame) {
      _reveal(index);
      _stopResolving();
      unawaited(_resolve(item));
    }
    if (focused case final focused?) _onDidFocus.fire(focused);
    _onDidChange.fire(null);
  }

  /// After the last one comes the first one.
  void focusNext() => _move((index, count) => (index + 1) % count);
  void focusPrevious() => _move((index, count) => (index + count - 1) % count);

  void _move(int Function(int index, int count) next) {
    if (_items.isEmpty) return;
    final index = _focusedIndex;
    _focus(index == null ? 0 : next(index, _items.length));
  }

  void focusFirst() => _jump(.top, () => 0);
  void focusLast() => _jump(.bottom, () => _items.length - 1);

  void focusNextPage() => _jump(.pageDown, () {
    final focus = _focusedIndex;
    if (focus != null && _lastOfPage <= focus) scrollTop += _visibleCount;
    return _lastOfPage;
  });

  void focusPreviousPage() => _jump(.pageUp, () {
    final focus = _focusedIndex;
    if (focus != null && _firstOfPage >= focus) scrollTop -= _visibleCount;
    return _firstOfPage;
  });

  void _jump(SuggestDetailsMove move, int Function() target) {
    if (_state == .details) return _onDidMoveInDetails.fire(move);
    if (_items.isNotEmpty) _focus(target());
  }

  /// Takes the item at [index], as with a click.
  void select(int index) {
    final list = _list;
    if (list == null) return;
    _onDidSelect.fire((item: _items[index], index: index, list: list));
    _editor.focus();
  }

  // endregion

  // region More about the item with the focus

  /// Whether the providers need longer to say more about the item with the focus.
  bool get areDetailsLoading => _areDetailsLoading;
  bool _areDetailsLoading = false;

  /// Whether the details have all that is known about an item, also how well it fits.
  bool get isExplaining => _isExplaining;
  bool _isExplaining = false;

  /// The item about which more is shown, null if that is off or if there is no more.
  SuggestItem? get detailsItem {
    final item = focused?.item;
    return item != null && areDetailsVisible && (_hasMore(item) || isExplaining)
        ? item
        : null;
  }

  /// Whether the user wants to see more about each item.
  bool get areDetailsVisible => _memory.areDetailsVisible;

  static bool _hasMore(SuggestItem item) {
    final detail = item.completion.detail ?? '';
    return item.completion.documentation != null ||
        detail.isNotEmpty && detail != item.completion.label;
  }

  Future<void> _resolve(SuggestItem item) async {
    if (item.isResolved) return;
    final source = _details = CancellationTokenSource();
    final loading = Timer(const Duration(milliseconds: 250), () {
      _areDetailsLoading = true;
      _onDidChange.fire(null);
    });
    final listener = source.token.onCancellationRequested.listen((_) {
      loading.cancel();
      _areDetailsLoading = false;
    });
    await item.resolve(source.token);
    listener.dispose();
    loading.cancel();
    if (!identical(source, _details)) return;
    _details = null;
    _areDetailsLoading = false;
    _onDidChange.fire(null);
  }

  void _stopResolving() {
    final details = _details;
    _details = null;
    details?.cancel();
  }

  void toggleDetails() {
    if (areDetailsVisible) {
      if (_state == .details) _setState(.open);
      _memory.areDetailsVisible = false;
    } else if (focused case (:final item, index: _, list: _)
        when _hasMore(item) || _isExplaining) {
      _memory.areDetailsVisible = true;
    } else {
      return;
    }
    _onDidChange.fire(null);
  }

  /// Gives the keys to the details, or back to the text.
  void toggleDetailsFocus() {
    if (_state == .open) {
      if (!areDetailsVisible) toggleDetails();
      if (detailsItem == null) return;
      _setState(.details);
    } else if (_state == .details) {
      _setState(.open);
    } else {
      return;
    }
    _onDidChange.fire(null);
  }

  void toggleExplaining() {
    if (focused == null) return;
    _isExplaining = !_isExplaining;
    if (areDetailsVisible) {
      _onDidChange.fire(null);
    } else {
      toggleDetails();
    }
  }

  /// What a screen reader says for [item].
  String describe(SuggestItem item) {
    final completion = item.completion;
    final kind = completion.kind.label;
    final label = switch ((
      completion.labelDetail ?? '',
      completion.labelDescription ?? '',
    )) {
      ('', '') => _kNls.localize('label', '{0}, {1}', [completion.label, kind]),
      (final detail, '') => _kNls.localize('label.detail', '{0} {1}, {2}', [
        completion.label,
        detail,
        kind,
      ]),
      ('', final description) => _kNls.localize('label.desc', '{0}, {1}, {2}', [
        completion.label,
        description,
        kind,
      ]),
      (final detail, final description) => _kNls.localize(
        'label.full',
        '{0} {1}, {2}, {3}',
        [completion.label, detail, description, kind],
      ),
    };
    if (!item.isResolved || !areDetailsVisible) return label;
    return _kNls.localize(
      'ariaCurrenttSuggestionReadDetails',
      '{0}, docs: {1}',
      [
        label,
        '${completion.detail ?? ''}${completion.documentation?.value ?? ''}',
      ],
    );
  }

  // endregion
}
