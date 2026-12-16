import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/circular_countdown.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/session_info_card.dart';

class ActiveSupportSheet extends StatelessWidget {
  const ActiveSupportSheet({
    super.key,
    required this.remainingSeconds,
    required this.bytesUsed,
    required this.stopping,
    required this.onStopConfirmed,
  });

  final int remainingSeconds;
  final int? bytesUsed;
  final bool stopping;
  final Future<void> Function() onStopConfirmed;

  String _formatBytes(int? bytes) {
    if (bytes == null) return 'Unavailable';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Future<void> _confirmStop(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stop remote support?'),
        content: const Text(
          'Your technician will be disconnected immediately and your router will no longer be accessible remotely.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep active'),
          ),
          TextButton(
            key: const Key('confirm-stop-dialog-button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorRed),
            child: const Text('Stop now'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await onStopConfirmed();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: CircularCountdown(remainingSeconds: remainingSeconds),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: AppTheme.successGreen,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'Your ISP technician is securely connected to your router',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppTheme.primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(
              child: SessionInfoCard(
                label: 'Internet path',
                value: 'Wi-Fi',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SessionInfoCard(
                label: 'Data used',
                value: _formatBytes(bytesUsed),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'DURING REMOTE SUPPORT',
          style: TextStyle(
            color: AppTheme.secondaryText,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 12),
        const _ReminderRow(
          icon: Icons.smartphone_outlined,
          title: 'Keep this app open',
          subtitle: 'Keep the app running until the technician finishes.',
        ),
        const SizedBox(height: 12),
        const _ReminderRow(
          icon: Icons.wifi,
          title: 'Stay connected to your Wi-Fi',
          subtitle: "Do not disconnect from your home router's Wi-Fi.",
        ),
        const SizedBox(height: 12),
        const _ReminderRow(
          icon: Icons.battery_charging_full,
          title: 'Keep your phone powered on',
          subtitle: 'Make sure your phone has enough battery.',
        ),
        const SizedBox(height: 20),
        PrimaryButton(
          key: const Key('stop-now-button'),
          label: 'Stop now',
          variant: AppButtonVariant.dangerTinted,
          loading: stopping,
          onPressed: () => _confirmStop(context),
        ),
      ],
    );
  }
}

class _ReminderRow extends StatelessWidget {
  const _ReminderRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 20, color: AppTheme.secondaryText),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppTheme.primaryText,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  color: AppTheme.secondaryText,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
