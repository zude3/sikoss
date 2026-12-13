import 'dart:async';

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
import '../../core/async_view_model.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../notifications/view_models/inbox_view_model.dart';
import '../../notifications/widgets/inbox_page.dart';
import '../../reviews/widgets/review_home_page.dart';
import '../../reviews/widgets/review_pages.dart';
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
  Future<void> openReviews() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => ReviewHomePage(
        catalog: catalog,
        bookings: bookings,
        reviews: reviews,
      ),
    ),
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
      final billId = await device.takeBillingNotification();
      if (!mounted) return;
      if (billId != null) {
        openAlert(RecordData({'module': 'billing', 'entity_id': billId}));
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
        bookings: bookings,
        reviews: reviews,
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
    required this.bookings,
    required this.reviews,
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
  final BookingRepository bookings;
  final ReviewRepository reviews;
  final String name;
  final VoidCallback onSearch;
  final ValueChanged<int> onProperty;
  final VoidCallback onBooking;
  final VoidCallback onBill;
  final VoidCallback onComplaints;
  final Future<void> Function() onReviews;
  final VoidCallback onFavorites;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final vm = CatalogViewModel(widget.repository)..load();
  final stays =
      AsyncViewModel<
        (
          List<RecordData> active,
          List<RecordData> ended,
          List<RecordData> reviewed,
        )
      >();

  @override
  void initState() {
    super.initState();
    loadStays();
  }

  Future<(List<RecordData>, List<RecordData>, List<RecordData>)> readStays() =>
      (
        widget.bookings.list(lease: 'active'),
        widget.bookings.list(lease: 'ended'),
        widget.reviews.mine(),
      ).wait;

  Future<bool> loadStays() => stays.run(readStays);

  Future<void> openStay(int id) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => BookingDetailPage(repository: widget.bookings, id: id),
      ),
    );
    if (mounted) await loadStays();
  }

  Future<void> refresh() async {
    await Future.wait([vm.load(), loadStays()]);
  }

  Future<void> finishStay(RecordData stay) async {
    if (stays.busy || !await confirmFinishLease(context) || !mounted) return;
    final finished = await stays.run(() async {
      await widget.bookings.finish(stay.id, stay.number('version'));
      return readStays();
    });
    if (!mounted) return;
    if (finished) {
      unawaited(vm.load());
      showMessage(
        context,
        'Sewa selesai. Kamu bisa memberi ulasan dari riwayat.',
      );
    } else {
      showMessage(context, stays.error ?? 'Sewa belum dapat diselesaikan.');
    }
  }

  Future<void> writeReview(RecordData stay) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewFormPage(repository: widget.reviews, item: stay),
      ),
    );
    if (mounted && saved == true) await refresh();
  }

  @override
  void dispose() {
    stays.dispose();
    vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: refresh,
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
            Expanded(
              child: Shortcut('Ulasan', 'a64a9', () async {
                await widget.onReviews();
                if (mounted) await refresh();
              }),
            ),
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
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: stays,
          builder: (context, _) {
            final data = stays.value;
            if (stays.error != null) {
              return Panel(
                child: Column(
                  children: [
                    const Text('Masa sewa belum dapat dimuat.'),
                    TextButton(
                      onPressed: loadStays,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              );
            }
            if (data == null) return const LinearProgressIndicator();

            final (active, ended, reviewed) = data;
            final reviewsByBooking = {
              for (final review in reviewed)
                review.number('booking_id'): review,
            };
            final bookingIds = {
              ...ended.map((stay) => stay.id),
              ...reviewsByBooking.keys,
            }.toList()..sort((first, second) => second.compareTo(first));
            final endedById = {for (final stay in ended) stay.id: stay};

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StaySection(
                  title: 'Sedang ditinggali',
                  emptyText: 'Belum ada masa sewa aktif.',
                  cards: [
                    for (final stay in active)
                      _StayCard(
                        item: stay,
                        description:
                            "Kamar ${stay.text('room_type')}, sampai ${dateLabel(stay.text('ends_on'))}",
                        onOpen: () => openStay(stay.id),
                        action: stay.flag('can_finish')
                            ? OutlinedButton(
                                onPressed: stays.busy
                                    ? null
                                    : () => finishStay(stay),
                                child: const Text('Selesaikan sewa'),
                              )
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _StaySection(
                  title: 'Riwayat tinggal',
                  emptyText: 'Belum ada masa sewa yang selesai.',
                  cards: [
                    for (final id in bookingIds)
                      if (reviewsByBooking[id] case final review?)
                        _StayCard(
                          item: review,
                          description:
                              "Sudah diulas, ${review.number('stars')}/5 bintang",
                          onOpen: () => openStay(id),
                        )
                      else if (endedById[id] case final stay?)
                        _StayCard(
                          item: stay,
                          description:
                              "Sewa berakhir ${dateLabel(stay.text('ends_on'))}",
                          onOpen: () => openStay(id),
                          action: SikosButton(
                            'Beri ulasan & rating',
                            onPressed: () => writeReview(stay),
                          ),
                        ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    ),
  );
}

class _StaySection extends StatelessWidget {
  const _StaySection({
    required this.title,
    required this.emptyText,
    required this.cards,
  });

  final String title;
  final String emptyText;
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
      ),
      const SizedBox(height: 8),
      if (cards.isEmpty)
        Panel(
          child: Text(emptyText, style: const TextStyle(color: muted)),
        ),
      for (final card in cards)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: card),
    ],
  );
}

class _StayCard extends StatelessWidget {
  const _StayCard({
    required this.item,
    required this.description,
    required this.onOpen,
    this.action,
  });

  final RecordData item;
  final String description;
  final VoidCallback onOpen;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        ListTile(
          title: Text(
            item.text('property_name'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(description),
          trailing: const Icon(Icons.chevron_right, color: primary),
          onTap: onOpen,
        ),
        if (action case final button?)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: SizedBox(width: double.infinity, child: button),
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
