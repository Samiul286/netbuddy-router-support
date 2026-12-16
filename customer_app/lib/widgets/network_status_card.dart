import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/router_info.dart';

class NetworkStatusCard extends StatelessWidget {
  const NetworkStatusCard({
    super.key,
    required this.info,
    this.checking = false,
  });

  final RouterNetworkInfo info;
  final bool checking;

  @override
  Widget build(BuildContext context) {
    final gatewayText = info.hasDetectedGateway
        ? info.gatewayIp!
        : (checking ? 'Detecting...' : 'Not detected');

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.cardBackground,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          _StatusRow(
            ok: info.wifiConnected,
            label: 'Wi-Fi',
            value: info.wifiConnected ? 'Connected' : 'Disconnected',
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFF262830)),
          _StatusRow(
            ok: info.hasDetectedGateway,
            label: 'Your router',
            value: gatewayText,
          ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.ok,
    required this.label,
    required this.value,
  });

  final bool ok;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: ok ? const Color(0xFF173323) : const Color(0xFF33191B),
              shape: BoxShape.circle,
            ),
            child: Icon(
              ok ? Icons.check : Icons.close,
              size: 13,
              color: ok ? AppTheme.successGreen : AppTheme.errorRed,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: const TextStyle(
              color: AppTheme.secondaryText,
              fontSize: 15,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: const TextStyle(
              color: AppTheme.primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
