import 'package:flutter/foundation.dart';

enum AICoachConnectionStatus {
  setupRequired,
  connecting,
  liveProxy,
  localDemo,
  localFallback,
  authenticationRequired,
}

class GeminiConfig {
  /// Base URL for server-side Cloud Function proxy endpoint (recommended secure architecture).
  /// Example: https://us-central1-athleteiq-app-b829f.cloudfunctions.net/aiCoachProxy
  static String proxyEndpoint = const String.fromEnvironment(
    'GEMINI_PROXY_ENDPOINT',
    defaultValue: '',
  );

  /// A configured endpoint is not treated as connected until an authenticated
  /// proxy request has completed successfully.
  static final ValueNotifier<AICoachConnectionStatus> connectionStatus =
      ValueNotifier<AICoachConnectionStatus>(
        AICoachConnectionStatus.setupRequired,
      );

  /// Check whether the secure server-side Cloud Function proxy is configured.
  static bool get isConfigured {
    return proxyEndpoint.isNotEmpty;
  }

  static bool get isLiveProxyConnected =>
      connectionStatus.value == AICoachConnectionStatus.liveProxy;

  static void setConnectionStatus(AICoachConnectionStatus status) {
    connectionStatus.value = status;
  }

  /// Get status description for UI
  static String get statusDescription {
    switch (connectionStatus.value) {
      case AICoachConnectionStatus.connecting:
        return 'Connecting to secure AI Coach service…';
      case AICoachConnectionStatus.liveProxy:
        return 'Connected via Secure Firebase Cloud Function Proxy';
      case AICoachConnectionStatus.localDemo:
        return 'Demo Mode: local contextual coaching';
      case AICoachConnectionStatus.localFallback:
        return 'Live AI unavailable: showing local contextual coaching';
      case AICoachConnectionStatus.authenticationRequired:
        return 'Sign in again to use live AI: showing local coaching';
      case AICoachConnectionStatus.setupRequired:
        return 'Setup Required: Gemini API Proxy / Secret Key not configured';
    }
  }

  /// Log configuration status without leaking key bytes
  static void logStatus() {
    if (kDebugMode) {
      debugPrint('[GeminiConfig] Status: $statusDescription');
      debugPrint(
        '[GeminiConfig] Proxy Endpoint Present: ${proxyEndpoint.isNotEmpty}',
      );
    }
  }
}
