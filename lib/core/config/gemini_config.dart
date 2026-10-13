import 'package:flutter/foundation.dart';

class GeminiConfig {
  /// Base URL for server-side Cloud Function proxy endpoint (recommended secure architecture).
  /// Example: https://us-central1-athleteiq-app-b829f.cloudfunctions.net/aiCoachProxy
  static String proxyEndpoint = const String.fromEnvironment(
    'GEMINI_PROXY_ENDPOINT',
    defaultValue: '',
  );

  /// Direct API key for testing environment (only via --dart-define, never hardcoded).
  static String directApiKey = const String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );

  /// Model name to use
  static const String modelName = 'gemini-1.5-flash';

  /// Check whether Gemini API or Cloud Function Proxy is configured
  static bool get isConfigured {
    return proxyEndpoint.isNotEmpty || directApiKey.isNotEmpty;
  }

  /// Get status description for UI
  static String get statusDescription {
    if (proxyEndpoint.isNotEmpty) {
      return 'Connected via Secure Firebase Cloud Function Proxy';
    } else if (directApiKey.isNotEmpty) {
      return 'Connected via Direct Gemini API Key';
    } else {
      return 'Setup Required: Gemini API Proxy / Secret Key not configured';
    }
  }

  /// Log configuration status without leaking key bytes
  static void logStatus() {
    if (kDebugMode) {
      debugPrint('[GeminiConfig] Status: $statusDescription');
      debugPrint('[GeminiConfig] Proxy Endpoint Present: ${proxyEndpoint.isNotEmpty}');
      debugPrint('[GeminiConfig] Direct Key Present: ${directApiKey.isNotEmpty}');
    }
  }
}
