import 'dart:async';
import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart' show findKeyBinding;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../browser/controller/edit_context/field_composition.dart';
import '../../../browser/view_parts/overlay_widgets/overlay_widget_layer.dart';
import 'find_box_button.dart';
import 'find_box_field.dart';

/// Shows a [FindBox] as VS Code does, at the top of the editor on the right.
class const FindBoxView(
  final FindBox box, {

  /// Makes other signs for the buttons, 16 pixels wide and high.
  final FindBoxIconBuilder? iconBuilder,
  super.key,
}) extends StatelessWidget {
  // Each box has fields and a focus of its own.
  @override
  Widget build(BuildContext context) =>
      _FindBoxView(box, iconBuilder: iconBuilder, key: ObjectKey(box));
}

class const _FindBoxView(
  final FindBox box, {
  required final FindBoxIconBuilder? iconBuilder,
  super.key,
}) extends StatefulWidget {
  @override
  State<_FindBoxView> createState() => _FindBoxViewState();
}

/// What of the box fits into an editor.
typedef _Room = ({
  double width,
  double maxWidth,
  bool hasCount,
  bool hasButtons,
});

/// The name of what the mouse is over.
typedef _Hint = ({BuildContext of, String text, double right, double top});

class _FindBoxViewState extends State<_FindBoxView> {
  static const _usualWidth = 419.0;

  /// What stays free between the box and the left side of the editor, and the bar on
  /// the right.
  static const _margin = 28.0;
  static const _buttonWidth = 25.0;

  final _listeners = DisposableStore();
  final _texts = {
    for (final field in FindField.values) field: TextEditingController(),
  };
  final _fieldNodes = <FindField, FocusNode>{};
  final _buttonNodes = {
    for (final button in FindBoxButton.values)
      button: FocusNode(debugLabel: button.name),
  };

  bool _isOld = false;
  bool _hasHeight = false;

  /// The match to which the cursor has gone, until it is clear that the box does not
  /// cover it.
  Range? _matchToShow;

  /// The widest that the count was, so that the field does not change its width with
  /// each letter.
  double _countWidth = 69;
  int _highlights = 0;
  _Hint? _hint;
  double? _widthAtDrag;

  FindBox get _box => widget.box;
  CodeEditor get _editor => _box.editor;
  EditorLayoutInfo get _layout => _editor.getOption(.layoutInfo);
  IColorTheme get _theme => _editor.services.themes.colorTheme;

  @override
  void initState() {
    super.initState();
    for (final field in FindField.values) {
      final node = _fieldNodes[field] = FocusNode(
        debugLabel: field.name,
        onKeyEvent: (_, event) => _onKey(field, event),
      );
      node.addListener(() {
        if (node.hasFocus) {
          _box.focusedField = field;
        } else if (_box.focusedField == field) {
          _box.focusedField = null;
        }
      });
    }
    _listeners
      ..add(_box.onDidChange.listen((_) => _updateLater()))
      ..add(
        _box.state.onDidGoToMatch.listen((match) {
          _matchToShow = match;
          _updateLater();
        }),
      )
      ..add(
        _box.onDidHighlightOptions.listen((_) {
          _highlights++;
          _updateLater();
        }),
      )
      ..add(
        _editor.services.themes.onDidColorThemeChange.listen(
          (_) => _updateLater(),
        ),
      );
    _readBox();
  }

  @override
  void dispose() {
    _listeners.dispose();
    for (final text in _texts.values) {
      text.dispose();
    }
    _box.focusedField = null;
    for (final node in _fieldNodes.values.followedBy(_buttonNodes.values)) {
      node.dispose();
    }
    super.dispose();
  }

  /// Not at once: the box can change while Flutter builds or measures, and several
  /// times for one key.
  void _updateLater() {
    if (_isOld) return;
    _isOld = true;
    scheduleMicrotask(() {
      if (!mounted) return;
      _isOld = false;
      setState(_readBox);
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _readBox() {
    for (final MapEntry(key: field, value: controller) in _texts.entries) {
      final text = _box.textOf(field);
      if (controller.text != text) {
        controller.value = TextEditingValue(
          text: text,
          selection: .collapsed(offset: text.length),
        );
      }
    }
    if (_box.takeWantedFocus() case final field?) {
      final controller = _texts[field]!;
      controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: controller.text.length,
      );
      _fieldNodes[field]!.requestFocus();
    }
  }

  // region Keys

  KeyEventResult _onKey(FindField field, KeyEvent event) {
    if (event is KeyUpEvent || isFieldComposing) return .ignored;
    final HardwareKeyboard(
      isControlPressed: control,
      isMetaPressed: meta,
      isAltPressed: alt,
      isShiftPressed: shift,
    ) = HardwareKeyboard.instance;
    final isPlain = !control && !meta && !alt && !shift;
    final isMac = operatingSystem == .macintosh;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (control && !meta && !alt && !shift) {
          // An application can have a command for it.
          final own = findKeyBinding(
            _editor.services.keyBindings,
            isMac
                ? const .new(.enter, winCtrl: true)
                : const .new(.enter, ctrlCmd: true),
            _editor,
            textHasFocus: false,
          );
          if (own != null) return .ignored;
          _insertLineBreak();
          return .handled;
        }
        // The command of the key comes after it.
        if (isPlain && field == .find) _box.searchForDraft();
        return .ignored;
      case LogicalKeyboardKey.tab when !control && !meta && !alt:
        _goOn(_fieldNodes[field]!, isBack: shift);
        return .handled;
      case LogicalKeyboardKey.arrowDown
          when (isMac ? meta && !control : control && !meta) && !alt && !shift:
        _box.leave();
        return .handled;
      case LogicalKeyboardKey.arrowUp when !control && !meta && !shift:
        if (!alt && _isInLines(field, isAtEnd: false)) return .ignored;
        _box.showPrevious(field);
        return .handled;
      case LogicalKeyboardKey.arrowDown when !control && !meta && !shift:
        if (!alt && _isInLines(field, isAtEnd: true)) return .ignored;
        _box.showNext(field);
        return .handled;
      default:
        return .ignored;
    }
  }

  /// Whether the key up or down can still move the cursor in the lines of [field].
  bool _isInLines(FindField field, {required bool isAtEnd}) {
    final TextEditingController(:text, :selection) = _texts[field]!;
    return text.contains('\n') &&
        (isAtEnd ? selection.end < text.length : selection.start > 0);
  }

  void _insertLineBreak() {
    final field = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (field == null) return;
    final value = field.textEditingValue;
    field.userUpdateTextEditingValue(
      value.replaced(value.selection, '\n'),
      .keyboard,
    );
  }

  /// Gives the focus to what comes after [node], or before it, and in the end to the
  /// text.
  void _goOn(FocusNode node, {required bool isBack}) {
    final room = _findRoom();
    final all = [
      for (final button in FindBoxButton.values) ...[
        if (_isShown(button, room) &&
            (_box.isEnabled(button) || _buttonNodes[button] == node))
          _buttonNodes[button]!,
        if (button == .toggleReplace) ...[
          _fieldNodes[FindField.find]!,
          if (_box.showsReplace) _fieldNodes[FindField.replace]!,
        ],
      ],
    ];
    final next = all.indexOf(node) + (isBack ? -1 : 1);
    if (next >= 0 && next < all.length) {
      all[next].requestFocus();
    } else {
      _box.leave();
    }
  }

  KeyEventResult _onKeyOfButton(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.tab ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return .ignored;
    }
    for (final node in _buttonNodes.values) {
      if (node.hasFocus) {
        _goOn(node, isBack: HardwareKeyboard.instance.isShiftPressed);
        return .handled;
      }
    }
    return .ignored;
  }

  void _press(FindBoxButton button, {required bool withKey}) {
    _box.press(button);
    if (withKey || _editor.getOption(.accessibilitySupport) == .enabled) return;
    // The user goes on typing.
    final field = switch (button) {
      .matchCase || .wholeWord || .regex => FindField.find,
      .preserveCase => FindField.replace,
      _ => null,
    };
    _fieldNodes[field]?.requestFocus();
  }

  // endregion

  // region Size

  _Room _findRoom() {
    final EditorLayoutInfo(
      :width,
      minimap: EditorMinimapLayoutInfo(:minimapWidth),
    ) = _layout;
    final free = width - _margin - minimapWidth;
    final maxWidth = math.max(0.0, free - 15);
    final chosen = _box.controller.boxWidth ?? _usualWidth;
    if (chosen > _usualWidth && maxWidth > _usualWidth) {
      return (
        width: math.min(chosen, maxWidth),
        maxWidth: maxWidth,
        hasCount: true,
        hasButtons: true,
      );
    }
    return (
      width: free + 50 <= _usualWidth - _countWidth
          ? 170
          : free <= _usualWidth - _countWidth
          ? 257
          : math.min(_usualWidth, maxWidth),
      maxWidth: maxWidth,
      hasCount: free > _usualWidth,
      hasButtons: free + 50 > _usualWidth - _countWidth,
    );
  }

  static bool _isShown(FindBoxButton button, _Room room) => switch (button) {
    .toggleReplace || .inSelection || .close || .preserveCase => true,
    _ => room.hasButtons,
  };

  /// A field that is no longer shown has let go of the keyboard without a word.
  void _forgetHidden() {
    if (_box.focusedField case final field?
        when !_fieldNodes[field]!.hasFocus) {
      _box.focusedField = null;
    }
    if (_hint?.of.mounted == false) setState(() => _hint = null);
  }

  /// What only is known when the box has been measured.
  void _onMeasured() {
    final size = (context.findRenderObject() as RenderBox?)?.size;
    if (!mounted || size == null || !_editor.hasOpenText) return;
    final isNew = !_hasHeight;
    _hasHeight = true;
    _box.setHeight(
      size.height,
      movesText: isNew && _coveredHeightOf(_editor.selection, size) > 0,
    );
    if (_matchToShow case final match?) {
      _matchToShow = null;
      final covered = _coveredHeightOf(match, size);
      if (covered > 0) _editor.scrollTo(top: _editor.scrollTop - covered);
    }
  }

  /// How far the start of [range] would have to go down to be seen below the box, or 0
  /// if it can be seen.
  double _coveredHeightOf(Range range, Size size) {
    final view = context
        .findAncestorWidgetOfExactType<OverlayWidgetLayer>()
        ?.view;
    final box = context.findRenderObject();
    if (view == null ||
        box is! RenderBox ||
        // It is not where it will be.
        _editor.viewModel.viewLayout.hasPendingScrollAnimation) {
      return 0;
    }
    final converter = _editor.viewModel.coordinatesConverter;
    final inView = converter.convertModelRangeToViewRange(
      _editor.text.validateRange(range),
    );
    final start = inView.startPosition;
    final isOneLine = inView.endLineNumber == inView.startLineNumber;
    final place = view.placeOf(
      isOneLine ? inView : .fromPositions(start, start),
    );
    if (place == null) return 0;
    final corner = MatrixUtils.transformPoint(
      box.getTransformTo(view.box),
      .zero,
    );
    final covered = corner.dy + size.height - place.rect.top;
    final isBeside = isOneLine && place.rect.right <= corner.dx;
    return isBeside ? 0 : math.max(0, covered);
  }

  void _setWidth(double width) {
    final room = _findRoom();
    setState(
      () => _box.controller.boxWidth = width.clamp(
        _usualWidth,
        math.max(_usualWidth, room.maxWidth),
      ),
    );
  }

  /// As wide as it can be, or as at first.
  void _toggleWidth() {
    final _Room(:width, :maxWidth) = _findRoom();
    _setWidth(width == _usualWidth ? maxWidth : _usualWidth);
  }

  // endregion

  void _showHint(BuildContext? button, String text) {
    final target = button?.findRenderObject();
    final own = context.findRenderObject();
    setState(() {
      if (target is RenderBox && own is RenderBox) {
        final corner = target.localToGlobal(
          target.size.bottomRight(.zero),
          ancestor: own,
        );
        _hint = (
          of: button!,
          text: text,
          right: own.size.width - corner.dx,
          top: corner.dy + 4,
        );
      } else {
        _hint = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasRoom = _layout.contentWidth > 0;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _forgetHidden();
      if (hasRoom) _onMeasured();
    });
    if (!hasRoom) return const SizedBox.shrink();
    final theme = _theme;
    final buttons = (
      theme: theme,
      iconBuilder: widget.iconBuilder,
      isEnabled: _box.isEnabled,
      isOn: _box.isOn,
      labelOf: _box.labelOfButton,
      press: _press,
    );
    BoxButton button(FindBoxButton button, {Size? size}) => BoxButton(
      button,
      state: buttons,
      focusNode: _buttonNodes[button],
      size: size ?? const Size.square(22),
      onHint: _showHint,
      key: ValueKey(button),
    );

    final count = _box.count;
    final countStyle = DefaultTextStyle.of(context).style.copyWith(
      fontSize: 12,
      height: 23 / 12,
      leadingDistribution: .even,
      color:
          theme[_box.hasNoResults ? kErrorForeground : kEditorWidgetForeground],
    );
    _countWidth = math.max(_countWidth, _measure(count, countStyle) + 3);
    final room = _findRoom();
    final _Room(:hasCount, :hasButtons) = room;
    final hasReplace = _box.showsReplace;
    final fault = _box.focusedField == .find ? _box.fault : null;

    Widget field(FindField field, List<FindBoxButton> toggles) => Stack(
      children: [
        BoxField(
          text: _texts[field]!,
          focusNode: _fieldNodes[field]!,
          onChanged: (text) => _box.type(field, text),
          theme: theme,
          placeholder: _box.placeholderOf(field),
          label: _box.labelOf(field),
          hasFault: field == .find && fault != null,
          coveredWidth: 22.0 * toggles.length,
        ),
        Positioned(
          top: 2.5,
          right: 2,
          child: _Highlighted(
            count: field == .find ? _highlights : 0,
            isLight: theme.type == .light || theme.type == .highContrastLight,
            child: Row(
              children: [
                for (final toggle in toggles)
                  Padding(
                    padding: const .only(left: 2),
                    child: button(toggle, size: const Size.square(20)),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    Widget inRow(FindBoxButton it) =>
        Padding(padding: const .only(left: 3), child: button(it));
    // Both fields are equally wide.
    final besideFind =
        (hasCount ? 3 + _countWidth : 0) +
        (hasButtons ? 2 * _buttonWidth : 0) +
        _buttonWidth;
    final contents = Stack(
      children: [
        Padding(
          padding: const .fromLTRB(26, 4, 29, 4),
          child: Column(
            mainAxisSize: .min,
            children: [
              Row(
                crossAxisAlignment: .start,
                children: [
                  Expanded(
                    child: field(.find, [
                      if (hasButtons) ...[.matchCase, .wholeWord, .regex],
                    ]),
                  ),
                  if (hasCount) _buildCount(count, countStyle),
                  if (hasButtons) ...[inRow(.previous), inRow(.next)],
                  inRow(.inSelection),
                ],
              ),
              if (hasReplace)
                Padding(
                  padding: const .only(top: 4),
                  child: Row(
                    crossAxisAlignment: .start,
                    children: [
                      Expanded(child: field(.replace, [.preserveCase])),
                      SizedBox(
                        width: besideFind,
                        child: !hasButtons
                            ? null
                            : Row(
                                children: [inRow(.replace), inRow(.replaceAll)],
                              ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: _box.isEnabled(.toggleReplace)
              ? button(.toggleReplace, size: const Size(18, .infinity))
              : const SizedBox.shrink(),
        ),
        Positioned(right: 4, top: 5, child: button(.close)),
        Positioned(left: 0, top: 0, bottom: 0, child: _buildEdge()),
      ],
    );
    return SizedBox(
      width: room.width,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: FindBox.label,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKeyOfButton,
          child: Stack(
            clipBehavior: .none,
            children: [
              Padding(
                padding: const .only(top: 4),
                child: _Panel(theme: theme, child: contents),
              ),
              if (fault != null)
                Positioned(
                  left: 26,
                  right: 29 + besideFind,
                  top: 4 + 4 + _heightOf(_texts[FindField.find]!.text),
                  child: _buildFault(theme, fault),
                ),
              if (_hint case (of: _, :final text, :final right, :final top)?)
                Positioned(
                  right: right,
                  top: top,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: _Panel(
                          theme: theme,
                          child: Padding(
                            padding: const .symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Text(
                              text,
                              textScaler: .noScaling,
                              style: TextStyle(
                                fontSize: 12,
                                color: theme[kEditorWidgetForeground],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static double _heightOf(String text) => math.min(
    '\n'.allMatches(text).length * BoxField.lineHeight + 25,
    BoxField.maxHeight,
  );

  static double _measure(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: .ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width.ceilToDouble();
  }

  Widget _buildCount(String count, TextStyle style) => Padding(
    padding: const .only(left: 3),
    child: Builder(
      builder: (context) => MouseRegion(
        onEnter: (_) {
          if (_box.countHint case final hint?) _showHint(context, hint);
        },
        onExit: (_) => _showHint(null, ''),
        child: Container(
          width: _countWidth,
          height: 25,
          padding: const .only(left: 2, top: 2),
          child: Text(
            count,
            maxLines: 1,
            softWrap: false,
            textScaler: .noScaling,
            style: style,
          ),
        ),
      ),
    ),
  );

  Widget _buildFault(IColorTheme theme, String fault) => DecoratedBox(
    decoration: BoxDecoration(
      color: theme[kInputValidationErrorBackground],
      border: switch (theme[kInputValidationErrorBorder]) {
        final color? => .all(color: color),
        null => null,
      },
    ),
    child: Padding(
      padding: const .all(5),
      child: Text(
        fault,
        textScaler: .noScaling,
        style: TextStyle(
          fontSize: 12,
          height: 17 / 12,
          color:
              theme[kInputValidationErrorForeground] ??
              theme[kEditorWidgetForeground],
        ),
      ),
    ),
  );

  /// The left side, with which the box is made wider.
  Widget _buildEdge() => MouseRegion(
    cursor: SystemMouseCursors.resizeLeftRight,
    child: GestureDetector(
      behavior: .opaque,
      dragStartBehavior: .down,
      onHorizontalDragStart: (_) => _widthAtDrag = _findRoom().width,
      onHorizontalDragUpdate: (details) {
        if (_widthAtDrag case final width?) {
          _widthAtDrag = width - details.delta.dx;
          _setWidth(width - details.delta.dx);
        }
      },
      onHorizontalDragEnd: (_) => _widthAtDrag = null,
      onDoubleTap: _toggleWidth,
      child: const SizedBox(width: 3),
    ),
  );
}

/// What lies above the text.
class const _Panel({
  required final IColorTheme theme,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: theme[kEditorWidgetBackground],
      borderRadius: const .all(.circular(8)),
      border: switch (theme[kContrastBorder] ?? theme[kWidgetBorder]) {
        final color? => .all(color: color),
        null => null,
      },
      boxShadow: [
        if (theme[kWidgetShadow] case final color?)
          BoxShadow(color: color, blurRadius: 8),
      ],
    ),
    child: child,
  );
}

/// Lights up behind [child] for a moment when [count] grows.
class const _Highlighted({
  required final int count,
  required final bool isLight,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (count == 0) return child;
    final color = isLight ? const Color(0xCCFDFF00) : const Color(0x70FFFFFF);
    return TweenAnimationBuilder<double>(
      key: ValueKey(count),
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 100),
      builder: (context, strength, child) => ColoredBox(
        color: color.withValues(alpha: color.a * strength),
        child: child,
      ),
      child: child,
    );
  }
}

/// Shows a [FindOptionsHint] as VS Code does.
class const FindOptionsHintView(
  final FindOptionsHint hint, {
  final FindBoxIconBuilder? iconBuilder,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => _FindOptionsHintView(
    hint,
    iconBuilder: iconBuilder,
    key: ObjectKey(hint),
  );
}

class const _FindOptionsHintView(
  final FindOptionsHint hint, {
  required final FindBoxIconBuilder? iconBuilder,
  super.key,
}) extends StatefulWidget {
  @override
  State<_FindOptionsHintView> createState() => _FindOptionsHintViewState();
}

class _FindOptionsHintViewState extends State<_FindOptionsHintView> {
  late final IDisposable _listener = widget.hint.onDidChange.listen((_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _listener;
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _FindOptionsHintView(:hint, :iconBuilder) = widget;
    final state = (
      theme: hint.editor.services.themes.colorTheme,
      iconBuilder: iconBuilder,
      isEnabled: (FindBoxButton _) => true,
      isOn: hint.isOn,
      labelOf: hint.labelOfButton,
      press: (FindBoxButton button, {required bool withKey}) =>
          hint.press(button),
    );
    return ExcludeSemantics(
      child: MouseRegion(
        onEnter: (_) => hint.isUnderMouse = true,
        onExit: (_) => hint.isUnderMouse = false,
        child: Padding(
          padding: const .only(top: 10),
          child: _Panel(
            theme: state.theme,
            child: Row(
              mainAxisSize: .min,
              children: [
                for (final button in FindOptionsHint.buttons)
                  Padding(
                    padding: const .all(2),
                    child: BoxButton(
                      button,
                      state: state,
                      size: const Size.square(20),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
