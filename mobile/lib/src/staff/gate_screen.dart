import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../app_scope.dart';
import '../status_colors.dart';
import 'staff_api.dart';

/// Membuat tampilan kamera yang memanggil [onCode] tiap kali QR terbaca.
typedef ScannerBuilder = Widget Function(BuildContext context, ValueChanged<String> onCode);

/// Mode petugas gerbang: pilih masuk/keluar, arahkan kamera ke QR tiket,
/// lalu buka palang hanya jika hasilnya hijau.
class GateScanPanel extends StatefulWidget {
  const GateScanPanel({super.key, required this.onSessionExpired});

  final VoidCallback onSessionExpired;

  /// Diganti di tes karena kamera tidak ada di sana.
  @visibleForTesting
  static ScannerBuilder scannerBuilder = _cameraScanner;

  @override
  State<GateScanPanel> createState() => _GateScanPanelState();
}

Widget _cameraScanner(BuildContext context, ValueChanged<String> onCode) => MobileScanner(
  onDetect: (capture) {
    final value = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    if (value != null) onCode(value);
  },
  errorBuilder: (context, error) => ColoredBox(
    color: Colors.black,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          error.errorCode == MobileScannerErrorCode.permissionDenied
              ? 'Izin kamera ditolak. Aktifkan di Pengaturan, atau ketik kodenya di bawah.'
              : 'Kamera tidak bisa dibuka. Ketik kode di bawah.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white),
        ),
      ),
    ),
  ),
);

class _GateScanPanelState extends State<GateScanPanel> {
  final _manual = TextEditingController();
  String _direction = 'masuk';
  bool _busy = false;
  GateResult? _result;

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  Future<void> _scan(String code) async {
    code = code.trim();
    // Kamera membaca QR berkali-kali per detik: abaikan selama hasil masih tampil.
    if (code.isEmpty || _busy || _result != null) return;
    setState(() => _busy = true);
    try {
      final result = await AppScope.of(context).staff.scan(code, _direction);
      HapticFeedback.mediumImpact();
      if (mounted) setState(() => _result = result);
    } on StaffSessionExpired {
      widget.onSessionExpired();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal menghubungi server: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _next() {
    _manual.clear();
    setState(() => _result = null);
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    if (result != null) return _ResultView(result: result, direction: _direction, onNext: _next);

    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'masuk', icon: Icon(Icons.login), label: Text('Gerbang masuk')),
            ButtonSegment(value: 'keluar', icon: Icon(Icons.logout), label: Text('Gerbang keluar')),
          ],
          selected: {_direction},
          onSelectionChanged: (s) => setState(() => _direction = s.first),
        ),
        const SizedBox(height: 16),
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                GateScanPanel.scannerBuilder(context, _scan),
                // Bingkai bidik; tidak menangkap sentuhan.
                IgnorePointer(
                  child: Center(
                    child: FractionallySizedBox(
                      widthFactor: 0.65,
                      heightFactor: 0.65,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white, width: 3),
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_busy)
                  const ColoredBox(
                    color: Colors.black45,
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Arahkan kamera ke QR di tiket pengunjung.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        Text('QR tidak terbaca?', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _manual,
                textCapitalization: TextCapitalization.characters,
                onSubmitted: _scan,
                decoration: const InputDecoration(
                  labelText: 'Ketik kode reservasi',
                  hintText: 'RSV…',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: _busy ? null : () => _scan(_manual.text),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
              child: const Text('Cek'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Layar hasil: hijau = buka palang, merah = jangan buka. Warna selalu
/// ditemani ikon dan teks supaya tetap jelas tanpa membedakan warna.
class _ResultView extends StatelessWidget {
  const _ResultView({required this.result, required this.direction, required this.onNext});

  final GateResult result;
  final String direction;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ok = result.accepted;
    final color = ok ? availableColor : occupiedColor;
    final r = result.reservation;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              Icon(ok ? Icons.check_circle : Icons.cancel, color: Colors.white, size: 72),
              const SizedBox(height: 8),
              Text(
                ok ? 'QR valid' : 'QR ditolak',
                style: theme.textTheme.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                ok ? (direction == 'masuk' ? 'Buka palang masuk' : 'Buka palang keluar') : 'Jangan buka palang',
                style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (r != null)
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Plat nomor'),
                  trailing: Text(r.plateNumber, style: theme.textTheme.titleMedium),
                ),
                ListTile(title: const Text('Slot'), trailing: Text('${r.slotCode} · ${r.floorName}')),
                if (r.parkingFee != null && direction == 'keluar')
                  ListTile(
                    title: const Text('Biaya parkir'),
                    trailing: Text(formatRupiah(r.parkingFee!), style: theme.textTheme.titleMedium),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(result.message, style: theme.textTheme.bodyMedium),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onNext,
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Pindai berikutnya'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
      ],
    );
  }
}
