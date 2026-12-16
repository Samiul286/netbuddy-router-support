import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/errors/app_error.dart';
import '../models/support_session.dart';

abstract class RelayTransport {
  int? get bytesTransferred;
  Stream<RelayEvent> get events;

  Future<void> connect({
    required ConsentResponse consent,
    required String appToken,
    required String gatewayIp,
  });

  Future<void> disconnect();
}

enum RelayEventType {
  connected,
  dataTransferred,
  technicianEnded,
  sessionExpired,
  disconnected,
}

class RelayEvent {
  const RelayEvent(this.type, {this.bytesTransferred});

  final RelayEventType type;
  final int? bytesTransferred;
}

/// Real WebSocket relay bridge that forwards approved HTTP(S) frames strictly
/// to the consented private gateway IP on ports 80/443.
class WebSocketRelayService implements RelayTransport {
  WebSocketRelayService({
    WebSocketChannel Function(Uri uri)? channelFactory,
  }) : _channelFactory = channelFactory ?? WebSocketChannel.connect;

  final WebSocketChannel Function(Uri uri) _channelFactory;
  final StreamController<RelayEvent> _eventsController =
      StreamController<RelayEvent>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _pingTimer;
  int _bytes = 0;
  String? _approvedGatewayIp;

  @override
  int? get bytesTransferred => _channel == null ? null : _bytes;

  @override
  Stream<RelayEvent> get events => _eventsController.stream;

  @override
  Future<void> connect({
    required ConsentResponse consent,
    required String appToken,
    required String gatewayIp,
  }) async {
    if (!consent.relayEnabled ||
        consent.relayUrl == null ||
        consent.relayUrl!.trim().isEmpty) {
      throw const AppException(
        'Secure router relay is not enabled on the server yet.',
        kind: SupportErrorKind.relayUnavailable,
        recoveryAction:
            'Your ISP backend needs Durable Object WebSocket relay support enabled before technicians can browse your router.',
      );
    }

    if (!isValidPrivateRouterIp(gatewayIp)) {
      throw const AppException(
        'Refusing relay connection to a non-private gateway IP.',
        kind: SupportErrorKind.unauthorizedRouterAccess,
      );
    }

    final uri = Uri.tryParse(consent.relayUrl!);
    if (uri == null || uri.scheme != 'wss') {
      throw const AppException(
        'Relay endpoint must use secure WSS transport.',
        kind: SupportErrorKind.relayUnavailable,
      );
    }

    _approvedGatewayIp = gatewayIp.trim();
    _bytes = 0;

    final channel = _channelFactory(uri);
    await channel.ready;
    _channel = channel;

    channel.sink.add(
      jsonEncode({
        'type': 'auth',
        'token': appToken,
        'gatewayIp': _approvedGatewayIp,
      }),
    );

    final readyCompleter = Completer<void>();
    _subscription = channel.stream.listen(
      (raw) async {
        try {
          if (raw is! String) return;
          _bytes += utf8.encode(raw).length;
          final msg = jsonDecode(raw);
          if (msg is! Map<String, dynamic>) return;
          final type = msg['type'] as String?;

          if (type == 'ready') {
            if (!readyCompleter.isCompleted) readyCompleter.complete();
            _startKeepAlive();
            _eventsController.add(
              RelayEvent(RelayEventType.connected, bytesTransferred: _bytes),
            );
          } else if (type == 'error') {
            final errMsg = msg['error'] as String? ?? 'Relay authentication failed.';
            if (!readyCompleter.isCompleted) {
              readyCompleter.completeError(
                AppException(errMsg, kind: SupportErrorKind.sessionRevoked),
              );
            }
          } else if (type == 'http_request') {
            await _handleForwardedHttpRequest(msg);
          } else if (type == 'ended') {
            _eventsController.add(const RelayEvent(RelayEventType.technicianEnded));
          } else if (type == 'expired') {
            _eventsController.add(const RelayEvent(RelayEventType.sessionExpired));
          }
        } catch (_) {
          // Ignore malformed relay frame without crashing session.
        }
      },
      onError: (Object err) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.completeError(
            const AppException(
              'Lost connection to the relay server.',
              kind: SupportErrorKind.relayUnavailable,
            ),
          );
        } else {
          _eventsController.add(const RelayEvent(RelayEventType.disconnected));
        }
      },
      onDone: () {
        if (!readyCompleter.isCompleted) {
          readyCompleter.completeError(
            const AppException(
              'Relay closed before confirming technician connection.',
              kind: SupportErrorKind.technicianNotConnected,
            ),
          );
        } else {
          _eventsController.add(const RelayEvent(RelayEventType.disconnected));
        }
      },
    );

    await readyCompleter.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw const AppException(
        'Timed out waiting for technician relay confirmation.',
        kind: SupportErrorKind.technicianNotConnected,
      ),
    );
  }

  Future<void> _handleForwardedHttpRequest(Map<String, dynamic> msg) async {
    final gatewayIp = _approvedGatewayIp;
    final channel = _channel;
    if (gatewayIp == null || channel == null) return;

    final requestId = msg['requestId'] as String?;
    final port = (msg['port'] as num?)?.toInt() ?? 80;
    final scheme = port == 443 ? 'https' : 'http';
    if (port != 80 && port != 443) {
      channel.sink.add(jsonEncode({
        'type': 'http_response',
        'requestId': requestId,
        'status': 403,
        'error': 'Only ports 80 and 443 are allowed for router administration.',
      }));
      return;
    }

    final rawPath = msg['path'] as String? ?? '/';
    final safePath = rawPath.startsWith('/') ? rawPath : '/$rawPath';
    final targetUri = Uri.parse('$scheme://$gatewayIp:$port$safePath');
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 8);
    // Strict security boundary: allow router self-signed cert only for the bound gateway.
    client.badCertificateCallback = (cert, host, certPort) => host == gatewayIp;

    try {
      final method = (msg['method'] as String? ?? 'GET').toUpperCase();
      final req = await client.openUrl(method, targetUri);
      req.followRedirects = false;

      final headers = msg['headers'];
      if (headers is Map<String, dynamic>) {
        headers.forEach((key, value) {
          if (key.toLowerCase() != 'host' && value is String) {
            req.headers.set(key, value);
          }
        });
      }

      final bodyB64 = msg['bodyBase64'] as String?;
      if (bodyB64 != null && bodyB64.isNotEmpty) {
        final bodyBytes = base64Decode(bodyB64);
        _bytes += bodyBytes.length;
        req.add(bodyBytes);
      }

      final res = await req.close();
      final responseBytes = await res.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      _bytes += responseBytes.length;

      final responseHeaders = <String, String>{};
      res.headers.forEach((name, values) {
        if (values.isNotEmpty) {
          responseHeaders[name] = values.join(', ');
        }
      });

      final payload = jsonEncode({
        'type': 'http_response',
        'requestId': requestId,
        'status': res.statusCode,
        'headers': responseHeaders,
        'bodyBase64': base64Encode(responseBytes),
      });
      _bytes += utf8.encode(payload).length;
      channel.sink.add(payload);
      _eventsController.add(
        RelayEvent(RelayEventType.dataTransferred, bytesTransferred: _bytes),
      );
    } catch (e) {
      final errPayload = jsonEncode({
        'type': 'http_response',
        'requestId': requestId,
        'status': 502,
        'headers': const {'Content-Type': 'text/plain; charset=utf-8'},
        'bodyBase64': base64Encode(
          utf8.encode('Router connection error on $gatewayIp:$port: $e'),
        ),
        'error': e.toString(),
      });
      channel.sink.add(errPayload);
    } finally {
      client.close(force: true);
    }
  }

  void _startKeepAlive() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      final channel = _channel;
      if (channel != null) {
        try {
          channel.sink.add(jsonEncode({'type': 'ping'}));
        } catch (_) {
          // Disconnect event will handle cleanup.
        }
      }
    });
  }

  @override
  Future<void> disconnect() async {
    _pingTimer?.cancel();
    _pingTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    await _channel?.sink.close();
    _channel = null;
    _approvedGatewayIp = null;
  }

  void dispose() {
    unawaited(disconnect());
    unawaited(_eventsController.close());
  }
}
