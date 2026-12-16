import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class CircularCountdown extends StatelessWidget {
  const CircularCountdown({
    super.key,
    required this.remainingSeconds,
    this.totalSeconds = 1800,
  });

  final int remainingSeconds;
  final int totalSeconds;

  String get _formattedTime {
    final safe = remainingSeconds < 0 ? 0 : remainingSeconds;
    final mins = (safe ~/ 60).toString().padLeft(2, '0');
    final secs = (safe % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final progress = totalSeconds > 0
        ? (remainingSeconds / totalSeconds).clamp(0.0, 1.0)
        : 0.0;

    return SizedBox(
      width: 148,
      height: 148,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 6.5,
              backgroundColor: const Color(0xFF24272E),
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppTheme.successGreen,
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _formattedTime,
                style: const TextStyle(
                  color: AppTheme.primaryText,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'left',
                style: TextStyle(
                  color: AppTheme.secondaryText,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
