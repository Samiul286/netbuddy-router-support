import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/connection_status.dart';
import '../../widgets/primary_button.dart';

class SessionFinishedSheet extends StatelessWidget {
  const SessionFinishedSheet({
    super.key,
    required this.reason,
    required this.onDone,
  });

  final SessionEndReason reason;
  final VoidCallback onDone;

  String get _summaryText {
    switch (reason) {
      case SessionEndReason.technicianEnded:
        return 'Your ISP technician has finished configuring your router.';
      case SessionEndReason.customerEnded:
        return 'You ended the remote support session from this phone.';
      case SessionEndReason.expired:
        return 'The 30-minute support window expired automatically.';
      case SessionEndReason.revoked:
        return 'Remote access was revoked and temporary credentials were cleared.';
    }
  }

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
              color: Color(0xFF173323),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check,
              size: 28,
              color: AppTheme.successGreen,
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Remote Router Login finished',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppTheme.primaryText,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Your remote support session has ended. Your router is no longer accessible remotely.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppTheme.secondaryText,
            fontSize: 14,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 22),
        const Text(
          'SESSION SUMMARY',
          style: TextStyle(
            color: AppTheme.secondaryText,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _summaryText,
          style: const TextStyle(
            color: AppTheme.secondaryText,
            fontSize: 14.5,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 22),
        PrimaryButton(
          key: const Key('finished-done-button'),
          label: 'Done',
          onPressed: onDone,
        ),
      ],
    );
  }
}
