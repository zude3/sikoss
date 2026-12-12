import 'package:flutter/material.dart';

import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/billing_repository.dart'; // M3
import '../../../data/repositories/catalog_repository.dart';
import '../../auth/widgets/login_page.dart';
import '../../billing/widgets/billing_pages.dart'; // M3
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'home_page.dart';

class SiKosShell extends StatefulWidget {
  const SiKosShell(this.auth, {super.key});
  final AuthRepository auth;

  @override
  State<SiKosShell> createState() => _SiKosShellState();
}

class _SiKosShellState extends State<SiKosShell> {
  late final catalog = CatalogRepository(widget.auth.service);

  void _showModulePending(String module) {
    showMessage(context, '$module belum tersedia di versi dasar.');
  }

  // M3
  void _openBilling() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Tagihan')),
          body: BillingListPage(
            repository: BillingRepository(widget.auth.service),
            tenantName: widget.auth.user!.text('name'),
          ),
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final confirmed = await confirmAction(
      context,
      'Keluar dari SiKos?',
      'Kamu dapat masuk kembali dengan akun yang sama.',
      'Keluar',
    );
    if (confirmed && mounted) await widget.auth.signOut();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Brand(),
      actions: [
        IconButton(
          tooltip: 'Notifikasi',
          onPressed: () => _showModulePending('Notifikasi'),
          icon: const Glyph('125e8', color: primary),
        ),
        PopupMenuButton<String>(
          tooltip: 'Akun penyewa',
          onSelected: (_) => _logout(),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'logout', child: Text('Keluar')),
          ],
        ),
      ],
    ),
    body: HomePage(
      repository: catalog,
      name: widget.auth.user!.text('name'),
      onSearch: () => _showModulePending('Pencarian kos'),
      onProperty: (_) => _showModulePending('Detail kos'),
      onBooking: () => _showModulePending('Booking'),
      onBill: _openBilling, // M3
      onComplaints: () => _showModulePending('Komplain'),
      onReviews: () => _showModulePending('Ulasan'),
      onFavorites: () => _showModulePending('Kos favorit'),
    ),
    bottomNavigationBar: NavigationBar(
      onDestinationSelected: (index) {
        switch (index) {
          case 1:
            _showModulePending('Pencarian kos');
          case 2:
            _showModulePending('Booking');
          case 3:
            _openBilling(); // M3
        }
      },
      destinations: const [
        NavigationDestination(
          icon: Glyph('aeaee', color: primary),
          label: 'Beranda',
        ),
        NavigationDestination(
          icon: Glyph('f8919', color: primary),
          label: 'Cari Kos',
        ),
        NavigationDestination(
          icon: Glyph('a981b', color: primary),
          label: 'Booking',
        ),
        NavigationDestination(
          icon: Glyph('2321f', color: primary),
          label: 'Tagihan',
        ),
      ],
    ),
  );
}
