class RouterNetworkInfo {
  const RouterNetworkInfo({
    required this.wifiConnected,
    required this.hasInternet,
    this.gatewayIp,
    this.localIp,
    this.routerReachable = false,
  });

  final bool wifiConnected;
  final bool hasInternet;
  final String? gatewayIp;
  final String? localIp;
  final bool routerReachable;

  bool get hasDetectedGateway => gatewayIp != null && gatewayIp!.isNotEmpty;

  bool get isReadyForSupport => wifiConnected && hasDetectedGateway;

  RouterNetworkInfo copyWith({
    bool? wifiConnected,
    bool? hasInternet,
    String? gatewayIp,
    String? localIp,
    bool? routerReachable,
  }) {
    return RouterNetworkInfo(
      wifiConnected: wifiConnected ?? this.wifiConnected,
      hasInternet: hasInternet ?? this.hasInternet,
      gatewayIp: gatewayIp ?? this.gatewayIp,
      localIp: localIp ?? this.localIp,
      routerReachable: routerReachable ?? this.routerReachable,
    );
  }

  factory RouterNetworkInfo.disconnected() {
    return const RouterNetworkInfo(
      wifiConnected: false,
      hasInternet: false,
    );
  }
}
