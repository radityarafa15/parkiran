import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parkiran/main.dart';
import 'package:parkiran/src/api.dart';
import 'package:parkiran/src/staff/gate_screen.dart';
import 'package:parkiran/src/staff/staff_api.dart';

import 'reservation_test.dart' show reservationJson;

Map<String, Object?> user(String role, String label) => {
  'name': role == 'security' ? 'Pak Budi' : 'Sari',
  'email': '$role@mall.test',
  'role': role,
  'role_label': label,
};

Map<String, Object?> report(String status, String label) => {
  'id': 7,
  'type': 'blocked',
  'type_label': 'Slot terhalang barang',
  'note': 'Ada troli',
  'status': status,
  'status_label': label,
  'replacement_slot': null,
  'created_at': DateTime.now().toUtc().toIso8601String(),
  'slot': 'P1-A001',
  'floor': 'Lantai P1',
  'zone': 'A',
  'reporter_plate': 'B 1234 XYZ',
  'reporter_name': 'Rafa',
  'reservation_code': 'RSVABCD2345',
  'handler': status == 'new' ? null : 'Pak Budi',
  'handled_at': null,
  'resolved_at': null,
};

void main() {
  late List<http.Request> requests;
  late String reportStatus;
  var scans = 0;

  setUp(() {
    requests = [];
    reportStatus = 'new';
    scans = 0;
    // Kamera diganti tombol: menekannya sama dengan QR tiket terbaca.
    GateScanPanel.scannerBuilder = (context, onCode) => Center(
      child: ElevatedButton(onPressed: () => onCode('RSVABCD2345'), child: const Text('QR terbaca')),
    );
  });

  ParkirApi api() => ParkirApi(
    'http://parkir.test',
    client: MockClient((request) async {
      requests.add(request);
      final authed = request.headers['Authorization'] == 'Bearer tok';
      Object? body;
      var status = 200;
      switch (request.url.path) {
        case '/api/realtime':
          body = {
            'data': {'key': null, 'host': 'localhost', 'port': 8080, 'scheme': 'http'},
          };
        case '/api/floors':
          body = {'data': []};
        case '/api/staff/login':
          final data = jsonDecode(request.body) as Map<String, dynamic>;
          if (data['password'] != 'password') {
            (status, body) = (422, {'message': 'Email atau kata sandi salah.'});
          } else {
            body = {
              'data': {'token': 'tok', 'user': user('petugas', 'Petugas gerbang')},
            };
          }
        case '/api/staff/me':
          (status, body) = authed ? (200, {'data': user('security', 'Security')}) : (401, {'message': 'Sesi habis'});
        case '/api/staff/logout':
          body = {'data': null};
        case '/api/staff/gate/scan':
          if (++scans == 1) {
            body = {
              'message': 'Silakan masuk. B 1234 XYZ menuju slot P1-A001 (Lantai P1).',
              'data': reservationJson('parked', label: 'Sedang parkir'),
            };
          } else {
            (status, body) = (409, {'message': 'QR sudah dipakai: masuk pukul 10:15 WIB. Jangan buka palang.'});
          }
        case '/api/staff/reports':
          body = {
            'data': {
              'open': [
                if (reportStatus != 'done') report(reportStatus, reportStatus == 'new' ? 'Baru' : 'Sedang ditangani'),
              ],
              'done': [if (reportStatus == 'done') report('done', 'Selesai')],
            },
          };
        case '/api/staff/reports/7/handle':
          reportStatus = 'handling';
          body = {'data': report('handling', 'Sedang ditangani')};
        case '/api/staff/reports/7/resolve':
          reportStatus = 'done';
          body = {'data': report('done', 'Selesai')};
        default:
          status = 404;
      }
      return http.Response(jsonEncode(body ?? {}), status);
    }),
  );

  Future<void> openStaffMode(WidgetTester tester, TokenStore tokens) async {
    await tester.pumpWidget(ParkiranApp(api: api(), tokenStore: tokens));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu lain'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Masuk sebagai staf'));
    await tester.pumpAndSettle();
  }

  testWidgets('gate officer logs in, scans a valid QR, then a reused one is rejected', (tester) async {
    final tokens = MemoryTokenStore();
    await openStaffMode(tester, tokens);

    expect(find.text('Masuk staf'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'petugas@mall.test');
    await tester.enterText(find.widgetWithText(TextField, 'Kata sandi'), 'salah');
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();
    expect(find.text('Email atau kata sandi salah.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Kata sandi'), 'password');
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();
    expect(await tokens.read(), 'tok');

    // Petugas hanya punya layar gerbang, tanpa tab laporan.
    expect(find.text('Pindai QR gerbang'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('QR terbaca'));
    await tester.pumpAndSettle();
    expect(find.text('QR valid'), findsOneWidget);
    expect(find.text('Buka palang masuk'), findsOneWidget);
    expect(find.text('B 1234 XYZ'), findsOneWidget);
    final scan = requests.lastWhere((r) => r.url.path == '/api/staff/gate/scan');
    expect(scan.headers['Authorization'], 'Bearer tok');
    expect(jsonDecode(scan.body), {'code': 'RSVABCD2345', 'direction': 'masuk'});

    await tester.tap(find.text('Pindai berikutnya'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('QR terbaca'));
    await tester.pumpAndSettle();
    expect(find.text('QR ditolak'), findsOneWidget);
    expect(find.text('Jangan buka palang'), findsOneWidget);
    expect(find.textContaining('QR sudah dipakai'), findsOneWidget);
  });

  testWidgets('security reopens the app, handles a report, then marks it done', (tester) async {
    final tokens = MemoryTokenStore('tok');
    await openStaffMode(tester, tokens);

    // Token tersimpan dipakai lagi: langsung ke laporan, tanpa layar masuk.
    expect(find.text('Laporan masuk'), findsOneWidget);
    expect(find.text('P1-A001 · Lantai P1'), findsOneWidget);
    expect(find.text('Baru'), findsOneWidget);
    expect(find.textContaining('B 1234 XYZ'), findsOneWidget);

    await tester.tap(find.text('Tangani'));
    await tester.pumpAndSettle();
    expect(find.text('Sedang ditangani'), findsOneWidget);
    expect(find.text('Ditangani Pak Budi'), findsOneWidget);

    await tester.tap(find.text('Tandai selesai'));
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada laporan yang menunggu.'), findsOneWidget);
    expect(find.text('Selesai'), findsOneWidget);

    await tester.tap(find.byTooltip('Akun staf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keluar'));
    await tester.pumpAndSettle();
    expect(find.text('Masuk staf'), findsOneWidget);
    expect(await tokens.read(), isNull);
    expect(requests.any((r) => r.url.path == '/api/staff/logout'), isTrue);

    // Hentikan timer refresh berkala sebelum tes selesai.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an expired saved token falls back to the login screen', (tester) async {
    await openStaffMode(tester, MemoryTokenStore('kedaluwarsa'));
    expect(find.text('Masuk staf'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
