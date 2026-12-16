import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netbuddy_customer_app/app.dart';
import 'package:netbuddy_customer_app/core/config/app_config.dart';
import 'package:netbuddy_customer_app/core/errors/app_error.dart';
import 'package:netbuddy_customer_app/core/storage/session_storage.dart';
import 'package:netbuddy_customer_app/models/router_info.dart';
import 'package:netbuddy_customer_app/models/support_session.dart';
import 'package:netbuddy_customer_app/services/api_service.dart';
import 'package:netbuddy_customer_app/services/native_network_service.dart';
import 'package:netbuddy_customer_app/services/relay_service.dart';

class _MemorySessionStorage implements SessionStorage {
  PersistedSession? session;
  String apiUrl = AppConfig.defaultApiBaseUrl;

  @override
  Future<void> clearSession() async => session = null;

  @override
  Future<String> readApiBaseUrl() async => apiUrl;

  @override
  Future<PersistedSession?> readSession() async => session;

  @override
  Future<void> saveApiBaseUrl(String url) async => apiUrl = url;

  @override
  Future<void> saveSession(PersistedSession value) async => session = value;
}

class _FakeNetworkBridge implements NetworkBridge {
  _FakeNetworkBridge({
    required this.info,
    this.routerReachable = true,
  });

  RouterNetworkInfo info;
  bool routerReachable;
  bool openedWifiSettings = false;
  bool foregroundStarted = false;
  bool foregroundStopped = false;
  final StreamController<void> _controller = StreamController<void>.broadcast();

  @override
  Stream<void> get onConnectivityChanged => _controller.stream;

  @override
  Future<RouterNetworkInfo> getNetworkInfo() async => info;

  @override
  Future<bool> checkRouterReachable(String gatewayIp) async => routerReachable;

  @override
  Future<void> openWifiSettings() async {
    openedWifiSettings = true;
  }

  @override
  Future<void> startForegroundService({
    required String sessionId,
    required String gatewayIp,
  }) async {
    foregroundStarted = true;
  }

  @override
  Future<void> stopForegroundService() async {
    foregroundStopped = true;
  }

  void dispose() => _controller.close();
}

class _FakeRelay implements RelayTransport {
  _FakeRelay({required this.allowConnect});

  final bool allowConnect;
  final StreamController<RelayEvent> _events =
      StreamController<RelayEvent>.broadcast();
  int? _bytes;
  bool disconnected = false;

  @override
  int? get bytesTransferred => _bytes;

  @override
  Stream<RelayEvent> get events => _events.stream;

  @override
  Future<void> connect({
    required ConsentResponse consent,
    required String appToken,
    required String gatewayIp,
  }) async {
    if (!allowConnect || !consent.relayEnabled) {
      throw const AppException(
        'Secure router relay is not enabled on the server yet.',
        kind: SupportErrorKind.relayUnavailable,
      );
    }
    _bytes = 0;
    _events.add(const RelayEvent(RelayEventType.connected, bytesTransferred: 0));
  }

  @override
  Future<void> disconnect() async {
    disconnected = true;
  }

  void dispose() => _events.close();
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this._fn);
  final Future<ResponseBody> Function(RequestOptions options) _fn;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _fn(options);
}

ResponseBody _json(int code, Map<String, dynamic> data) {
  return ResponseBody.fromString(
    jsonEncode(data),
    code,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  testWidgets('shows Wi-Fi Error sheet when Wi-Fi is disconnected', (
    tester,
  ) async {
    final storage = _MemorySessionStorage();
    final bridge = _FakeNetworkBridge(info: RouterNetworkInfo.disconnected());
    final relay = _FakeRelay(allowConnect: false);
    addTearDown(() {
      bridge.dispose();
      relay.dispose();
    });

    await tester.pumpWidget(
      NetBuddyCustomerApp(
        sessionStorage: storage,
        networkBridge: bridge,
        relayService: relay,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connect to your home Wi-Fi'), findsOneWidget);

    await tester.tap(find.byKey(const Key('turn-on-wifi-button')));
    await tester.pump();
    expect(bridge.openedWifiSettings, isTrue);

    await tester.tap(find.byKey(const Key('close-wifi-error-button')));
    await tester.pumpAndSettle();
    expect(find.text('Remote Router Login'), findsOneWidget);
  });

  testWidgets(
    'does not fake success when backend returns relayEnabled: false and cleans up session',
    (tester) async {
      final storage = _MemorySessionStorage();
      final bridge = _FakeNetworkBridge(
        info: const RouterNetworkInfo(
          wifiConnected: true,
          hasInternet: true,
          gatewayIp: '192.168.0.1',
        ),
      );
      final relay = _FakeRelay(allowConnect: false);
      var endCalled = false;

      final dio = Dio(BaseOptions(baseUrl: 'https://example.workers.dev'));
      dio.httpClientAdapter = _Adapter((options) async {
        if (options.path == '/api/app/redeem') {
          return _json(200, {
            'sessionId': 'sess-1',
            'appToken': 'tok-1',
            'consentRequired': true,
            'activeSessionLimitSeconds': 1800,
          });
        }
        if (options.path == '/api/app/consent') {
          return _json(200, {
            'ok': true,
            'relayEnabled': false,
            'message': 'Consent recorded. Secure tunnel prototype is not enabled yet.',
          });
        }
        if (options.path == '/api/app/end') {
          endCalled = true;
          return _json(200, {'ok': true});
        }
        return _json(404, {'error': 'Not found'});
      });

      addTearDown(() {
        bridge.dispose();
        relay.dispose();
      });

      await tester.pumpWidget(
        NetBuddyCustomerApp(
          apiService: ApiService(dio: dio),
          sessionStorage: storage,
          networkBridge: bridge,
          relayService: relay,
        ),
      );
      await tester.pumpAndSettle();

      // Paste full 6-digit code into the first digit box
      await tester.enterText(find.byKey(const Key('digit-box-0')), '482910');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('start-now-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-consent-dialog-button')));
      await tester.pumpAndSettle();

      expect(find.text('Connection failed'), findsOneWidget);
      expect(
        find.text('Your ISP technician is securely connected to your router'),
        findsNothing,
      );
      expect(endCalled, isTrue);
    },
  );

  testWidgets(
    'complete active session flow and stop confirmation clears tokens and foreground service',
    (tester) async {
      final storage = _MemorySessionStorage();
      final bridge = _FakeNetworkBridge(
        info: const RouterNetworkInfo(
          wifiConnected: true,
          hasInternet: true,
          gatewayIp: '192.168.0.1',
        ),
      );
      final relay = _FakeRelay(allowConnect: true);

      final dio = Dio(BaseOptions(baseUrl: 'https://example.workers.dev'));
      dio.httpClientAdapter = _Adapter((options) async {
        if (options.path == '/api/app/redeem') {
          return _json(200, {
            'sessionId': 'sess-live',
            'appToken': 'tok-live',
            'consentRequired': true,
            'activeSessionLimitSeconds': 1800,
          });
        }
        if (options.path == '/api/app/consent') {
          return _json(200, {
            'ok': true,
            'relayEnabled': true,
            'relayUrl': 'wss://example.workers.dev/relay',
            'message': 'Connected',
          });
        }
        if (options.path == '/api/app/end') {
          return _json(200, {'ok': true});
        }
        return _json(404, {'error': 'Not found'});
      });

      addTearDown(() {
        bridge.dispose();
        relay.dispose();
      });

      await tester.pumpWidget(
        NetBuddyCustomerApp(
          apiService: ApiService(dio: dio),
          sessionStorage: storage,
          networkBridge: bridge,
          relayService: relay,
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('digit-box-0')), '123456');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('start-now-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-consent-dialog-button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Your ISP technician is securely connected to your router'),
        findsOneWidget,
      );
      expect(bridge.foregroundStarted, isTrue);
      expect(storage.session, isNotNull);

      await tester.ensureVisible(find.byKey(const Key('stop-now-button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('stop-now-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-stop-dialog-button')));
      await tester.pumpAndSettle();

      expect(find.text('Remote Router Login finished'), findsOneWidget);
      expect(storage.session, isNull);
      expect(bridge.foregroundStopped, isTrue);

      await tester.tap(find.byKey(const Key('finished-done-button')));
      await tester.pumpAndSettle();
      expect(find.text('Remote Router Login'), findsOneWidget);
    },
  );

  testWidgets('recovers active session countdown without resetting after restart', (
    tester,
  ) async {
    final storage = _MemorySessionStorage();
    storage.session = PersistedSession(
      sessionId: 'sess-recover',
      appToken: 'tok-recover',
      gatewayIp: '192.168.0.1',
      expiresAtIso: DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 10, seconds: 5))
          .toIso8601String(),
      relayEnabled: true,
      relayUrl: 'wss://example.workers.dev/relay',
    );
    final bridge = _FakeNetworkBridge(
      info: const RouterNetworkInfo(
        wifiConnected: true,
        hasInternet: true,
        gatewayIp: '192.168.0.1',
      ),
    );
    final relay = _FakeRelay(allowConnect: true);
    addTearDown(() {
      bridge.dispose();
      relay.dispose();
    });

    await tester.pumpWidget(
      NetBuddyCustomerApp(
        sessionStorage: storage,
        networkBridge: bridge,
        relayService: relay,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Your ISP technician is securely connected to your router'),
      findsOneWidget,
    );
    // Should be around 10:04/10:05, definitely not reset to 30:00
    expect(find.text('30:00'), findsNothing);
  });

  testWidgets('fails Step 1 cleanly when router gateway is unreachable', (
    tester,
  ) async {
    final storage = _MemorySessionStorage();
    final bridge = _FakeNetworkBridge(
      info: const RouterNetworkInfo(
        wifiConnected: true,
        hasInternet: true,
        gatewayIp: '192.168.0.1',
      ),
      routerReachable: false,
    );
    final relay = _FakeRelay(allowConnect: true);
    addTearDown(() {
      bridge.dispose();
      relay.dispose();
    });

    await tester.pumpWidget(
      NetBuddyCustomerApp(
        sessionStorage: storage,
        networkBridge: bridge,
        relayService: relay,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('digit-box-0')), '123456');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('start-now-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-consent-dialog-button')));
    await tester.pumpAndSettle();

    expect(find.text('Connection failed'), findsOneWidget);
    expect(
      find.text(
        'Your router (192.168.0.1) did not respond on the local Wi-Fi network.',
      ),
      findsOneWidget,
    );
  });
}
