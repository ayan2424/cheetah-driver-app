import 'package:flutter/material.dart';

class AppColors {
  // Dark Theme Palette
  static const Color background = Color(0xFF09090b);
  static const Color cardBg = Color(0xFF121216);
  static const Color cardBorder = Color(0x14FFFFFF);
  static const Color primary = Color(0xFFFF4D00);
  static const Color primaryLight = Color(0xFFFF7700);
  static const Color accentGreen = Color(0xFF10b981);
  static const Color accentBlue = Color(0xFF3b82f6);
  static const Color accentGold = Color(0xFFf59e0b);
  static const Color textMain = Color(0xFFf4f4f5);
  static const Color textMuted = Color(0xFFa1a1aa);
}

class AppColorsLight {
  // Light Theme Palette
  static const Color background = Color(0xFFf4f4f6);
  static const Color cardBg = Color(0xFFffffff);
  static const Color cardBorder = Color(0xFFe4e4e7);
  static const Color primary = Color(0xFFFF4D00);
  static const Color primaryLight = Color(0xFFFF7700);
  static const Color accentGreen = Color(0xFF059669);
  static const Color accentBlue = Color(0xFF2563eb);
  static const Color accentGold = Color(0xFFd97706);
  static const Color textMain = Color(0xFF09090b);
  static const Color textMuted = Color(0xFF71717a);
}

class AppConstants {
  // The buyer MUST point the app at their own Cheetah server at build time:
  //   flutter build apk --release --dart-define=BASE_URL=https://courier.your-company.com
  // The default below is a non-routable placeholder on purpose: an
  // unconfigured build must never send driver credentials, GPS or POD
  // evidence to the vendor's demo server. See SETUP.md in this folder.
  static const String _envBaseUrl = String.fromEnvironment(
    'BASE_URL',
    defaultValue: 'https://your-domain.example',
  );

  /// White-label branding, overridable at build time so a buyer does not
  /// have to edit Dart source to rebrand the app:
  ///   --dart-define=APP_NAME="Acme Driver" --dart-define=COMPANY_NAME="Acme Courier"
  static const String appName = String.fromEnvironment(
    'APP_NAME',
    defaultValue: 'Cheetah Driver',
  );
  static const String companyName = String.fromEnvironment(
    'COMPANY_NAME',
    defaultValue: 'Cheetah Courier',
  );

  /// Country calling code (digits only, e.g. '92') used to turn local
  /// receiver numbers (03xx…) into WhatsApp-ready international format.
  /// Set with --dart-define=DEFAULT_COUNTRY_CODE=92. Empty = numbers
  /// must already be stored in international format.
  static const String defaultCountryCode = String.fromEnvironment(
    'DEFAULT_COUNTRY_CODE',
    defaultValue: '',
  );

  /// Keep in sync with `version:` in pubspec.yaml.
  static const String appVersion = '1.2.0';

  /// True only when a real HTTPS server was supplied via
  /// --dart-define=BASE_URL. Plain HTTP is rejected (except localhost for
  /// development) so driver credentials, tokens, GPS and POD evidence are
  /// never sent in clear text to a buyer server that forgot TLS.
  static bool get isServerConfigured {
    if (_envBaseUrl.contains('your-domain.example')) return false;
    final uri = Uri.tryParse(_envBaseUrl);
    if (uri == null || uri.host.isEmpty) return false;
    if (uri.scheme == 'https') return true;
    return uri.scheme == 'http' &&
        (uri.host == 'localhost' || uri.host == '127.0.0.1');
  }

  /// Human-readable reason the build cannot talk to a server yet, or null
  /// when [isServerConfigured] is true. Shown on the login screen instead
  /// of a generic network error.
  static String? get serverConfigError {
    if (isServerConfigured) return null;
    if (_envBaseUrl.contains('your-domain.example')) {
      return 'This build is not connected to a server yet. '
          'Rebuild with --dart-define=BASE_URL=https://your-server-domain '
          '(see SETUP.md).';
    }
    return 'BASE_URL must be an https:// address so credentials and '
        'delivery data stay encrypted. Rebuild with an HTTPS server URL.';
  }

  /// Normalized base domain URL with guaranteed trailing slash
  static String get baseUrl =>
      _envBaseUrl.endsWith('/') ? _envBaseUrl : '$_envBaseUrl/';
  static String get apiUrl => '${baseUrl}api/v1/driver/';
  static String get pickerApiUrl => '${baseUrl}api/v1/picker/';
}

class AppRoutes {
  static const String SPLASH = '/splash';
  static const String LOGIN = '/login';
  static const String HOME = '/home';
}
