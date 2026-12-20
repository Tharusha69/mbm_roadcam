import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/camera_screen.dart';
import 'settings.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await settings.load();
  await store.load();
  runApp(const RoadCamApp());
}

ThemeData _theme(Brightness b) {
  final accent = settings.accentFor(b);
  final dark = b == Brightness.dark;
  final base = ColorScheme.fromSeed(seedColor: accent, brightness: b);
  final scheme = base.copyWith(
    primary: accent,
    onPrimary: dark ? Colors.black : Colors.white,
    surface: dark ? const Color(0xFF121212) : const Color(0xFFFFFFFF),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xFF0B0B0B) : const Color(0xFFF2F4F3),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? const Color(0xFF0B0B0B) : const Color(0xFFF2F4F3),
      foregroundColor: dark ? Colors.white : const Color(0xFF0F1713),
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardTheme(
      color: dark ? const Color(0xFF161616) : Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

class RoadCamApp extends StatelessWidget {
  const RoadCamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => MaterialApp(
        title: 'Pro Road Cam',
        debugShowCheckedModeBanner: false,
        themeMode: settings.mode,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const CameraScreen(),
      ),
    );
  }
}
