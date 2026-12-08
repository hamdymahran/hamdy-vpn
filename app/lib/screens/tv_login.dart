import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../api.dart';
import '../main.dart';
import 'home.dart';
import 'login.dart';

/// TV login: shows a QR code that the phone app scans (like Symlex).
class TvLoginScreen extends StatefulWidget {
  const TvLoginScreen({super.key});
  @override
  State<TvLoginScreen> createState() => _TvLoginScreenState();
}

class _TvLoginScreenState extends State<TvLoginScreen> {
  String? _code;
  String? _error;
  Timer? _poll;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    _newCode();
  }

  Future<void> _newCode() async {
    _poll?.cancel();
    _refresh?.cancel();
    setState(() {
      _code = null;
      _error = null;
    });
    try {
      final code = await Api.i.pairStart();
      if (!mounted) return;
      setState(() => _code = code);
      _poll = Timer.periodic(const Duration(seconds: 3), (_) => _check());
      _refresh = Timer(const Duration(minutes: 4, seconds: 30), _newCode);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _check() async {
    final code = _code;
    if (code == null) return;
    try {
      if (await Api.i.pairPoll(code)) {
        _poll?.cancel();
        _refresh?.cancel();
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const HomeScreen()), (_) => false);
      }
    } on ApiException {
      _newCode(); // expired
    } catch (_) {}
  }

  @override
  void dispose() {
    _poll?.cancel();
    _refresh?.cancel();
    super.dispose();
  }

  Widget _step(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: Colors.white70),
          const SizedBox(width: 8),
          Flexible(child: Text(text, style: const TextStyle(color: Colors.white70))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(40),
        child: Row(children: [
          // Right side (RTL first): title + username login
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Logo(size: 56),
                const SizedBox(height: 32),
                const Text('تسجيل الدخول إلى حسابك',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  autofocus: true,
                  icon: const Icon(Icons.person_outline),
                  label: const Text('الدخول باسم المستخدم وكلمة المرور'),
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const LoginScreen())),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text('رمز جديد'),
                  onPressed: _newCode,
                ),
              ],
            ),
          ),
          const VerticalDivider(width: 60),
          // Left side: QR
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (_code != null)
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(12),
                  child: QrImageView(data: 'hmvpn:pair:$_code', size: 240),
                )
              else if (_error != null)
                Text(_error!, style: const TextStyle(color: Colors.redAccent))
              else
                const CircularProgressIndicator(),
              const SizedBox(height: 12),
              if (_code != null)
                Text(_code!,
                    style: const TextStyle(fontSize: 22, letterSpacing: 4, color: Colors.white54)),
              const SizedBox(height: 16),
              _step(Icons.phone_android, 'افتح تطبيق $appName على جوالك'),
              _step(Icons.tv, 'اضغط على «ربط التلفزيون»'),
              _step(Icons.qr_code_scanner, 'امسح الرمز المعروض على الشاشة'),
            ]),
          ),
        ]),
      ),
    );
  }
}
