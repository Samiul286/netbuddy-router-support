import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/connection_status.dart';

class ConnectionStepRow extends StatelessWidget {
  const ConnectionStepRow({
    super.key,
    required this.state,
    required this.label,
    this.trailingValue,
  });

  final ConnectionStepState state;
  final String label;
  final String? trailingValue;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        children: [
          _buildLeadingIcon(),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.secondaryText,
                fontSize: 15,
              ),
            ),
          ),
          if (trailingValue != null)
            Text(
              trailingValue!,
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

  Widget _buildLeadingIcon() {
    switch (state) {
      case ConnectionStepState.success:
        return Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(
            color: Color(0xFF173323),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.check,
            size: 13,
            color: AppTheme.successGreen,
          ),
        );
      case ConnectionStepState.inProgress:
        return const SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: AppTheme.primaryBlue,
          ),
        );
      case ConnectionStepState.failed:
        return Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(
            color: Color(0xFF33191B),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.close,
            size: 13,
            color: AppTheme.errorRed,
          ),
        );
      case ConnectionStepState.pending:
        return Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppTheme.borderColor, width: 1.5),
          ),
        );
    }
  }
}
