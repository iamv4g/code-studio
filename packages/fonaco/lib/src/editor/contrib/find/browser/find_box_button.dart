import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../../platform/colors.dart';
import 'find_box_icons.dart';

/// Makes the sign of a button of the find box, such as one of a font for icons.
typedef FindBoxIconBuilder = Widget Function(
  FindBoxButton button, {
  required Color color,
  required bool isOn,
});

/// The colors of a theme, as Flutter draws them.
extension ColorsOfTheme on IColorTheme {
  Color? operator [](ColorContribution color) => getColor(color)?.toUi();
}

/// What a [BoxButton] asks for. The box and the hint for the options have it.
typedef BoxButtonState = ({
  IColorTheme theme,
  FindBoxIconBuilder? iconBuilder,
  bool Function(FindBoxButton button) isEnabled,
  bool Function(FindBoxButton button) isOn,
  String Function(FindBoxButton button) labelOf,
  void Function(FindBoxButton button, {required bool withKey}) press,
});

/// One button of the find box, or a toggle.
class const BoxButton(
  final FindBoxButton button, {
  required final BoxButtonState state,
  final FocusNode? focusNode,
  final Size size = const Size.square(22),

  /// Hears of the button when the mouse has been over it for a while, and of null when
  /// it goes.
  final void Function(BuildContext? button, String label)? onHint,
  super.key,
}) extends StatefulWidget {
  bool get _isToggle => switch (button) {
    .matchCase || .wholeWord || .regex || .preserveCase || .inSelection => true,
    _ => false,
  };

  @override
  State<BoxButton> createState() => _BoxButtonState();
}

class _BoxButtonState extends State<BoxButton> {
  bool _isHovered = false;
  bool _hasFocus = false;
  Timer? _hintLater;

  @override
  void dispose() {
    _hintLater?.cancel();
    super.dispose();
  }

  void _onHover({required bool isOver}) {
    setState(() => _isHovered = isOver);
    _hintLater?.cancel();
    final onHint = widget.onHint;
    if (onHint == null) return;
    if (isOver) {
      _hintLater = Timer(
        const Duration(milliseconds: 500),
        () => onHint(context, widget.state.labelOf(widget.button)),
      );
    } else {
      onHint(null, '');
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.space ||
        HardwareKeyboard.instance.logicalKeysPressed.length > 1) {
      return .ignored;
    }
    if (event is KeyDownEvent) {
      widget.state.press(widget.button, withKey: true);
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final BoxButton(:button, :focusNode, :size, :state) = widget;
    final theme = state.theme;
    final isEnabled = state.isEnabled(button);
    final isOn = state.isOn(button);
    final isToggle = widget._isToggle;
    final color = isToggle && isOn
        ? theme[kInputActiveOptionForeground]
        : isEnabled
        ? theme[kEditorWidgetForeground]
        : theme[kDisabledForeground];
    final background = isToggle && isOn
        ? theme[kInputActiveOptionBackground]
        : _isHovered && isEnabled
        ? theme[isToggle
              ? kInputActiveOptionHoverBackground
              : kToolbarHoverBackground]
        : null;
    final border = _hasFocus
        ? theme[kFocusBorder]
        : isToggle && isOn
        ? theme[kInputActiveOptionBorder]
        : null;
    final icon = (state.iconBuilder ?? FindBoxIcon.new)(
      button,
      color: color ?? const Color(0xFF808080),
      isOn: isOn,
    );
    return Semantics(
      container: true,
      button: true,
      enabled: isEnabled,
      toggled: isToggle ? isOn : null,
      expanded: button == .toggleReplace ? isOn : null,
      label: state.labelOf(button),
      excludeSemantics: true,
      onTap: isEnabled ? () => state.press(button, withKey: false) : null,
      child: Focus(
        focusNode: focusNode,
        // One that is switched off by its own key keeps the keyboard. Else the next key
        // would be for another button.
        canRequestFocus: isEnabled || _hasFocus,
        onFocusChange: (hasFocus) => setState(() => _hasFocus = hasFocus),
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: isEnabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) => _onHover(isOver: true),
          onExit: (_) => _onHover(isOver: false),
          child: GestureDetector(
            behavior: .opaque,
            onTap: isEnabled
                ? () {
                    focusNode?.requestFocus();
                    state.press(button, withKey: false);
                  }
                : null,
            child: SizedBox.fromSize(
              size: size,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: background,
                  border: border == null ? null : .all(color: border),
                  borderRadius: const .all(.circular(4)),
                ),
                child: Center(child: icon),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
