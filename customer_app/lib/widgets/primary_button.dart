import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

enum AppButtonVariant {
  primary,
  secondary,
  dangerTinted,
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;

    Color bgColor;
    Color fgColor;
    switch (variant) {
      case AppButtonVariant.primary:
        bgColor = enabled ? AppTheme.primaryBlue : const Color(0xFF1D3A64);
        fgColor = enabled ? AppTheme.primaryText : const Color(0xFF8FB4E8);
      case AppButtonVariant.secondary:
        bgColor = AppTheme.secondaryButtonBg;
        fgColor = AppTheme.primaryText;
      case AppButtonVariant.dangerTinted:
        bgColor = const Color(0xFF2F191C);
        fgColor = AppTheme.errorRed;
    }

    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: bgColor,
          disabledBackgroundColor: bgColor,
          foregroundColor: fgColor,
          disabledForegroundColor: fgColor,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: loading
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: fgColor,
                ),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
      ),
    );
  }
}
