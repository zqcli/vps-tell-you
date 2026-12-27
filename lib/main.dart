import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import 'app.dart';
import 'connections/terminal_font.dart';
import 'finance/fx_rate_service.dart';
import 'providers/provider_directory.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Listed under Settings / About / Open-Source Components.
  registerTerminalFontLicense();
  runApp(
    LedgerApp(
      directory: ProviderDirectory.remote(),
      fxRateSource: HttpFxRateSource(),
      deviceLocales: PlatformDispatcher.instance.locales,
    ),
  );
}
