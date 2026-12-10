import 'package:flutter/material.dart';

import '../app_scope.dart';
import 'gate_screen.dart';
import 'security_screen.dart';
import 'staff_api.dart';

/// Pintu masuk mode staf: pakai sesi tersimpan, atau tampilkan layar masuk.
class StaffEntryScreen extends StatefulWidget {
  const StaffEntryScreen({super.key});

  @override
  State<StaffEntryScreen> createState() => _StaffEntryScreenState();
}

class _StaffEntryScreenState extends State<StaffEntryScreen> {
  Future<StaffUser?>? _restore;
  StaffUser? _user;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restore ??= AppScope.of(context).staff.restore().catchError((_) => null).then((user) {
      if (mounted) setState(() => _user = user);
      return user;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<StaffUser?>(
      future: _restore,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final user = _user;
        if (user == null) return StaffLoginScreen(onLoggedIn: (u) => setState(() => _user = u));
        return StaffHomeScreen(user: user, onLoggedOut: () => setState(() => _user = null));
      },
    );
  }
}

class StaffLoginScreen extends StatefulWidget {
  const StaffLoginScreen({super.key, required this.onLoggedIn});

  final ValueChanged<StaffUser> onLoggedIn;

  @override
  State<StaffLoginScreen> createState() => _StaffLoginScreenState();
}

class _StaffLoginScreenState extends State<StaffLoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Isi email dan kata sandi akun staf.');
      return;
    }
    setState(() => (_busy = true, _error = null));
    try {
      final user = await AppScope.of(context).staff.login(_email.text, _password.text);
      widget.onLoggedIn(user);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Masuk staf')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Untuk petugas gerbang dan security.', style: theme.textTheme.bodyMedium),
          const SizedBox(height: 4),
          Text('Akun dibuat oleh admin mall.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 24),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(labelText: 'Kata sandi', border: OutlineInputBorder()),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.error_outline, color: theme.colorScheme.error, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _submit,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: _busy
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Masuk'),
          ),
        ],
      ),
    );
  }
}

/// Beranda staf. Petugas langsung ke pindai QR, security ke laporan,
/// admin bisa berpindah di antara keduanya.
class StaffHomeScreen extends StatefulWidget {
  const StaffHomeScreen({super.key, required this.user, required this.onLoggedOut});

  final StaffUser user;
  final VoidCallback onLoggedOut;

  @override
  State<StaffHomeScreen> createState() => _StaffHomeScreenState();
}

class _StaffHomeScreenState extends State<StaffHomeScreen> {
  int _tab = 0;

  Future<void> _logout() async {
    await AppScope.of(context).staff.logout();
    widget.onLoggedOut();
  }

  void _sessionExpired() {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Sesi staf berakhir. Silakan masuk lagi.')));
    _logout();
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.user.role;
    final tabs = [
      if (role.canScan) (label: 'Gerbang', icon: Icons.qr_code_scanner, title: 'Pindai QR gerbang'),
      if (role.canHandleReports) (label: 'Laporan', icon: Icons.report_outlined, title: 'Laporan masuk'),
    ];
    final current = tabs[_tab.clamp(0, tabs.length - 1)];

    return Scaffold(
      appBar: AppBar(
        title: Text(current.title),
        actions: [
          PopupMenuButton<void>(
            tooltip: 'Akun staf',
            icon: const Icon(Icons.account_circle_outlined),
            itemBuilder: (_) => [
              PopupMenuItem(
                enabled: false,
                child: ListTile(title: Text(widget.user.name), subtitle: Text(widget.user.roleLabel)),
              ),
              PopupMenuItem(
                onTap: _logout,
                child: const ListTile(leading: Icon(Icons.logout), title: Text('Keluar')),
              ),
            ],
          ),
        ],
      ),
      body: current.label == 'Gerbang'
          ? GateScanPanel(onSessionExpired: _sessionExpired)
          : SecurityReportsPanel(onSessionExpired: _sessionExpired),
      bottomNavigationBar: tabs.length < 2
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.icon), label: t.label)],
            ),
    );
  }
}
