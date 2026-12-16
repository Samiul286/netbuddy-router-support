import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/storage/session_storage.dart';
import 'core/theme/app_theme.dart';
import 'providers/network_provider.dart';
import 'providers/support_provider.dart';
import 'screens/remote_router_login/remote_router_login_screen.dart';
import 'services/api_service.dart';
import 'services/native_network_service.dart';
import 'services/relay_service.dart';

class NetBuddyCustomerApp extends StatefulWidget {
  const NetBuddyCustomerApp({
    super.key,
    this.apiService,
    this.sessionStorage,
    this.networkBridge,
    this.relayService,
  });

  final ApiService? apiService;
  final SessionStorage? sessionStorage;
  final NetworkBridge? networkBridge;
  final RelayTransport? relayService;

  @override
  State<NetBuddyCustomerApp> createState() => _NetBuddyCustomerAppState();
}

class _NetBuddyCustomerAppState extends State<NetBuddyCustomerApp> {
  late final NetworkBridge _networkBridge;
  late final NetworkProvider _networkProvider;
  late final SupportProvider _supportProvider;
  late final RelayTransport _relayService;
  late final bool _ownsRelay;

  @override
  void initState() {
    super.initState();
    _networkBridge = widget.networkBridge ?? AndroidNetworkBridge();
    _networkProvider = NetworkProvider(bridge: _networkBridge);
    _ownsRelay = widget.relayService == null;
    _relayService = widget.relayService ?? WebSocketRelayService();
    _supportProvider = SupportProvider(
      apiService: widget.apiService ?? ApiService(),
      storage: widget.sessionStorage ?? DeviceSessionStorage(),
      networkBridge: _networkBridge,
      relayService: _relayService,
      networkProvider: _networkProvider,
    );
    unawaited(_supportProvider.initialize());
  }

  @override
  void dispose() {
    _supportProvider.dispose();
    _networkProvider.dispose();
    if (_ownsRelay && _relayService is WebSocketRelayService) {
      _relayService.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<NetworkProvider>.value(value: _networkProvider),
        ChangeNotifierProvider<SupportProvider>.value(value: _supportProvider),
      ],
      child: MaterialApp(
        title: 'NetBuddy Customer',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: ThemeMode.dark,
        home: const RemoteRouterLoginScreen(),
      ),
    );
  }
}
