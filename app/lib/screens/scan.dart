import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../api.dart';

/// Phone screen: scan the QR shown on the TV to log the TV in.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _controller = MobileScannerController();
  bool _done = false;
  String _msg = 'وجّه الكاميرا على الرمز الظاهر في التلفزيون';

  Future<void> _onDetect(BarcodeCapture cap) async {
    if (_done) return;
    for (final b in cap.barcodes) {
      final v = b.rawValue ?? '';
      if (!v.startsWith('hmvpn:pair:')) continue;
      _done = true;
      await _controller.stop();
      setState(() => _msg = 'جاري ربط التلفزيون...');
      try {
        await Api.i.pairApprove(v.substring('hmvpn:pair:'.length));
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تم ربط التلفزيون بنجاح ✅')));
        Navigator.of(context).pop();
      } catch (e) {
        setState(() {
          _msg = e.toString();
          _done = false;
        });
        await _controller.start();
      }
      return;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ربط التلفزيون')),
      body: Column(children: [
        Expanded(child: MobileScanner(controller: _controller, onDetect: _onDetect)),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(_msg, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        ),
      ]),
    );
  }
}
