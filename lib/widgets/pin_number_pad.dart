import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/brand_theme.dart';

/// Compact on-screen 0-9 keypad for entering Quick PINs via mouse, touch,
/// or physical PC keyboard / Numpad (0-9, Backspace, Escape, Enter & Numpad Enter).
class PinNumberPad extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? inputFocusNode;
  final VoidCallback? onChanged;
  final VoidCallback? onSubmit;
  final int maxLength;
  final bool enabled;
  final double buttonHeight;

  const PinNumberPad({
    super.key,
    required this.controller,
    this.inputFocusNode,
    this.onChanged,
    this.onSubmit,
    this.maxLength = 8,
    this.enabled = true,
    this.buttonHeight = 44,
  });

  @override
  State<PinNumberPad> createState() => _PinNumberPadState();
}

class _PinNumberPadState extends State<PinNumberPad> {
  static final Map<LogicalKeyboardKey, String> _keyToDigit = {
    LogicalKeyboardKey.digit0: '0',
    LogicalKeyboardKey.digit1: '1',
    LogicalKeyboardKey.digit2: '2',
    LogicalKeyboardKey.digit3: '3',
    LogicalKeyboardKey.digit4: '4',
    LogicalKeyboardKey.digit5: '5',
    LogicalKeyboardKey.digit6: '6',
    LogicalKeyboardKey.digit7: '7',
    LogicalKeyboardKey.digit8: '8',
    LogicalKeyboardKey.digit9: '9',
    LogicalKeyboardKey.numpad0: '0',
    LogicalKeyboardKey.numpad1: '1',
    LogicalKeyboardKey.numpad2: '2',
    LogicalKeyboardKey.numpad3: '3',
    LogicalKeyboardKey.numpad4: '4',
    LogicalKeyboardKey.numpad5: '5',
    LogicalKeyboardKey.numpad6: '6',
    LogicalKeyboardKey.numpad7: '7',
    LogicalKeyboardKey.numpad8: '8',
    LogicalKeyboardKey.numpad9: '9',
  };

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted || !widget.enabled) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;

    final key = event.logicalKey;
    final inputFocused = widget.inputFocusNode?.hasFocus == true;

    // Guarantee Numpad Enter always submits whether or not the PIN field has focus.
    if (key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) {
        widget.onSubmit?.call();
      }
      return true;
    }

    // If the PIN TextField itself is focused, let it handle normal keys natively
    // (avoiding duplicate digit entry); only intercept Escape to clear.
    if (inputFocused) {
      if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
        _clear();
        return true;
      }
      return false;
    }

    // Do not hijack keys if another text input field is currently focused.
    final primaryWidget = FocusManager.instance.primaryFocus?.context?.widget;
    if (primaryWidget is EditableText) return false;

    if (key == LogicalKeyboardKey.enter) {
      if (event is KeyDownEvent) {
        widget.onSubmit?.call();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.backspace) {
      _backspace();
      return true;
    }
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.delete) {
      if (event is KeyDownEvent) _clear();
      return true;
    }
    final digit = _keyToDigit[key];
    if (digit != null && event is KeyDownEvent) {
      _appendDigit(digit);
      return true;
    }
    return false;
  }

  void _appendDigit(String digit) {
    if (!widget.enabled) return;
    if (widget.controller.text.length >= widget.maxLength) return;
    final next = '${widget.controller.text}$digit';
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    widget.onChanged?.call();
  }

  void _backspace() {
    if (!widget.enabled || widget.controller.text.isEmpty) return;
    final next = widget.controller.text.substring(
      0,
      widget.controller.text.length - 1,
    );
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    widget.onChanged?.call();
  }

  void _clear() {
    if (!widget.enabled || widget.controller.text.isEmpty) return;
    widget.controller.clear();
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['CLR', '0', 'DEL'],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var c = 0; c < rows[r].length; c++) ...[
                if (c > 0) const SizedBox(width: 8),
                Expanded(child: _buildKey(rows[r][c])),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildKey(String key) {
    final isClear = key == 'CLR';
    final isBackspace = key == 'DEL';
    final isAction = isClear || isBackspace;

    return SizedBox(
      height: widget.buttonHeight,
      child: Material(
        color: isAction ? const Color(0xFFF1F5F9) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: isAction
                ? const Color(0xFFE2E8F0)
                : const Color(0xFFCBD5E1),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: !widget.enabled
              ? null
              : () {
                  if (isClear) {
                    _clear();
                  } else if (isBackspace) {
                    _backspace();
                  } else {
                    _appendDigit(key);
                  }
                },
          child: Center(
            child: isBackspace
                ? const Icon(
                    Icons.backspace_outlined,
                    size: 18,
                    color: Color(0xFF334155),
                  )
                : Text(
                    isClear ? 'Clear' : key,
                    style: TextStyle(
                      fontSize: isClear ? 12.5 : 17,
                      fontWeight: FontWeight.w700,
                      color: isClear
                          ? BrandColors.primary
                          : const Color(0xFF0F172A),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
