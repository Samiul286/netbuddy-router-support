class RedeemResponse {
  const RedeemResponse({
    required this.sessionId,
    required this.appToken,
    required this.consentRequired,
    required this.activeSessionLimitSeconds,
  });

  final String sessionId;
  final String appToken;
  final bool consentRequired;
  final int activeSessionLimitSeconds;

  factory RedeemResponse.fromJson(Map<String, dynamic> json) {
    return RedeemResponse(
      sessionId: json['sessionId'] as String? ?? '',
      appToken: json['appToken'] as String? ?? '',
      consentRequired: json['consentRequired'] as bool? ?? true,
      activeSessionLimitSeconds:
          (json['activeSessionLimitSeconds'] as num?)?.toInt() ?? 1800,
    );
  }
}

class ConsentResponse {
  const ConsentResponse({
    required this.ok,
    required this.relayEnabled,
    required this.message,
    this.relayUrl,
    this.expiresAtIso,
  });

  final bool ok;
  final bool relayEnabled;
  final String message;
  final String? relayUrl;
  final String? expiresAtIso;

  factory ConsentResponse.fromJson(Map<String, dynamic> json) {
    return ConsentResponse(
      ok: json['ok'] as bool? ?? false,
      relayEnabled: json['relayEnabled'] as bool? ?? false,
      message: json['message'] as String? ?? 'Consent recorded.',
      relayUrl: json['relayUrl'] as String?,
      expiresAtIso: json['expiresAt'] as String?,
    );
  }
}

class PersistedSession {
  const PersistedSession({
    required this.sessionId,
    required this.appToken,
    required this.gatewayIp,
    required this.expiresAtIso,
    required this.relayEnabled,
    this.relayUrl,
  });

  final String sessionId;
  final String appToken;
  final String gatewayIp;
  final String expiresAtIso;
  final bool relayEnabled;
  final String? relayUrl;

  DateTime? get expiresAt => DateTime.tryParse(expiresAtIso)?.toUtc();

  int remainingSecondsFrom(DateTime nowUtc) {
    final expiry = expiresAt;
    if (expiry == null) return 0;
    final diff = expiry.difference(nowUtc).inSeconds;
    return diff > 0 ? diff : 0;
  }

  Map<String, dynamic> toJson() {
    return {
      'sessionId': sessionId,
      'appToken': appToken,
      'gatewayIp': gatewayIp,
      'expiresAtIso': expiresAtIso,
      'relayEnabled': relayEnabled,
      if (relayUrl != null) 'relayUrl': relayUrl,
    };
  }

  factory PersistedSession.fromJson(Map<String, dynamic> json) {
    return PersistedSession(
      sessionId: json['sessionId'] as String? ?? '',
      appToken: json['appToken'] as String? ?? '',
      gatewayIp: json['gatewayIp'] as String? ?? '',
      expiresAtIso: json['expiresAtIso'] as String? ?? '',
      relayEnabled: json['relayEnabled'] as bool? ?? false,
      relayUrl: json['relayUrl'] as String?,
    );
  }
}

bool isValidPrivateRouterIp(String input) {
  final parts = input.trim().split('.');
  if (parts.length != 4) return false;
  final octets = <int>[];
  for (final part in parts) {
    if (part.isEmpty || (part.length > 1 && part.startsWith('0'))) {
      return false;
    }
    final value = int.tryParse(part);
    if (value == null || value < 0 || value > 255) return false;
    octets.add(value);
  }
  final a = octets[0];
  final b = octets[1];
  return a == 10 ||
      (a == 192 && b == 168) ||
      (a == 172 && b >= 16 && b <= 31);
}
