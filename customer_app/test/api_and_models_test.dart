import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netbuddy_customer_app/core/errors/app_error.dart';
import 'package:netbuddy_customer_app/models/support_session.dart';
import 'package:netbuddy_customer_app/services/api_service.dart';
import 'package:netbuddy_customer_app/services/relay_service.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options);
  }
}

ResponseBody _jsonResponse(int statusCode, Map<String, dynamic> body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  group('isValidPrivateRouterIp', () {
    test('accepts RFC1918 private router IPs', () {
      expect(isValidPrivateRouterIp('192.168.0.1'), isTrue);
      expect(isValidPrivateRouterIp('192.168.1.1'), isTrue);
      expect(isValidPrivateRouterIp('10.0.0.1'), isTrue);
      expect(isValidPrivateRouterIp('172.16.0.1'), isTrue);
      expect(isValidPrivateRouterIp('172.31.255.1'), isTrue);
    });

    test('rejects public, loopback, and invalid IPv4 addresses', () {
      expect(isValidPrivateRouterIp('8.8.8.8'), isFalse);
      expect(isValidPrivateRouterIp('127.0.0.1'), isFalse);
      expect(isValidPrivateRouterIp('172.32.0.1'), isFalse);
      expect(isValidPrivateRouterIp('192.168.01.1'), isFalse);
      expect(isValidPrivateRouterIp('invalid'), isFalse);
    });
  });

  group('PersistedSession expiration', () {
    test('calculates remaining seconds from server-authoritative UTC time', () {
      final now = DateTime.utc(2026, 12, 16, 12, 0, 0);
      final session = PersistedSession(
        sessionId: 's1',
        appToken: 'tok',
        gatewayIp: '192.168.0.1',
        expiresAtIso: now.add(const Duration(minutes: 12, seconds: 30)).toIso8601String(),
        relayEnabled: true,
        relayUrl: 'wss://example.com/relay',
      );
      expect(session.remainingSecondsFrom(now), 750);
      expect(
        session.remainingSecondsFrom(now.add(const Duration(minutes: 15))),
        0,
      );
    });
  });

  group('ApiService (Dio)', () {
    test('redeems, consents, and ends session with verified contracts', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.workers.dev'));
      dio.httpClientAdapter = _FakeAdapter((options) async {
        if (options.path == '/api/app/redeem') {
          expect(options.data['code'], '123456');
          return _jsonResponse(200, {
            'sessionId': 'sess-1',
            'appToken': 'app-jwt',
            'consentRequired': true,
            'activeSessionLimitSeconds': 1800,
          });
        }
        if (options.path == '/api/app/consent') {
          expect(options.headers['Authorization'], 'Bearer app-jwt');
          expect(options.data['gatewayIp'], '192.168.0.1');
          return _jsonResponse(200, {
            'ok': true,
            'relayEnabled': false,
            'message': 'Consent recorded. Secure tunnel prototype is not enabled yet.',
          });
        }
        if (options.path == '/api/app/end') {
          expect(options.headers['Authorization'], 'Bearer app-jwt');
          return _jsonResponse(200, {'ok': true});
        }
        return _jsonResponse(404, {'error': 'Not found'});
      });

      final api = ApiService(dio: dio);
      final redeem = await api.redeemCode(code: '123456', deviceId: 'Pixel');
      expect(redeem.sessionId, 'sess-1');

      final consent = await api.submitConsent(
        appToken: redeem.appToken,
        gatewayIp: '192.168.0.1',
      );
      expect(consent.ok, isTrue);
      expect(consent.relayEnabled, isFalse);

      await api.endSession(appToken: redeem.appToken);
    });

    test('maps expired (410) and already-used (409) codes accurately', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.workers.dev'));
      var codeToReturn = 410;
      dio.httpClientAdapter = _FakeAdapter((options) async {
        if (codeToReturn == 410) {
          return _jsonResponse(410, {'error': 'Support code has expired.'});
        }
        return _jsonResponse(409, {
          'error': 'This support code has already been redeemed or expired.',
        });
      });

      final api = ApiService(dio: dio);
      await expectLater(
        () => api.redeemCode(code: '111111'),
        throwsA(
          isA<AppException>().having(
            (e) => e.kind,
            'kind',
            SupportErrorKind.expiredCode,
          ),
        ),
      );

      codeToReturn = 409;
      await expectLater(
        () => api.redeemCode(code: '111111'),
        throwsA(
          isA<AppException>().having(
            (e) => e.kind,
            'kind',
            SupportErrorKind.usedCode,
          ),
        ),
      );
    });
  });

  group('WebSocketRelayService', () {
    test('refuses to fake connection when relayEnabled is false', () async {
      final relay = WebSocketRelayService();
      addTearDown(relay.dispose);

      await expectLater(
        () => relay.connect(
          consent: const ConsentResponse(
            ok: true,
            relayEnabled: false,
            message: 'Not enabled',
          ),
          appToken: 'tok',
          gatewayIp: '192.168.0.1',
        ),
        throwsA(
          isA<AppException>().having(
            (e) => e.kind,
            'kind',
            SupportErrorKind.relayUnavailable,
          ),
        ),
      );
    });
  });
}
