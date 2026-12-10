import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../api.dart';
import '../models.dart';

/// Peran staf, sama dengan User::ROLES di server.
enum StaffRole {
  admin,
  gate,
  security;

  static StaffRole parse(String? value) => switch (value) {
    'petugas' => StaffRole.gate,
    'security' => StaffRole.security,
    _ => StaffRole.admin,
  };

  bool get canScan => this != StaffRole.security;
  bool get canHandleReports => this != StaffRole.gate;
}

class StaffUser {
  const StaffUser({required this.name, required this.email, required this.role, required this.roleLabel});

  factory StaffUser.fromJson(Map<String, dynamic> json) => StaffUser(
    name: json['name'] as String,
    email: json['email'] as String,
    role: StaffRole.parse(json['role'] as String?),
    roleLabel: json['role_label'] as String? ?? '',
  );

  final String name;
  final String email;
  final StaffRole role;
  final String roleLabel;
}

/// Hasil pindai di gerbang. [reservation] kosong jika QR ditolak.
class GateResult {
  const GateResult.accepted(this.message, Reservation this.reservation) : accepted = true;
  const GateResult.rejected(this.message) : accepted = false, reservation = null;

  final bool accepted;
  final String message;
  final Reservation? reservation;
}

/// Laporan pengunjung seperti yang dilihat security: lengkap dengan plat dan lokasi.
class StaffReport {
  const StaffReport({
    required this.id,
    required this.type,
    required this.typeLabel,
    required this.status,
    required this.statusLabel,
    required this.slot,
    required this.floor,
    required this.reporterPlate,
    required this.reporterName,
    required this.createdAt,
    this.note,
    this.replacementSlot,
    this.handler,
  });

  factory StaffReport.fromJson(Map<String, dynamic> json) => StaffReport(
    id: json['id'] as int,
    type: json['type'] as String,
    typeLabel: json['type_label'] as String,
    status: json['status'] as String,
    statusLabel: json['status_label'] as String,
    slot: json['slot'] as String,
    floor: json['floor'] as String,
    reporterPlate: json['reporter_plate'] as String,
    reporterName: json['reporter_name'] as String,
    createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
    note: json['note'] as String?,
    replacementSlot: json['replacement_slot'] as String?,
    handler: json['handler'] as String?,
  );

  final int id;
  final String type;
  final String typeLabel;

  /// new, handling, atau done.
  final String status;
  final String statusLabel;
  final String slot;
  final String floor;
  final String reporterPlate;
  final String reporterName;
  final DateTime createdAt;
  final String? note;
  final String? replacementSlot;
  final String? handler;

  bool get isNew => status == 'new';
  bool get isHandling => status == 'handling';
}

class StaffReports {
  const StaffReports({required this.open, required this.done});

  final List<StaffReport> open;
  final List<StaffReport> done;
}

/// Tempat menyimpan token staf. Di HP memakai penyimpanan terenkripsi.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String? token);
}

class SecureTokenStore implements TokenStore {
  static const _key = 'staff_token';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String? token) =>
      token == null ? _storage.delete(key: _key) : _storage.write(key: _key, value: token);
}

class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this._token]);

  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String? token) async => _token = token;
}

/// Sesi berakhir (token dicabut atau kedaluwarsa): kembali ke layar masuk.
class StaffSessionExpired implements Exception {
  @override
  String toString() => 'Sesi staf berakhir. Silakan masuk lagi.';
}

/// API khusus staf (petugas gerbang dan security). Memakai token bearer.
class StaffApi {
  StaffApi(this._api, this.tokens);

  final ParkirApi _api;
  final TokenStore tokens;
  String? _token;

  http.Client get _client => _api.client;

  /// Masuk memakai token tersimpan. Null jika belum pernah masuk atau sesinya habis.
  Future<StaffUser?> restore() async {
    _token = await tokens.read();
    if (_token == null) return null;
    try {
      return StaffUser.fromJson(await _send('GET', '/api/staff/me') as Map<String, dynamic>);
    } on StaffSessionExpired {
      return null;
    }
  }

  Future<StaffUser> login(String email, String password) async {
    final data = await _send(
      'POST',
      '/api/staff/login',
      body: {'email': email.trim(), 'password': password},
    ) as Map<String, dynamic>;
    _token = data['token'] as String;
    await tokens.write(_token);
    return StaffUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<void> logout() async {
    try {
      await _send('POST', '/api/staff/logout');
    } catch (_) {
      // Tetap keluar di HP walau server tidak terjangkau.
    }
    _token = null;
    await tokens.write(null);
  }

  /// [direction]: 'masuk' atau 'keluar'.
  Future<GateResult> scan(String code, String direction) async {
    final response = await _request('POST', '/api/staff/gate/scan', body: {'code': code, 'direction': direction});
    final json = _decode(response);
    if (response.statusCode == 409) return GateResult.rejected(json['message'] as String);
    _check(response, json);
    return GateResult.accepted(json['message'] as String, Reservation.fromJson(json['data'] as Map<String, dynamic>));
  }

  Future<StaffReports> reports() async {
    final data = await _send('GET', '/api/staff/reports') as Map<String, dynamic>;
    List<StaffReport> list(String key) =>
        (data[key] as List<dynamic>).map((r) => StaffReport.fromJson(r as Map<String, dynamic>)).toList();
    return StaffReports(open: list('open'), done: list('done'));
  }

  Future<StaffReport> handle(int reportId) async =>
      StaffReport.fromJson(await _send('POST', '/api/staff/reports/$reportId/handle') as Map<String, dynamic>);

  Future<StaffReport> resolve(int reportId) async =>
      StaffReport.fromJson(await _send('POST', '/api/staff/reports/$reportId/resolve') as Map<String, dynamic>);

  Future<Object?> _send(String method, String path, {Map<String, Object?>? body}) async {
    final response = await _request(method, path, body: body);
    final json = _decode(response);
    _check(response, json);
    return json['data'];
  }

  Future<http.Response> _request(String method, String path, {Map<String, Object?>? body}) {
    final uri = Uri.parse('${_api.baseUrl}$path');
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (_token != null) 'Authorization': 'Bearer $_token',
    };
    return method == 'GET'
        ? _client.get(uri, headers: headers)
        : _client.post(uri, headers: headers, body: jsonEncode(body ?? const {}));
  }

  Map<String, dynamic> _decode(http.Response response) {
    if (response.body.isEmpty) return {};
    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException {
      return {};
    }
  }

  void _check(http.Response response, Map<String, dynamic> json) {
    if (response.statusCode == 401) throw StaffSessionExpired();
    if (response.statusCode >= 400) {
      final errors = json['errors'] as Map<String, dynamic>?;
      final first = errors?.values.whereType<List<dynamic>>().firstOrNull?.firstOrNull;
      throw ApiException((first ?? json['message'] ?? 'Server membalas ${response.statusCode}').toString());
    }
  }
}
