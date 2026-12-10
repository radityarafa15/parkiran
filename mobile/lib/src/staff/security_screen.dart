import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../app_scope.dart';
import '../status_colors.dart';
import 'staff_api.dart';

/// Mode security: laporan pengunjung yang belum selesai di atas, yang baru
/// paling depan. Tangani lalu tandai selesai setelah dicek di lokasi.
class SecurityReportsPanel extends StatefulWidget {
  const SecurityReportsPanel({super.key, required this.onSessionExpired});

  final VoidCallback onSessionExpired;

  @override
  State<SecurityReportsPanel> createState() => _SecurityReportsPanelState();
}

class _SecurityReportsPanelState extends State<SecurityReportsPanel> {
  StaffReports? _reports;
  String? _error;
  final _busy = <int>{};
  Timer? _refresh;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_refresh != null) return;
    _load();
    // Laporan baru muncul sendiri tanpa perlu tarik ke bawah.
    _refresh = Timer.periodic(const Duration(seconds: 20), (_) => _load());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final reports = await AppScope.of(context).staff.reports();
      if (mounted) setState(() => (_reports = reports, _error = null));
    } on StaffSessionExpired {
      _refresh?.cancel();
      widget.onSessionExpired();
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat laporan. Tarik ke bawah untuk mencoba lagi.');
    }
  }

  Future<void> _act(StaffReport report, Future<StaffReport> Function(int id) action, String done) async {
    setState(() => _busy.add(report.id));
    try {
      await action(report.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      await _load();
    } on StaffSessionExpired {
      widget.onSessionExpired();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy.remove(report.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final reports = _reports;
    final staff = AppScope.of(context).staff;
    final theme = Theme.of(context);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!)),
          if (reports == null && _error == null) const Center(child: CircularProgressIndicator()),
          if (reports != null) ...[
            if (reports.open.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Column(
                  children: [
                    const Icon(Icons.verified_outlined, size: 48, color: availableColor),
                    const SizedBox(height: 8),
                    Text('Tidak ada laporan yang menunggu.', style: theme.textTheme.titleMedium),
                  ],
                ),
              ),
            for (final r in reports.open)
              _ReportCard(
                report: r,
                busy: _busy.contains(r.id),
                onHandle: () => _act(r, staff.handle, 'Laporan ${r.slot} sedang kamu tangani.'),
                onResolve: () => _act(r, staff.resolve, 'Laporan ${r.slot} ditandai selesai.'),
              ),
            if (reports.done.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Selesai', style: theme.textTheme.titleSmall),
              for (final r in reports.done)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check_circle_outline, color: availableColor),
                  title: Text('${r.slot} · ${r.typeLabel}'),
                  subtitle: Text('${r.reporterPlate}${r.handler != null ? ' · oleh ${r.handler}' : ''}'),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report, required this.busy, required this.onHandle, required this.onResolve});

  final StaffReport report;
  final bool busy;
  final VoidCallback onHandle;
  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = report;
    final badgeColor = r.isNew ? occupiedColor : busyColor;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('${r.slot} · ${r.floor}', style: theme.textTheme.titleMedium)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    r.statusLabel,
                    style: theme.textTheme.labelMedium?.copyWith(color: badgeColor, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(r.typeLabel, style: theme.textTheme.bodyLarge),
            if (r.note != null && r.note!.isNotEmpty) Text('"${r.note}"', style: theme.textTheme.bodyMedium),
            const SizedBox(height: 8),
            Text(
              'Pelapor ${r.reporterName} · ${r.reporterPlate} · ${formatTime(r.createdAt)}',
              style: theme.textTheme.bodySmall,
            ),
            if (r.replacementSlot != null)
              Text('Sudah dipindah ke slot ${r.replacementSlot}', style: theme.textTheme.bodySmall),
            if (r.isHandling && r.handler != null) Text('Ditangani ${r.handler}', style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: busy
                  ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                  : r.isNew
                  ? FilledButton(onPressed: onHandle, child: const Text('Tangani'))
                  : FilledButton.tonal(onPressed: onResolve, child: const Text('Tandai selesai')),
            ),
          ],
        ),
      ),
    );
  }
}
