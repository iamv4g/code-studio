import 'package:meta/meta.dart';

import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../../common/text_model_events.dart';
import '../../common/view_model/view_model_impl.dart';
import 'text_anchor.dart';

/// Something that an editor shows above its text. The object itself is what an owner
/// keeps to change it or to take it away.
abstract class EditorWidget({
  /// Whether it can be larger than the editor and stand beside it, in the window.
  final bool overflowsEditor = false,

  /// What it is made from. The editor does not look at it, and does not dispose of
  /// it.
  final Object? content,
}) {
  EditorWidgets? _owner;

  /// Has to be called when it wants another place.
  @protected
  void hasMoved() => _owner?._hasChanged([this]);
}

/// The widgets of one kind in an editor. They stay when it shows another text.
abstract class EditorWidgets<T extends EditorWidget>() extends Disposable {
  final List<T> _widgets = [];
  bool _isDisposed = false;

  /// Widgets have come, gone or got another place, but not only with the text.
  Event<void> get onDidChange => _onDidChange.event;
  late final Emitter<void> _onDidChange = registerDisposable(Emitter());

  /// The text that the editor shows, or null while none is open.
  @protected
  ViewModel? viewModel;

  /// In the order in which they were added. A later one is above the others.
  Iterable<T> get all => _widgets;
  bool get isEmpty => _widgets.isEmpty;

  /// Whether [widget] is in this editor.
  bool contains(T widget) => widget._owner == this;

  /// Throws if [widget] is in an editor already. Does nothing if the editor has
  /// ended.
  void add(T widget) {
    if (widget._owner != null) {
      throw StateError('The widget is already in an editor.');
    }
    if (!_isDisposed) {
      _widgets.add(widget);
      widget._owner = this;
      _hasChanged([widget]);
    }
  }

  /// Does nothing if [widget] is not in this editor.
  void remove(T widget) {
    if (contains(widget)) {
      _widgets.remove(widget);
      widget._owner = null;
      _hasChanged(const []);
    }
  }

  void _hasChanged(List<EditorWidget> widgets) {
    update(widgets.cast());
    _onDidChange.fire(null);
  }

  /// Is called when a widget has come, gone or changed, and for all with another
  /// text. [widgets] are those that are new or not as before.
  @protected
  void update(Iterable<T> widgets);

  /// Has to be called by the editor when it shows another text or none.
  void attachTo(ViewModel? viewModel) {
    this.viewModel = viewModel;
    update(_widgets);
  }

  /// Lets go of the widgets, so that each can go into another editor.
  @override
  void dispose() {
    _isDisposed = true;
    for (final widget in _widgets) {
      widget._owner = null;
    }
    _widgets.clear();
    viewModel = null;
    super.dispose();
  }
}

/// Widgets that belong to places in the text and follow it.
abstract class WidgetsInText<T extends EditorWidget>()
    extends EditorWidgets<T> {
  final MutableDisposable<IDisposable> _listener = MutableDisposable();

  /// The places of [widget].
  @protected
  Iterable<TextAnchor> anchorsOf(T widget);

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  void attachTo(ViewModel? viewModel) {
    super.attachTo(viewModel);
    _listener.value = viewModel?.onDidFollowText.listen(followText);
  }

  /// Each place is then one that is in the text.
  @override
  void update(Iterable<T> widgets) {
    if (viewModel?.model case final text?) {
      for (final widget in widgets) {
        for (final anchor in anchorsOf(widget)) {
          anchor
            ..forgetEnd()
            ..validateIn(text);
        }
      }
    }
  }

  /// Is called after each change of the text.
  @protected
  void followText(ModelContentChangedEvent event) {
    if (event.isEolChange || isEmpty) {
      return;
    }
    if (event.isFlush) {
      update(all);
      return;
    }
    final text = viewModel!.model;
    final changes = TextAnchorChanges(event.changes, text);
    for (final widget in all) {
      for (final anchor in anchorsOf(widget)) {
        if (changes.move(anchor)) {
          anchor.validateIn(text);
        }
      }
    }
  }
}
