import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'screens/home.dart';
import 'screens/login.dart';
import 'screens/tv_login.dart';

const brand = Color(0xFFD32F2F);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.i.load();
  runApp(const HamdyVpnApp());
}

class HamdyVpnApp extends StatelessWidget {
  const HamdyVpnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      // The TV remote's centre (OK) button should press the focused button.
      shortcuts: {
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
      },
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: brand, brightness: Brightness.dark),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF111418),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: startScreen(),
    );
  }
}

Widget startScreen() {
  if (Api.i.token != null) return const HomeScreen();
  return Api.i.isTv ? const TvLoginScreen() : const LoginScreen();
}

/// Small logo used on several screens.
class Logo extends StatelessWidget {
  final double size;
  const Logo({super.key, this.size = 64});

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.shield, color: brand, size: size),
      const SizedBox(height: 8),
      Text(appName,
          style: TextStyle(fontSize: size / 2.6, fontWeight: FontWeight.bold, color: Colors.white)),
      const Text('VPN', style: TextStyle(color: brand, fontWeight: FontWeight.bold, letterSpacing: 6)),
    ]);
  }
}
