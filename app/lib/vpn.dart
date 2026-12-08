import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wireguard_flutter/wireguard_flutter.dart';

enum VpnState { disconnected, connecting, connected, disconnecting }

/// Thin wrapper around the WireGuard plugin.
class Vpn {
  Vpn._();
  static final Vpn i = Vpn._();

  final _wg = WireGuardFlutter.instance;
  final state = ValueNotifier<VpnState>(VpnState.disconnected);
  bool _ready = false;
  StreamSubscription? _sub;

  Future<void> init() async {
    if (_ready) return;
    await _wg.initialize(interfaceName: 'wg0');
    _sub = _wg.vpnStageSnapshot.listen((s) => state.value = _map(s.toString()));
    try {
      state.value = _map((await _wg.stage()).toString());
    } catch (_) {}
    _ready = true;
  }

  VpnState _map(String s) {
    final v = s.split('.').last.toLowerCase();
    if (v == 'connected') return VpnState.connected;
    if (v == 'disconnecting' || v == 'exiting') return VpnState.disconnecting;
    if (v == 'disconnected' || v == 'noconnection' || v == 'denied') return VpnState.disconnected;
    return VpnState.connecting; // preparing, authenticating, waitingConnection, ...
  }

  Future<void> start(String endpoint, String config) async {
    await init();
    state.value = VpnState.connecting;
    await _wg.startVpn(
      serverAddress: endpoint,
      wgQuickConfig: config,
      providerBundleIdentifier: 'com.hamdymahran.hamdy_vpn',
    );
  }

  Future<void> stop() async {
    await init();
    await _wg.stopVpn();
  }

  void dispose() => _sub?.cancel();
}
