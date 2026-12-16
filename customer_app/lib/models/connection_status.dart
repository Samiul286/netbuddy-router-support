enum ConnectionStepState {
  pending,
  inProgress,
  success,
  failed,
}

enum SessionEndReason {
  customerEnded,
  technicianEnded,
  expired,
  revoked,
}

class ConnectingProgress {
  const ConnectingProgress({
    this.routerStep = ConnectionStepState.pending,
    this.internetStep = ConnectionStepState.pending,
    this.technicianStep = ConnectionStepState.pending,
    this.gatewayIp,
    this.errorMessage,
    this.recoveryAction,
  });

  final ConnectionStepState routerStep;
  final ConnectionStepState internetStep;
  final ConnectionStepState technicianStep;
  final String? gatewayIp;
  final String? errorMessage;
  final String? recoveryAction;

  bool get hasError => errorMessage != null;

  ConnectingProgress copyWith({
    ConnectionStepState? routerStep,
    ConnectionStepState? internetStep,
    ConnectionStepState? technicianStep,
    String? gatewayIp,
    String? errorMessage,
    String? recoveryAction,
    bool clearError = false,
  }) {
    return ConnectingProgress(
      routerStep: routerStep ?? this.routerStep,
      internetStep: internetStep ?? this.internetStep,
      technicianStep: technicianStep ?? this.technicianStep,
      gatewayIp: gatewayIp ?? this.gatewayIp,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      recoveryAction:
          clearError ? null : (recoveryAction ?? this.recoveryAction),
    );
  }
}
