import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Server address is set at build time:  --dart-define=API_BASE=https://vpn.example.com
const String apiBase = String.fromEnvironment('API_BASE', defaultValue: 'http://10.0.2.2:8000');
const String appName = 'HAMDY MAHRAN';
const String ownerName = 'Hamdy Mahran';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class VpnServer {
  final int id;
  final String name;
  final String country;
  VpnServer(this.id, this.name, this.country);

  String get flag {
    if (country.length != 2) return '🌐';
    return String.fromCharCodes(country.toUpperCase().codeUnits.map((c) => c + 127397));
  }
}

class Api {
  Api._();
  static final Api i = Api._();

  String? token;
  String? username;
  late String deviceId;
  bool isTv = false;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    token = p.getString('token');
    username = p.getString('username');
    deviceId = p.getString('device_id') ?? _randomId();
    await p.setString('device_id', deviceId);
    try {
      isTv = await const MethodChannel('hm/device').invokeMethod<bool>('isTv') ?? false;
    } catch (_) {
      isTv = false;
    }
  }

  String _randomId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  Future<void> _saveSession(String t, String u) async {
    token = t;
    username = u;
    final p = await SharedPreferences.getInstance();
    await p.setString('token', t);
    await p.setString('username', u);
  }

  Future<void> clearSession() async {
    try {
      await _post('/auth/logout', {});
    } catch (_) {}
    token = null;
    username = null;
    final p = await SharedPreferences.getInstance();
    await p.remove('token');
    await p.remove('username');
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  dynamic _decode(http.Response r) {
    final body = utf8.decode(r.bodyBytes);
    final data = body.isEmpty ? null : jsonDecode(body);
    if (r.statusCode >= 400) {
      final d = data is Map ? data['detail'] : null;
      throw ApiException(d is String ? d : 'حدث خطأ (${r.statusCode})');
    }
    return data;
  }

  Future<dynamic> _post(String path, Map body) async {
    try {
      final r = await http
          .post(Uri.parse('$apiBase$path'), headers: _headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
      return _decode(r);
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException('تعذر الاتصال بالسيرفر، تأكد من الإنترنت');
    }
  }

  Future<dynamic> _get(String path) async {
    try {
      final r = await http
          .get(Uri.parse('$apiBase$path'), headers: _headers)
          .timeout(const Duration(seconds: 15));
      return _decode(r);
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException('تعذر الاتصال بالسيرفر، تأكد من الإنترنت');
    }
  }

  Future<void> login(String user, String pass, {bool register = false}) async {
    final d = await _post(register ? '/auth/register' : '/auth/login', {
      'username': user,
      'password': pass,
      'device': isTv ? 'tv' : 'phone',
    });
    await _saveSession(d['token'], d['username']);
  }

  Future<List<VpnServer>> servers() async {
    final list = await _get('/servers') as List;
    return list.map((e) => VpnServer(e['id'], e['name'], e['country'] ?? '')).toList();
  }

  /// Returns {config, endpoint}
  Future<Map<String, dynamic>> connect(int serverId) async {
    final d = await _post('/connect', {'server_id': serverId, 'device_id': deviceId});
    return Map<String, dynamic>.from(d);
  }

  Future<String> pairStart() async {
    final d = await _post('/tv/pair/start', {});
    return d['code'];
  }

  /// Returns true when the phone approved and the TV is now logged in.
  Future<bool> pairPoll(String code) async {
    final d = await _get('/tv/pair/$code');
    if (d['status'] == 'approved') {
      await _saveSession(d['token'], d['username']);
      return true;
    }
    return false;
  }

  Future<void> pairApprove(String code) async {
    await _post('/tv/pair/$code/approve', {});
  }
}
