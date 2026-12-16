import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/errors/app_error.dart';
import '../core/storage/session_storage.dart';
import '../models/connection_status.dart';
import '../models/support_session.dart';
import '../services/api_service.dart';
import '../services/native_network_service.dart';
import '../services/relay_service.dart';
import 'network_provider.dart';

enum SupportUiFlow {
  login,
  connecting,
  active,
  finished,
  wifiError,
}

class SupportProvider extends ChangeNotifier {
  SupportProvider({
    required ApiService apiService,
    required this.storage,
    required this.networkBridge,
    required RelayTransport relayService,
    required this.networkProvider,
  })  : _api = apiService,
        _relay = relayService;

  final ApiService _api;
  final SessionStorage storage;
  final NetworkBridge networkBridge;
  final RelayTransport _relay;
  final NetworkProvider networkProvider;

  SupportUiFlow _flow = SupportUiFlow.login;
  ConnectingProgress _connecting = const ConnectingProgress();
  PersistedSession? _activeSession;
  SessionEndReason _endReason = SessionEndReason.customerEnded;
  String? _inlineError;
  int _remainingSeconds = 0;
  int? _bytesUsed;
  bool _isCancelling = false;
  bool _isStopping = false;
  String _code = '';
  bool _consentAccepted = false;

  Timer? _countdownTimer;
  StreamSubscription<RelayEvent>? _relayEventsSub;

  SupportUiFlow get flow => _flow;
  ConnectingProgress get connecting => _connecting;
  PersistedSession? get activeSession => _activeSession;
  SessionEndReason get endReason => _endReason;
  String? get inlineError => _inlineError;
  int get remainingSeconds => _remainingSeconds;
  int? get bytesUsed => _bytesUsed;
  bool get isStopping => _isStopping;
  String get code => _code;
  bool get consentAccepted => _consentAccepted;
  String get apiBaseUrl => _api.baseUrl;

  bool get isCodeComplete => RegExp(r'^\d{6}$').hasMatch(_code);

  bool get canStartNow =>
      isCodeComplete &&
      networkProvider.info.isReadyForSupport &&
      _flow == SupportUiFlow.login;

  Future<void> initialize() async {
    final savedUrl = await storage.readApiBaseUrl();
    _api.updateBaseUrl(savedUrl);

    await networkProvider.initialize();
    await _restorePersistedSessionIfValid();
  }

  Future<void> _restorePersistedSessionIfValid() async {
    final persisted = await storage.readSession();
    if (persisted == null) {
      if (!networkProvider.info.wifiConnected) {
        _flow = SupportUiFlow.wifiError;
        notifyListeners();
      }
      return;
    }

    var sessionToUse = persisted;
    try {
      final remote = await _api.getSessionStatus(appToken: persisted.appToken);
      final remoteStatus = remote['status'] as String?;
      if (remoteStatus == 'Ended') {
        await _cleanupLocalSession();
        _endReason = SessionEndReason.technicianEnded;
        _flow = SupportUiFlow.finished;
        notifyListeners();
        return;
      }
      if (remoteStatus == 'Expired') {
        await _cleanupLocalSession();
        _endReason = SessionEndReason.expired;
        _flow = SupportUiFlow.finished;
        notifyListeners();
        return;
      }
      if (remoteStatus == 'Active' && remote['expiresAt'] is String) {
        sessionToUse = PersistedSession(
          sessionId: persisted.sessionId,
          appToken: persisted.appToken,
          gatewayIp: (remote['gatewayIp'] as String?) ?? persisted.gatewayIp,
          expiresAtIso: remote['expiresAt'] as String,
          relayEnabled: remote['relayEnabled'] as bool? ?? persisted.relayEnabled,
          relayUrl: (remote['relayUrl'] as String?) ?? persisted.relayUrl,
        );
        await storage.saveSession(sessionToUse);
      }
    } on AppException catch (e) {
      if (e.kind == SupportErrorKind.sessionRevoked) {
        await _cleanupLocalSession();
        _endReason = SessionEndReason.revoked;
        _flow = SupportUiFlow.finished;
        notifyListeners();
        return;
      }
      // Continue with persisted session when temporarily offline.
    } catch (_) {
      // Continue with persisted session when offline.
    }

    final remaining = sessionToUse.remainingSecondsFrom(DateTime.now().toUtc());
    if (remaining <= 0) {
      await _cleanupLocalSession();
      _endReason = SessionEndReason.expired;
      _flow = SupportUiFlow.finished;
      notifyListeners();
      return;
    }

    if (!sessionToUse.relayEnabled || sessionToUse.relayUrl == null) {
      await _cleanupLocalSession();
      return;
    }

    _activeSession = sessionToUse;
    _remainingSeconds = remaining;
    _flow = SupportUiFlow.active;
    _startAuthoritativeTimer();
    notifyListeners();

    try {
      await _relay.connect(
        consent: ConsentResponse(
          ok: true,
          relayEnabled: sessionToUse.relayEnabled,
          message: 'Reconnecting active session...',
          relayUrl: sessionToUse.relayUrl,
          expiresAtIso: sessionToUse.expiresAtIso,
        ),
        appToken: sessionToUse.appToken,
        gatewayIp: sessionToUse.gatewayIp,
      );
      _listenToRelayEvents();
    } catch (_) {
      await _finishSession(SessionEndReason.revoked, notifyBackend: false);
    }
  }

  void setCode(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    _code = digits.length > 6 ? digits.substring(0, 6) : digits;
    if (_inlineError != null) _inlineError = null;
    notifyListeners();
  }

  void clearInlineError() {
    if (_inlineError != null) {
      _inlineError = null;
      notifyListeners();
    }
  }

  Future<void> updateApiBaseUrl(String url) async {
    await storage.saveApiBaseUrl(url);
    _api.updateBaseUrl(url);
    notifyListeners();
  }

  Future<Map<String, dynamic>> checkServerHealth() {
    return _api.checkHealth();
  }

  void showWifiErrorIfDisconnected() {
    if (!networkProvider.info.wifiConnected && _flow == SupportUiFlow.login) {
      _flow = SupportUiFlow.wifiError;
      notifyListeners();
    }
  }

  void dismissWifiError() {
    if (_flow == SupportUiFlow.wifiError) {
      _flow = SupportUiFlow.login;
      notifyListeners();
    }
  }

  Future<void> handleAppResumed() async {
    await networkProvider.refreshNetworkStatus();
    if (_flow == SupportUiFlow.wifiError && networkProvider.info.wifiConnected) {
      _flow = SupportUiFlow.login;
      notifyListeners();
    } else if (_flow == SupportUiFlow.active && _activeSession != null) {
      final remaining =
          _activeSession!.remainingSecondsFrom(DateTime.now().toUtc());
      if (remaining <= 0) {
        await _finishSession(SessionEndReason.expired, notifyBackend: false);
      } else {
        _remainingSeconds = remaining;
        notifyListeners();
      }
    }
  }

  Future<void> startSupportSession({required bool consentConfirmed}) async {
    _consentAccepted = consentConfirmed;
    if (!consentConfirmed) {
      _inlineError = 'Customer authorization is required before starting.';
      notifyListeners();
      return;
    }

    if (!isCodeComplete) {
      _inlineError = 'Enter all 6 numeric digits from your ISP support team.';
      notifyListeners();
      return;
    }

    final netInfo = await networkProvider.refreshNetworkStatus();
    if (!netInfo.wifiConnected) {
      _flow = SupportUiFlow.wifiError;
      notifyListeners();
      return;
    }

    _isCancelling = false;
    _inlineError = null;
    _flow = SupportUiFlow.connecting;
    _connecting = ConnectingProgress(
      routerStep: ConnectionStepState.inProgress,
      gatewayIp: netInfo.gatewayIp,
    );
    notifyListeners();

    String? redeemedToken;
    try {
      // Step 1: Finding your router & verifying reachability
      final gatewayIp = netInfo.gatewayIp;
      if (gatewayIp == null || !isValidPrivateRouterIp(gatewayIp)) {
        throw const AppException(
          'Could not detect your home router gateway IP.',
          kind: SupportErrorKind.routerNotDetected,
          recoveryAction: 'Reconnect to your home Wi-Fi and try again.',
        );
      }

      final reachable = await networkProvider.verifyRouterReachable(gatewayIp);
      if (_isCancelling) return;
      if (!reachable) {
        throw AppException(
          'Your router ($gatewayIp) did not respond on the local Wi-Fi network.',
          kind: SupportErrorKind.routerUnreachable,
          recoveryAction:
              'Make sure you are connected to your home router Wi-Fi, not a guest or mobile hotspot.',
        );
      }

      _connecting = _connecting.copyWith(
        routerStep: ConnectionStepState.success,
        internetStep: ConnectionStepState.inProgress,
        gatewayIp: gatewayIp,
      );
      notifyListeners();

      // Step 2: Internet check + redeem 6-digit code
      final redeem = await _api.redeemCode(
        code: _code,
        deviceId: _deviceLabel(),
      );
      redeemedToken = redeem.appToken;
      if (_isCancelling) {
        await _safeRevokeToken(redeemedToken);
        return;
      }

      _connecting = _connecting.copyWith(
        internetStep: ConnectionStepState.success,
        technicianStep: ConnectionStepState.inProgress,
      );
      notifyListeners();

      // Step 3: Record explicit consent & connect authenticated relay
      final consent = await _api.submitConsent(
        appToken: redeem.appToken,
        gatewayIp: gatewayIp,
        deviceId: _deviceLabel(),
      );
      if (_isCancelling) {
        await _safeRevokeToken(redeemedToken);
        return;
      }

      await _relay.connect(
        consent: consent,
        appToken: redeem.appToken,
        gatewayIp: gatewayIp,
      );

      if (_isCancelling) {
        await _relay.disconnect();
        await _safeRevokeToken(redeemedToken);
        return;
      }

      final expiresAtIso = consent.expiresAtIso ??
          DateTime.now()
              .toUtc()
              .add(Duration(seconds: redeem.activeSessionLimitSeconds))
              .toIso8601String();

      final active = PersistedSession(
        sessionId: redeem.sessionId,
        appToken: redeem.appToken,
        gatewayIp: gatewayIp,
        expiresAtIso: expiresAtIso,
        relayEnabled: consent.relayEnabled,
        relayUrl: consent.relayUrl,
      );

      await storage.saveSession(active);
      await networkBridge.startForegroundService(
        sessionId: active.sessionId,
        gatewayIp: active.gatewayIp,
      );

      _activeSession = active;
      _bytesUsed = _relay.bytesTransferred;
      _remainingSeconds = active.remainingSecondsFrom(DateTime.now().toUtc());
      _flow = SupportUiFlow.active;
      _listenToRelayEvents();
      _startAuthoritativeTimer();
      notifyListeners();
    } on AppException catch (e) {
      if (redeemedToken != null) {
        await _safeRevokeToken(redeemedToken);
      }
      if (_isCancelling) return;
      _markConnectingFailed(e.message, e.recoveryAction);
    } catch (_) {
      if (redeemedToken != null) {
        await _safeRevokeToken(redeemedToken);
      }
      if (_isCancelling) return;
      _markConnectingFailed(
        'Unexpected error while starting support connection.',
        'Check your Wi-Fi connection and try again.',
      );
    }
  }

  void _markConnectingFailed(String message, String? recovery) {
    final p = _connecting;
    _connecting = p.copyWith(
      routerStep: p.routerStep == ConnectionStepState.inProgress
          ? ConnectionStepState.failed
          : p.routerStep,
      internetStep: p.internetStep == ConnectionStepState.inProgress
          ? ConnectionStepState.failed
          : p.internetStep,
      technicianStep: p.technicianStep == ConnectionStepState.inProgress
          ? ConnectionStepState.failed
          : p.technicianStep,
      errorMessage: message,
      recoveryAction: recovery,
    );
    notifyListeners();
  }

  Future<void> cancelConnecting() async {
    _isCancelling = true;
    await _relay.disconnect();
    _flow = SupportUiFlow.login;
    _connecting = const ConnectingProgress();
    notifyListeners();
  }

  Future<void> stopSessionByCustomer() async {
    if (_isStopping) return;
    _isStopping = true;
    notifyListeners();
    try {
      await _finishSession(SessionEndReason.customerEnded, notifyBackend: true);
    } finally {
      _isStopping = false;
      notifyListeners();
    }
  }

  Future<void> completeFinishedScreen() async {
    await _cleanupLocalSession();
    _code = '';
    _consentAccepted = false;
    _inlineError = null;
    _flow = networkProvider.info.wifiConnected
        ? SupportUiFlow.login
        : SupportUiFlow.wifiError;
    notifyListeners();
  }

  void _listenToRelayEvents() {
    _relayEventsSub?.cancel();
    _relayEventsSub = _relay.events.listen((event) {
      switch (event.type) {
        case RelayEventType.dataTransferred:
          _bytesUsed = event.bytesTransferred;
          notifyListeners();
        case RelayEventType.technicianEnded:
          unawaited(
            _finishSession(SessionEndReason.technicianEnded, notifyBackend: false),
          );
        case RelayEventType.sessionExpired:
          unawaited(
            _finishSession(SessionEndReason.expired, notifyBackend: false),
          );
        case RelayEventType.disconnected:
          unawaited(
            _finishSession(SessionEndReason.revoked, notifyBackend: true),
          );
        case RelayEventType.connected:
          _bytesUsed = event.bytesTransferred;
          notifyListeners();
      }
    });
  }

  void _startAuthoritativeTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final session = _activeSession;
      if (session == null) {
        timer.cancel();
        return;
      }
      final left = session.remainingSecondsFrom(DateTime.now().toUtc());
      if (left <= 0) {
        timer.cancel();
        unawaited(_finishSession(SessionEndReason.expired, notifyBackend: true));
      } else if (left != _remainingSeconds) {
        _remainingSeconds = left;
        notifyListeners();
      }
    });
  }

  Future<void> _finishSession(
    SessionEndReason reason, {
    required bool notifyBackend,
  }) async {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    final session = _activeSession;
    if (notifyBackend && session != null) {
      await _safeRevokeToken(session.appToken);
    }
    await _cleanupLocalSession();
    _endReason = reason;
    _flow = SupportUiFlow.finished;
    notifyListeners();
  }

  Future<void> _cleanupLocalSession() async {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    final sub = _relayEventsSub;
    _relayEventsSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    await _relay.disconnect();
    await networkBridge.stopForegroundService();
    await storage.clearSession();
    _activeSession = null;
    _remainingSeconds = 0;
    _bytesUsed = null;
  }

  Future<void> _safeRevokeToken(String appToken) async {
    try {
      await _api.endSession(appToken: appToken);
    } catch (_) {
      // Best-effort cleanup if already expired/revoked or offline.
    }
  }

  String _deviceLabel() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'Android Customer Phone';
      case TargetPlatform.iOS:
        return 'iPhone Customer App';
      default:
        return 'NetBuddy Customer App';
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _relayEventsSub?.cancel();
    super.dispose();
  }
}
