import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../main.dart';
import '../vpn.dart';
import 'scan.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<VpnServer> _servers = [];
  VpnServer? _selected;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    Vpn.i.init().catchError((_) {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await Api.i.servers();
      final p = await SharedPreferences.getInstance();
      final saved = p.getInt('server_id');
      setState(() {
        _servers = list;
        _selected = list.where((s) => s.id == saved).firstOrNull ?? list.firstOrNull;
      });
    } on ApiException catch (e) {
      if (e.message.contains('تسجيل الدخول')) return _logout();
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggle() async {
    final st = Vpn.i.state.value;
    try {
      if (st == VpnState.connected || st == VpnState.connecting) {
        await Vpn.i.stop();
        return;
      }
      final s = _selected;
      if (s == null) return;
      setState(() => _error = null);
      final d = await Api.i.connect(s.id);
      await Vpn.i.start(d['endpoint'], d['config']);
    } catch (e) {
      Vpn.i.state.value = VpnState.disconnected;
      setState(() => _error = e is ApiException ? e.message : 'تعذر الاتصال: $e');
    }
  }

  Future<void> _pickServer(VpnServer s) async {
    final wasOn = Vpn.i.state.value == VpnState.connected;
    setState(() => _selected = s);
    (await SharedPreferences.getInstance()).setInt('server_id', s.id);
    if (wasOn) {
      await Vpn.i.stop();
      await Future.delayed(const Duration(seconds: 1));
      await _toggle();
    }
  }

  Future<void> _logout() async {
    try {
      await Vpn.i.stop();
    } catch (_) {}
    await Api.i.clearSession();
    if (!mounted) return;
    Navigator.of(context)
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => startScreen()), (_) => false);
  }

  void _linkTv() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const ScanScreen()));

  Widget _connectButton(VpnState st) {
    final on = st == VpnState.connected;
    final busy = st == VpnState.connecting || st == VpnState.disconnecting;
    final color = on ? Colors.green : (busy ? Colors.orange : brand);
    final label = switch (st) {
      VpnState.connected => 'متصل',
      VpnState.connecting => 'جاري الاتصال...',
      VpnState.disconnecting => 'جاري الفصل...',
      VpnState.disconnected => 'اضغط للاتصال',
    };
    return Column(children: [
      SizedBox(
        width: 170,
        height: 170,
        child: ElevatedButton(
          autofocus: true,
          onPressed: _selected == null ? null : _toggle,
          style: ElevatedButton.styleFrom(
            shape: const CircleBorder(),
            backgroundColor: color.withOpacity(0.15),
            side: BorderSide(color: color, width: 4),
          ),
          child: Icon(Icons.power_settings_new, size: 80, color: color),
        ),
      ),
      const SizedBox(height: 16),
      Text(label, style: TextStyle(fontSize: 22, color: color, fontWeight: FontWeight.bold)),
    ]);
  }

  Widget _serverList() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_servers.isEmpty) {
      return Center(
          child: TextButton(onPressed: _load, child: const Text('لا توجد سيرفرات — تحديث')));
    }
    return ListView(
      shrinkWrap: true,
      children: _servers
          .map((s) => Card(
                color: s.id == _selected?.id ? brand.withOpacity(0.25) : null,
                child: ListTile(
                  leading: Text(s.flag, style: const TextStyle(fontSize: 28)),
                  title: Text(s.name),
                  trailing: s.id == _selected?.id
                      ? const Icon(Icons.check_circle, color: Colors.green)
                      : null,
                  onTap: () => _pickServer(s),
                ),
              ))
          .toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tv = Api.i.isTv;
    final body = ValueListenableBuilder<VpnState>(
      valueListenable: Vpn.i.state,
      builder: (_, st, __) {
        final top = Column(mainAxisSize: MainAxisSize.min, children: [
          _connectButton(st),
          if (_selected != null) ...[
            const SizedBox(height: 8),
            Text('${_selected!.flag}  ${_selected!.name}',
                style: const TextStyle(fontSize: 18, color: Colors.white70)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!,
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
          ],
        ]);
        if (tv) {
          return Row(children: [
            Expanded(child: Center(child: top)),
            Expanded(
                child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('اختر الدولة', style: TextStyle(fontSize: 20)),
                const SizedBox(height: 12),
                Expanded(child: _serverList()),
              ]),
            )),
          ]);
        }
        return Column(children: [
          const SizedBox(height: 32),
          top,
          const SizedBox(height: 24),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('اختر الدولة', style: TextStyle(fontSize: 18))),
          ),
          Expanded(
              child: Padding(padding: const EdgeInsets.all(12), child: _serverList())),
        ]);
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          const Icon(Icons.shield, color: brand),
          const SizedBox(width: 8),
          Text(appName),
        ]),
        actions: [
          if (!tv)
            IconButton(
                tooltip: 'ربط التلفزيون', icon: const Icon(Icons.connected_tv), onPressed: _linkTv),
          IconButton(tooltip: 'تحديث', icon: const Icon(Icons.refresh), onPressed: _load),
          IconButton(tooltip: 'خروج', icon: const Icon(Icons.logout), onPressed: _logout),
        ],
      ),
      body: SafeArea(child: body),
    );
  }
}
