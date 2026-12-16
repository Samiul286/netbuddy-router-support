import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/router_info.dart';

abstract class NetworkBridge {
  Stream<void> get onConnectivityChanged;
  Future<RouterNetworkInfo> getNetworkInfo();
  Future<bool> checkRouterReachable(String gatewayIp);
  Future<void> openWifiSettings();
  Future<void> startForegroundService({
    required String sessionId,
    required String gatewayIp,
  });
  Future<void> stopForegroundService();
}

class AndroidNetworkBridge implements NetworkBridge {
  AndroidNetworkBridge({
    Connectivity? connectivity,
    MethodChannel? channel,
  })  : _connectivity = connectivity ?? Connectivity(),
        _channel = channel ?? const MethodChannel('com.netbuddy.customer/network');

  final Connectivity _connectivity;
  final MethodChannel _channel;

  @override
  Stream<void> get onConnectivityChanged =>
      _connectivity.onConnectivityChanged.map((_) {});

  @override
  Future<RouterNetworkInfo> getNetworkInfo() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'getNetworkInfo',
        );
        if (raw != null) {
          return RouterNetworkInfo(
            wifiConnected: raw['wifiConnected'] as bool? ?? false,
            hasInternet: raw['hasInternet'] as bool? ?? false,
            gatewayIp: raw['gatewayIp'] as String?,
            localIp: raw['localIp'] as String?,
          );
        }
      } on PlatformException {
        return RouterNetworkInfo.disconnected();
      } on MissingPluginException {
        return RouterNetworkInfo.disconnected();
      }
    }

    final results = await _connectivity.checkConnectivity();
    final hasWifi = results.contains(ConnectivityResult.wifi);
    return RouterNetworkInfo(
      wifiConnected: hasWifi,
      hasInternet: hasWifi || results.contains(ConnectivityResult.mobile),
    );
  }

  @override
  Future<bool> checkRouterReachable(String gatewayIp) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final ok = await _channel.invokeMethod<bool>(
          'checkRouterReachable',
          {'gatewayIp': gatewayIp},
        );
        return ok ?? false;
      } on PlatformException {
        return false;
      } on MissingPluginException {
        return false;
      }
    }

    for (final port in const [80, 443]) {
      try {
        final socket = await Socket.connect(
          gatewayIp,
          port,
          timeout: const Duration(seconds: 2),
        );
        socket.destroy();
        return true;
      } catch (_) {
        // Try next port.
      }
    }
    return false;
  }

  @override
  Future<void> openWifiSettings() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('openWifiSettings');
      } on PlatformException {
        // Ignore if settings intent unavailable.
      } on MissingPluginException {
        // Ignore in non-Android test hosts.
      }
    }
  }

  @override
  Future<void> startForegroundService({
    required String sessionId,
    required String gatewayIp,
  }) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('startForegroundService', {
          'sessionId': sessionId,
          'gatewayIp': gatewayIp,
        });
      } on PlatformException {
        // Ignore if notification permission or service launch failed.
      } on MissingPluginException {
        // Ignore in non-Android test hosts.
      }
    }
  }

  @override
  Future<void> stopForegroundService() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('stopForegroundService');
      } on PlatformException {
        // Ignore.
      } on MissingPluginException {
        // Ignore.
      }
    }
  }
}
