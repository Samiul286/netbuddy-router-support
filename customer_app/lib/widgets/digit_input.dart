import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_theme.dart';

class SixDigitCodeInput extends StatefulWidget {
  const SixDigitCodeInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  State<SixDigitCodeInput> createState() => _SixDigitCodeInputState();
}

class _SixDigitCodeInputState extends State<SixDigitCodeInput> {
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;
  int _focusedIndex = 0;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(6, (_) => TextEditingController());
    _focusNodes = List.generate(6, (index) {
      final node = FocusNode(
        onKeyEvent: (_, event) => _handleKeyEvent(index, event),
      );
      node.addListener(() {
        if (node.hasFocus && mounted) {
          setState(() => _focusedIndex = index);
        }
      });
      return node;
    });
    _syncControllersFromValue(widget.value);
  }

  @override
  void didUpdateWidget(covariant SixDigitCodeInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _currentCombinedValue()) {
      _syncControllersFromValue(widget.value);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final n in _focusNodes) {
      n.dispose();
    }
    super.dispose();
  }

  String _currentCombinedValue() => _controllers.map((c) => c.text).join();

  void _syncControllersFromValue(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    for (var i = 0; i < 6; i++) {
      final ch = i < digits.length ? digits[i] : '';
      if (_controllers[i].text != ch) {
        _controllers[i].value = TextEditingValue(
          text: ch,
          selection: TextSelection.collapsed(offset: ch.length),
        );
      }
    }
  }

  KeyEventResult _handleKeyEvent(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        _controllers[index].text.isEmpty &&
        index > 0) {
      _controllers[index - 1].clear();
      _focusNodes[index - 1].requestFocus();
      widget.onChanged(_currentCombinedValue());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _handleBoxChanged(int index, String text) {
    final digits = text.replaceAll(RegExp(r'\D'), '');

    if (digits.length > 1) {
      // Handle pasting full or partial multi-digit codes into any box.
      final existing = List<String>.generate(6, (i) => _controllers[i].text);
      if (digits.length >= 6) {
        for (var i = 0; i < 6; i++) {
          existing[i] = digits[i];
        }
        _syncControllersFromValue(existing.join());
        _focusNodes[5].requestFocus();
      } else {
        var cursor = index;
        for (var j = 0; j < digits.length && cursor < 6; j++, cursor++) {
          existing[cursor] = digits[j];
        }
        _syncControllersFromValue(existing.join());
        final target = cursor < 6 ? cursor : 5;
        _focusNodes[target].requestFocus();
      }
      widget.onChanged(_currentCombinedValue());
      return;
    }

    _controllers[index].value = TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );

    if (digits.isNotEmpty && index < 5) {
      _focusNodes[index + 1].requestFocus();
    }
    widget.onChanged(_currentCombinedValue());
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(6, (index) {
        final isFocused = _focusedIndex == index && _focusNodes[index].hasFocus;
        return Expanded(
          child: Container(
            height: 58,
            margin: EdgeInsets.only(right: index < 5 ? 8 : 0),
            decoration: BoxDecoration(
              color: const Color(0xFF15161A),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isFocused ? AppTheme.primaryBlue : AppTheme.borderColor,
                width: isFocused ? 1.8 : 1.2,
              ),
            ),
            child: Center(
              child: TextField(
                key: Key('digit-box-$index'),
                controller: _controllers[index],
                focusNode: _focusNodes[index],
                enabled: widget.enabled,
                autofocus: index == 0,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                textInputAction:
                    index < 5 ? TextInputAction.next : TextInputAction.done,
                style: const TextStyle(
                  color: AppTheme.primaryText,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  counterText: '',
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: (value) => _handleBoxChanged(index, value),
              ),
            ),
          ),
        );
      }),
    );
  }
}
