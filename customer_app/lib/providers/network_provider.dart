import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/router_info.dart';
import '../services/native_network_service.dart';

class NetworkProvider extends ChangeNotifier {
  NetworkProvider({required this.bridge});

  final NetworkBridge bridge;
  StreamSubscription<void>? _subscription;
  RouterNetworkInfo _info = RouterNetworkInfo.disconnected();
  bool _checking = false;

  RouterNetworkInfo get info => _info;
  bool get checking => _checking;

  Future<void> initialize() async {
    await refreshNetworkStatus();
    _subscription ??= bridge.onConnectivityChanged.listen((_) {
      unawaited(refreshNetworkStatus());
    });
  }

  Future<RouterNetworkInfo> refreshNetworkStatus() async {
    _checking = true;
    notifyListeners();

    try {
      final detected = await bridge.getNetworkInfo();
      var reachable = false;
      if (detected.wifiConnected && detected.hasDetectedGateway) {
        reachable = await bridge.checkRouterReachable(detected.gatewayIp!);
      }
      _info = detected.copyWith(routerReachable: reachable);
      return _info;
    } finally {
      _checking = false;
      notifyListeners();
    }
  }

  Future<bool> verifyRouterReachable(String gatewayIp) {
    return bridge.checkRouterReachable(gatewayIp);
  }

  Future<void> openWifiSettings() {
    return bridge.openWifiSettings();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
