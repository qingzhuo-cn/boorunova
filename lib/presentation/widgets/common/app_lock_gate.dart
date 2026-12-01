// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'dart:async';

import 'package:boorunova/data/repository/privacy/app_lock_store.dart';
import 'package:boorunova/presentation/l10n/app_strings.dart';
import 'package:boorunova/presentation/widgets/common/brand_icon.dart';
import 'package:boorunova/presentation/widgets/common/brand_splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 应用隐私锁全屏遮罩层：位于根 Stack（MaterialApp 之外），显式提供
/// Directionality 与材质容器，避免无祖先主题时报错。
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.store,
    required this.onUnlocked,
    this.dark = false,
  });

  final AppLockStore store;
  final VoidCallback onUnlocked;
  final bool dark;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> {
  String _pin = '';
  String? _error;
  bool _verifying = false;

  void _append(String digit) {
    if (_verifying || _pin.length >= 6) return;
    setState(() {
      _pin += digit;
      _error = null;
    });
  }

  void _backspace() {
    if (_verifying || _pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_verifying) return;
    if (!AppLockStore.isValidPin(_pin)) {
      setState(() => _error = T.appLockInvalidPin);
      return;
    }
    setState(() => _verifying = true);
    final ok = await widget.store.verifyPin(_pin);
    if (!mounted) return;
    if (ok) {
      widget.onUnlocked();
    } else {
      setState(() {
        _verifying = false;
        _pin = '';
        _error = T.appLockWrongPin;
      });
    }
  }

  void _clearPin() {
    if (_verifying || _pin.isEmpty) return;
    setState(() {
      _pin = '';
      _error = null;
    });
  }

  KeyEventResult _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final digit = _digitForKey(key);
    if (digit != null) {
      _append(digit);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      _backspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _clearPin();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_pin.length >= 4 && !_verifying) {
        unawaited(_submit());
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  static String? _digitForKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) return '0';
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) return '1';
    if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) return '2';
    if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) return '3';
    if (key == LogicalKeyboardKey.digit4 || key == LogicalKeyboardKey.numpad4) return '4';
    if (key == LogicalKeyboardKey.digit5 || key == LogicalKeyboardKey.numpad5) return '5';
    if (key == LogicalKeyboardKey.digit6 || key == LogicalKeyboardKey.numpad6) return '6';
    if (key == LogicalKeyboardKey.digit7 || key == LogicalKeyboardKey.numpad7) return '7';
    if (key == LogicalKeyboardKey.digit8 || key == LogicalKeyboardKey.numpad8) return '8';
    if (key == LogicalKeyboardKey.digit9 || key == LogicalKeyboardKey.numpad9) return '9';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.dark
        ? BrandSplash.darkBackground
        : BrandSplash.lightBackground;
    final fg = widget.dark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final accent =
        widget.dark ? const Color(0xFF38BDF8) : const Color(0xFF4F46E5);
    final keyBg = widget.dark
        ? Colors.white.withOpacity(0.08)
        : Colors.black.withOpacity(0.05);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, event) => _handleKey(event),
        child: Material(
          color: bg,
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 72,
                        height: 72,
                        child: FittedBox(
                          child: BrandIcon(
                            withBackground: false,
                            onDark: widget.dark,
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      T.appLockEnterTitle,
                      style: TextStyle(
                        color: fg,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(6, (i) {
                        final filled = i < _pin.length;
                        return Container(
                          width: 14,
                          height: 14,
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: filled ? accent : Colors.transparent,
                            border: Border.all(
                              color: filled ? accent : fg.withOpacity(0.32),
                              width: 1.5,
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 20,
                      child: _error != null
                          ? Text(
                              _error!,
                              style: const TextStyle(
                                color: Colors.redAccent,
                                fontSize: 12,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 12),
                    _PinKeypad(
                      fg: fg,
                      keyBg: keyBg,
                      accent: accent,
                      canSubmit: _pin.length >= 4 && !_verifying,
                      onDigit: _append,
                      onBackspace: _backspace,
                      onSubmit: _submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _PinKeypad extends StatelessWidget {
  const _PinKeypad({
    required this.fg,
    required this.keyBg,
    required this.accent,
    required this.canSubmit,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
  });

  final Color fg;
  final Color keyBg;
  final Color accent;
  final bool canSubmit;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    Widget digitBtn(String d) => SizedBox(
          width: 68,
          height: 54,
          child: Material(
            color: keyBg,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => onDigit(d),
              child: Center(
                child: Text(
                  d,
                  style: TextStyle(
                    color: fg,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ]) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [for (final d in row) digitBtn(d)],
          ),
          const SizedBox(height: 10),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            SizedBox(
              width: 68,
              height: 54,
              child: IconButton(
                onPressed: onBackspace,
                icon: Icon(Icons.backspace_outlined, color: fg),
              ),
            ),
            digitBtn('0'),
            SizedBox(
              width: 68,
              height: 54,
              child: Material(
                color: canSubmit ? accent : keyBg,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: canSubmit ? onSubmit : null,
                  child: Icon(
                    Icons.check_rounded,
                    color: canSubmit ? Colors.white : fg.withOpacity(0.35),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 隐私设置页设置 / 修改 PIN 码的交互弹窗（输入一次 + 确认一次）。
Future<String?> showSetupPinDialog(BuildContext context) async {
  final firstController = TextEditingController();
  final confirmController = TextEditingController();
  String? errorText;
  try {
    return await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(T.appLockSetupTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: firstController,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 6,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: T.appLockSetupTitle,
                  counterText: '',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: confirmController,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: T.appLockConfirmTitle,
                  counterText: '',
                  errorText: errorText,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(T.cancel),
            ),
            FilledButton(
              onPressed: () {
                final a = firstController.text.trim();
                final b = confirmController.text.trim();
                if (!AppLockStore.isValidPin(a)) {
                  setState(() => errorText = T.appLockInvalidPin);
                  return;
                }
                if (a != b) {
                  setState(() => errorText = T.appLockMismatch);
                  return;
                }
                Navigator.of(ctx).pop(a);
              },
              child: Text(T.save),
            ),
          ],
        ),
      ),
    );
  } finally {
    firstController.dispose();
    confirmController.dispose();
  }
}
