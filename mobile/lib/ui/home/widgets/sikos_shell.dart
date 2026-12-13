import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/review_push_target.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/billing_repository.dart';
import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../data/repositories/complaint_repository.dart';
import '../../../data/repositories/notification_repository.dart';
import '../../../data/repositories/review_repository.dart';
import '../../../data/services/device_service.dart';
import '../../../data/services/firebase_messaging_service.dart';
import '../../../domain/models/record.dart';
import '../../auth/widgets/login_page.dart';
import '../../billing/widgets/billing_pages.dart';
import '../../booking/widgets/booking_pages.dart';
import '../../catalog/view_models/catalog_view_model.dart';
import '../../catalog/widgets/catalog_pages.dart';
import '../../complaints/widgets/complaint_pages.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../notifications/view_models/inbox_view_model.dart';
import '../../notifications/widgets/inbox_page.dart';
import '../../reviews/widgets/review_home_page.dart';
import '../../reviews/widgets/review_reminder_page.dart';

class SiKosShell extends StatefulWidget {
  const SiKosShell(this.auth, {super.key, this.push});
  final AuthRepository auth;
  final FirebaseMessagingService? push;
  @override
  State<SiKosShell> createState() => _SiKosShellState();
}

class _SiKosShellState extends State<SiKosShell> with WidgetsBindingObserver {
  late final catalog = CatalogRepository(widget.auth.service);
  late final bookings = BookingRepository(widget.auth.service);
  late final billing = BillingRepository(widget.auth.service);
  late final complaints = ComplaintRepository(widget.auth.service);
  late final reviews = ReviewRepository(widget.auth.service);
  late final inbox = InboxViewModel(
    NotificationRepository(widget.auth.service),
  );
  final device = DeviceService();
  int tab = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    inbox.load();
    device.onNotificationOpened(openDeviceAlert);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) openDeviceAlert();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) inbox.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    device.onNotificationOpened(null);
    inbox.dispose();
    super.dispose();
  }

  void select(int value) => setState(() => tab = value);
  void push(Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  void openProperty(int id) => push(
    PropertyPage(
      repository: catalog,
      bookings: bookings,
      reviews: reviews,
      id: id,
    ),
  );
  void openComplaints() =>
      push(ComplaintListPage(repository: complaints, bookings: bookings));
  void openReviews() => push(
    ReviewHomePage(catalog: catalog, bookings: bookings, reviews: reviews),
  );
  void openReviewReminder(int bookingId) {
    Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewReminderPage(
          repository: reviews,
          bookings: bookings,
          bookingId: bookingId,
        ),
      ),
    );
  }

  void openAlert(RecordData entry) {
    final id = entry.number('entity_id');
    switch (entry.text('module')) {
      case 'catalog':
        openProperty(id);
      case 'booking':
        push(BookingDetailPage(repository: bookings, id: id));
      case 'billing':
        // M3
        push(
          BillingDetailPage(
            repository: billing,
            id: id,
            tenantName: widget.auth.user!.text('name'),
          ),
        );
      case 'complaints':
        push(
          ComplaintDetailPage(
            repository: complaints,
            bookings: bookings,
            id: id,
          ),
        );
      case 'reviews':
        openReviewReminder(id);
    }
  }

  Future<void> openDeviceReview(Map<String, dynamic> data) async {
    final target = ReviewPushTarget.fromData(data);
    if (target == null) {
      throw const FormatException('Tujuan pengingat ulasan tidak valid.');
    }
    final userId = widget.auth.user?.id;
    var bookingId = target.bookingId;
    if (target.notificationId case final notificationId?) {
      final entry = await inbox.repository.get(notificationId);
      final storedId = entry.number('entity_id');
      if (entry.text('module') != 'reviews' ||
          storedId < 1 ||
          (bookingId != null && bookingId != storedId)) {
        throw const FormatException('Booking pada pengingat tidak cocok.');
      }
      bookingId = storedId;
    }
    if (!mounted || widget.auth.user?.id != userId) return;
    if (bookingId == null) {
      throw const FormatException('Booking pada pengingat tidak tersedia.');
    }
    openReviewReminder(bookingId);
    if (target.notificationId case final notificationId?) {
      await inbox.read(notificationId);
    }
  }

  Future<void> openDeviceAlert() async {
    try {
      final data = await device.takeNotificationData();
      if (!mounted) return;
      if (data != null) {
        await openDeviceReview(data);
        return;
      }
      final id = await device.takeNotification();
      if (!mounted || id == null) return;
      final entry = await inbox.repository.get(id);
      if (!mounted) return;
      openAlert(entry);
      await inbox.read(id);
    } on MissingPluginException {
      // The inbox is also available without the Android notification channel.
    } on Exception {
      if (mounted) showMessage(context, 'Notifikasi ini tidak dapat dibuka.');
    }
  }

  Future<void> openInbox() async {
    try {
      if (widget.push case final push?) {
        await push.requestPermission();
      } else {
        await DeviceService().enableNotifications();
      }
    } on PlatformException catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'sikos notifications',
          context: ErrorDescription('while requesting notification permission'),
        ),
      );
    } on MissingPluginException {
      // The in-app inbox works outside Android too.
    }
    if (!mounted) return;
    inbox.load();
    push(InboxPage(model: inbox, onOpen: openAlert));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: tab == 0
          ? const Brand()
          : Text(
              [
                'Beranda',
                'Pencarian',
                'Daftar booking',
                'Daftar tagihan',
                'Komplain',
              ][tab],
            ),
      actions: [
        ListenableBuilder(
          listenable: inbox,
          builder: (context, _) => IconButton(
            tooltip: 'Notifikasi',
            onPressed: openInbox,
            icon: Badge(
              isLabelVisible:
                  inbox.value?.any((entry) => !entry.has('read_at')) == true,
              child: const Glyph('125e8', color: primary),
            ),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Akun penyewa',
          onSelected: (_) async {
            if (await confirmAction(
              context,
              'Keluar dari SiKos?',
              'Kamu dapat masuk kembali dengan akun yang sama.',
              'Keluar',
            )) {
              await widget.auth.signOut(
                registrationId: widget.push?.currentRegistrationToken,
              );
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'logout', child: Text('Keluar')),
          ],
        ),
      ],
    ),
    body: switch (tab) {
      0 => HomePage(
        repository: catalog,
        name: widget.auth.user!.text('name'),
        onSearch: () => select(1),
        onProperty: openProperty,
        onBooking: () => select(2),
        onBill: () => select(3),
        onComplaints: openComplaints,
        onReviews: openReviews,
        onFavorites: () => push(
          FavoritesPage(
            repository: catalog,
            onOpen: (property) => openProperty(property.id),
          ),
        ),
      ),
      1 => CatalogPage(
        repository: catalog,
        booking: bookings,
        reviews: reviews,
      ),
      2 => BookingListPage(repository: bookings, onSearch: () => select(1)),
      // M3
      3 => BillingListPage(
        repository: billing,
        tenantName: widget.auth.user!.text('name'),
      ),
      _ => ComplaintListPage(
        repository: complaints,
        bookings: bookings,
        embedded: true,
      ),
    },
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: select,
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
        NavigationDestination(
          icon: Glyph('3de73', color: primary),
          label: 'Komplain',
        ),
      ],
    ),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.repository,
    required this.name,
    required this.onSearch,
    required this.onProperty,
    required this.onBooking,
    required this.onBill,
    required this.onComplaints,
    required this.onReviews,
    required this.onFavorites,
  });
  final CatalogRepository repository;
  final String name;
  final VoidCallback onSearch;
  final ValueChanged<int> onProperty;
  final VoidCallback onBooking;
  final VoidCallback onBill;
  final VoidCallback onComplaints;
  final VoidCallback onReviews;
  final VoidCallback onFavorites;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final vm = CatalogViewModel(widget.repository)..load();
  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: vm.load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        Heading(
          'Halo, ${widget.name.split(' ').first}!',
          subtitle: 'Cari tempat tinggal yang cocok untukmu.',
        ),
        Panel(
          padding: EdgeInsets.zero,
          child: ListTile(
            onTap: widget.onSearch,
            leading: const Glyph('90d28', color: primary),
            title: const Text(
              'Cari nama kos atau lokasi',
              style: TextStyle(color: muted, fontSize: 14),
            ),
            trailing: const Glyph('a63f3', color: primary),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'Kos di sekitar kamu',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
            ),
            TextButton(
              onPressed: widget.onSearch,
              child: const Text('Lihat semua'),
            ),
          ],
        ),
        ListenableBuilder(
          listenable: vm,
          builder: (context, _) {
            if (vm.value case final results?) {
              if (results.isEmpty) {
                return const EmptyMessage(
                  'Belum ada kos',
                  'Data kos akan muncul setelah katalog disiapkan.',
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final row in results.take(2))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: KosCard(
                          row,
                          compact: true,
                          onTap: () => widget.onProperty(row.id),
                        ),
                      ),
                    ),
                ],
              );
            }
            if (vm.error != null) {
              return Panel(
                child: Column(
                  children: [
                    Text(vm.error!),
                    TextButton(
                      onPressed: vm.load,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              );
            }
            return const LinearProgressIndicator();
          },
        ),
        const SizedBox(height: 16),
        const Text(
          'Akses cepat',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Shortcut('Booking', '16c29', widget.onBooking)),
            const SizedBox(width: 6),
            Expanded(child: Shortcut('Tagihan', 'ecadc', widget.onBill)),
            const SizedBox(width: 6),
            Expanded(child: Shortcut('Komplain', '3de73', widget.onComplaints)),
            const SizedBox(width: 6),
            Expanded(child: Shortcut('Ulasan', 'a64a9', widget.onReviews)),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          padding: EdgeInsets.zero,
          child: ListTile(
            onTap: widget.onFavorites,
            leading: const Glyph('38340', color: primary),
            title: const Text(
              'Kos favorit',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            trailing: const Glyph('ffd28', color: primary),
          ),
        ),
      ],
    ),
  );
}

class Shortcut extends StatelessWidget {
  const Shortcut(this.label, this.icon, this.onTap, {super.key});
  final String label;
  final String icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 58,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Glyph(icon, size: 18, color: primary),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );
}
