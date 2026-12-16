enum SupportErrorKind {
  invalidCode,
  expiredCode,
  usedCode,
  revokedCode,
  wifiDisabled,
  wrongWifiNetwork,
  routerNotDetected,
  routerUnreachable,
  internetUnavailable,
  technicianNotConnected,
  relayUnavailable,
  consentDenied,
  sessionExpired,
  sessionRevoked,
  unexpectedRestart,
  connectionLost,
  backendUnavailable,
  unauthorizedRouterAccess,
  unknown,
}

class AppException implements Exception {
  const AppException(
    this.message, {
    this.kind = SupportErrorKind.unknown,
    this.statusCode,
    this.recoveryAction,
  });

  final String message;
  final SupportErrorKind kind;
  final int? statusCode;
  final String? recoveryAction;

  @override
  String toString() => message;
}

AppException mapBackendError(int? statusCode, String? rawMessage) {
  final msg = (rawMessage ?? '').trim();
  final lower = msg.toLowerCase();

  if (statusCode == 409 || lower.contains('already been redeemed')) {
    return AppException(
      'This 6-digit support code has already been used.',
      kind: SupportErrorKind.usedCode,
      statusCode: statusCode,
      recoveryAction: 'Request a new single-use support code from your ISP.',
    );
  }
  if (statusCode == 410 || lower.contains('expired')) {
    return AppException(
      msg.isNotEmpty ? msg : 'This support code has expired.',
      kind: SupportErrorKind.expiredCode,
      statusCode: statusCode,
      recoveryAction: 'Ask your ISP technician for a fresh 6-digit code.',
    );
  }
  if (statusCode == 403 || lower.contains('consent')) {
    return AppException(
      msg.isNotEmpty ? msg : 'Customer consent is required to continue.',
      kind: SupportErrorKind.consentDenied,
      statusCode: statusCode,
      recoveryAction: 'Confirm consent to start the remote support session.',
    );
  }
  if (statusCode == 401 || lower.contains('revoked')) {
    return AppException(
      'This support session was revoked or is no longer authorized.',
      kind: SupportErrorKind.sessionRevoked,
      statusCode: statusCode,
      recoveryAction: 'Start a new support session if you still need help.',
    );
  }
  if (statusCode == 400 && lower.contains('6-digit')) {
    return AppException(
      'Please enter a valid 6-digit numeric support code.',
      kind: SupportErrorKind.invalidCode,
      statusCode: statusCode,
      recoveryAction: 'Check the 6-digit code provided by your ISP technician.',
    );
  }
  if (statusCode == 400 && lower.contains('invalid')) {
    return AppException(
      'Support code is invalid, already used, or expired.',
      kind: SupportErrorKind.invalidCode,
      statusCode: statusCode,
      recoveryAction: 'Verify the 6 digits or request a new code from your ISP.',
    );
  }
  if (statusCode == 400 && lower.contains('gateway')) {
    return AppException(
      'The detected router address is not a permitted private gateway.',
      kind: SupportErrorKind.unauthorizedRouterAccess,
      statusCode: statusCode,
      recoveryAction: 'Connect to your home Wi-Fi router and try again.',
    );
  }
  if (statusCode != null && statusCode >= 500) {
    return AppException(
      'Support server is temporarily unavailable ($statusCode).',
      kind: SupportErrorKind.backendUnavailable,
      statusCode: statusCode,
      recoveryAction: 'Wait a moment and tap Retry.',
    );
  }

  return AppException(
    msg.isNotEmpty ? msg : 'Unable to complete the request.',
    kind: SupportErrorKind.unknown,
    statusCode: statusCode,
  );
}
