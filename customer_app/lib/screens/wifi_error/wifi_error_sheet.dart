import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/primary_button.dart';

class WifiErrorSheet extends StatelessWidget {
  const WifiErrorSheet({
    super.key,
    required this.onTurnOnWifi,
    required this.onClose,
  });

  final VoidCallback onTurnOnWifi;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: Color(0xFF33191B),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.error_outline,
              size: 28,
              color: AppTheme.errorRed,
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Connect to your home Wi-Fi',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppTheme.primaryText,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'This phone has to be on the Wi-Fi of the router your ISP wants to fix.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppTheme.secondaryText,
            fontSize: 14,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          key: const Key('turn-on-wifi-button'),
          label: 'Turn on Wi-Fi',
          onPressed: onTurnOnWifi,
        ),
        const SizedBox(height: 10),
        PrimaryButton(
          key: const Key('close-wifi-error-button'),
          label: 'Close',
          variant: AppButtonVariant.secondary,
          onPressed: onClose,
        ),
      ],
    );
  }
}
