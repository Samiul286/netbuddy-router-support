import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/connection_status.dart';
import '../../widgets/connection_step_row.dart';
import '../../widgets/primary_button.dart';

class ConnectingSheet extends StatelessWidget {
  const ConnectingSheet({
    super.key,
    required this.progress,
    required this.onCancel,
    required this.onRetry,
  });

  final ConnectingProgress progress;
  final VoidCallback onCancel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          progress.hasError ? 'Connection failed' : 'Connecting...',
          style: const TextStyle(
            color: AppTheme.primaryText,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          progress.hasError
              ? (progress.recoveryAction ??
                  'Check your Wi-Fi and try connecting again.')
              : 'Keep this app open and stay on your Wi-Fi.',
          style: const TextStyle(
            color: AppTheme.secondaryText,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 18),
        Container(
          decoration: BoxDecoration(
            color: AppTheme.cardBackground,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              ConnectionStepRow(
                state: progress.routerStep,
                label: 'Finding your router',
                trailingValue: progress.gatewayIp,
              ),
              const Divider(height: 1, thickness: 1, color: Color(0xFF262830)),
              ConnectionStepRow(
                state: progress.internetStep,
                label: 'Internet for the connection',
                trailingValue:
                    progress.internetStep == ConnectionStepState.pending
                        ? null
                        : 'Wi-Fi',
              ),
              const Divider(height: 1, thickness: 1, color: Color(0xFF262830)),
              ConnectionStepRow(
                state: progress.technicianStep,
                label: 'Connecting to technician',
              ),
            ],
          ),
        ),
        if (progress.errorMessage != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF2B1619),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppTheme.errorRed.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.error_outline,
                  color: AppTheme.errorRed,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    progress.errorMessage!,
                    style: const TextStyle(
                      color: AppTheme.primaryText,
                      fontSize: 13.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            key: const Key('retry-connect-button'),
            label: 'Retry',
            onPressed: onRetry,
          ),
          const SizedBox(height: 10),
        ] else
          const SizedBox(height: 18),
        PrimaryButton(
          key: const Key('cancel-connecting-button'),
          label: 'Cancel',
          variant: AppButtonVariant.secondary,
          onPressed: onCancel,
        ),
      ],
    );
  }
}
