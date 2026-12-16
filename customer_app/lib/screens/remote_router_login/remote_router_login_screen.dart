import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/errors/app_error.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/network_provider.dart';
import '../../providers/support_provider.dart';
import '../../widgets/digit_input.dart';
import '../../widgets/network_status_card.dart';
import '../../widgets/primary_button.dart';
import '../active_support/active_support_sheet.dart';
import '../connecting/connecting_sheet.dart';
import '../session_finished/session_finished_sheet.dart';
import '../wifi_error/wifi_error_sheet.dart';

class RemoteRouterLoginScreen extends StatefulWidget {
  const RemoteRouterLoginScreen({super.key});

  @override
  State<RemoteRouterLoginScreen> createState() =>
      _RemoteRouterLoginScreenState();
}

class _RemoteRouterLoginScreenState extends State<RemoteRouterLoginScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(context.read<SupportProvider>().handleAppResumed());
    }
  }

  Future<void> _onStartPressed(
    BuildContext context,
    SupportProvider support,
    NetworkProvider network,
  ) async {
    if (!network.info.wifiConnected) {
      support.showWifiErrorIfDisconnected();
      return;
    }

    final gateway = network.info.gatewayIp ?? 'your home router';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Authorize remote support?'),
        content: Text(
          'Allow your ISP technician to access your router ($gateway) through this phone for up to 30 minutes. You can stop access anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-consent-dialog-button'),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Authorize'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await support.startSupportSession(consentConfirmed: true);
    }
  }

  Future<void> _openServerSettings(
    BuildContext context,
    SupportProvider support,
  ) async {
    final controller = TextEditingController(text: support.apiBaseUrl);
    String? healthMessage;
    var checking = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Support Server'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'API Base URL',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: checking
                    ? null
                    : () async {
                        setDialogState(() {
                          checking = true;
                          healthMessage = null;
                        });
                        await support.updateApiBaseUrl(controller.text);
                        try {
                          final res = await support.checkServerHealth();
                          setDialogState(() {
                            healthMessage =
                                'Reachable (${res['service']}, relay: ${res['relay']})';
                          });
                        } on AppException catch (e) {
                          setDialogState(() => healthMessage = e.message);
                        } finally {
                          setDialogState(() => checking = false);
                        }
                      },
                icon: const Icon(Icons.network_check, size: 18),
                label: Text(checking ? 'Checking...' : 'Check Server'),
              ),
              if (healthMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  healthMessage!,
                  style: const TextStyle(
                    color: AppTheme.secondaryText,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () async {
                await support.updateApiBaseUrl(controller.text);
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final network = context.watch<NetworkProvider>();
    final support = context.watch<SupportProvider>();
    final gateway = network.info.gatewayIp;
    final showOverlay = support.flow != SupportUiFlow.login;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Clear code',
                        onPressed: () => support.setCode(''),
                        icon: const Icon(
                          Icons.chevron_left,
                          color: AppTheme.primaryText,
                          size: 28,
                        ),
                      ),
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: const Color(0xFF172741),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.router_outlined,
                          color: AppTheme.primaryBlue,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Remote Router Login',
                          style: TextStyle(
                            color: AppTheme.primaryText,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Server settings',
                        onPressed: () => _openServerSettings(context, support),
                        icon: const Icon(
                          Icons.tune,
                          color: AppTheme.mutedText,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          "Your ISP's support team can fix your router settings from their office — through this phone. Ask them for a 6-digit code.",
                          style: TextStyle(
                            color: Color(0xFFD1D5DB),
                            fontSize: 15,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 24),
                        SixDigitCodeInput(
                          value: support.code,
                          enabled: !showOverlay,
                          onChanged: support.setCode,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Only use a code your ISP gave you on their hotline. It works on this phone only.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.secondaryText,
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                        if (support.inlineError != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            support.inlineError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: AppTheme.errorRed,
                              fontSize: 13,
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        NetworkStatusCard(
                          info: network.info,
                          checking: network.checking,
                        ),
                        const SizedBox(height: 20),
                        _InfoBullet(
                          richText: TextSpan(
                            style: const TextStyle(
                              color: Color(0xFFD1D5DB),
                              fontSize: 14.5,
                              height: 1.4,
                            ),
                            children: [
                              const TextSpan(
                                text: "Opens this router's settings page ",
                              ),
                              if (gateway != null)
                                TextSpan(
                                  text: '($gateway) ',
                                  style: const TextStyle(
                                    color: AppTheme.primaryText,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              const TextSpan(text: 'through this phone.'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        const _InfoBullet(
                          richText: TextSpan(
                            text: "You still need the router's admin password.",
                            style: TextStyle(
                              color: Color(0xFFD1D5DB),
                              fontSize: 14.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const _InfoBullet(
                          richText: TextSpan(
                            style: TextStyle(
                              color: Color(0xFFD1D5DB),
                              fontSize: 14.5,
                              height: 1.4,
                            ),
                            children: [
                              TextSpan(text: 'Ends by itself after '),
                              TextSpan(
                                text: '30 minutes',
                                style: TextStyle(
                                  color: AppTheme.primaryText,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              TextSpan(text: '. Stop any time.'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    children: [
                      PrimaryButton(
                        key: const Key('start-now-button'),
                        label: 'Start now',
                        onPressed: support.canStartNow
                            ? () => _onStartPressed(context, support, network)
                            : null,
                      ),
                      const SizedBox(height: 10),
                      PrimaryButton(
                        key: const Key('cancel-login-button'),
                        label: 'Cancel',
                        variant: AppButtonVariant.secondary,
                        onPressed: () => support.setCode(''),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (showOverlay) ...[
            Positioned.fill(
              child: GestureDetector(
                onTap: support.flow == SupportUiFlow.wifiError
                    ? support.dismissWifiError
                    : null,
                child: Container(
                  color: Colors.black.withValues(alpha: 0.62),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                width: double.infinity,
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.9,
                ),
                decoration: const BoxDecoration(
                  color: AppTheme.sheetBackground,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  10,
                  20,
                  20 + MediaQuery.of(context).padding.bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 18),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4B5563),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: switch (support.flow) {
                            SupportUiFlow.connecting => ConnectingSheet(
                                key: const ValueKey('connecting'),
                                progress: support.connecting,
                                onCancel: () =>
                                    unawaited(support.cancelConnecting()),
                                onRetry: () => unawaited(
                                  support.startSupportSession(
                                    consentConfirmed: true,
                                  ),
                                ),
                              ),
                            SupportUiFlow.active => ActiveSupportSheet(
                                key: const ValueKey('active'),
                                remainingSeconds: support.remainingSeconds,
                                bytesUsed: support.bytesUsed,
                                stopping: support.isStopping,
                                onStopConfirmed: support.stopSessionByCustomer,
                              ),
                            SupportUiFlow.finished => SessionFinishedSheet(
                                key: const ValueKey('finished'),
                                reason: support.endReason,
                                onDone: () =>
                                    unawaited(support.completeFinishedScreen()),
                              ),
                            SupportUiFlow.wifiError => WifiErrorSheet(
                                key: const ValueKey('wifiError'),
                                onTurnOnWifi: () =>
                                    unawaited(network.openWifiSettings()),
                                onClose: support.dismissWifiError,
                              ),
                            SupportUiFlow.login => const SizedBox.shrink(),
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoBullet extends StatelessWidget {
  const _InfoBullet({required this.richText});

  final TextSpan richText;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Container(
            width: 18,
            height: 18,
            decoration: const BoxDecoration(
              color: Color(0xFF173323),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check,
              size: 11,
              color: AppTheme.successGreen,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: RichText(text: richText),
        ),
      ],
    );
  }
}
