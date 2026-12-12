import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../data/repositories/review_repository.dart';
import '../../../data/services/device_service.dart';
import '../../../data/services/property_links.dart';
import '../../../domain/models/record.dart';
import '../../booking/widgets/booking_pages.dart';
import '../../core/async_view_model.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../reviews/widgets/review_pages.dart';
import '../view_models/catalog_view_model.dart';

class KosPhoto extends StatelessWidget {
  const KosPhoto(this.asset, {super.key, required this.height});
  final String asset;
  final double height;
  @override
  Widget build(BuildContext context) => asset.isEmpty
      ? SizedBox(
          height: height,
          width: double.infinity,
          child: const ColoredBox(
            color: tint,
            child: Center(
              child: Icon(Icons.apartment_outlined, color: primary),
            ),
          ),
        )
      : Image.asset(
          'assets/figma/$asset',
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => SizedBox(
            height: height,
            child: const Center(child: Icon(Icons.apartment_outlined)),
          ),
        );
}

class KosCard extends StatelessWidget {
  const KosCard(
    this.property, {
    super.key,
    required this.onTap,
    this.compact = false,
  });
  final RecordData property;
  final VoidCallback onTap;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final count = property.number('available');
    final distance = property.decimal('distance_km');
    final photos = property.strings('photos');
    final contents = Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            property.text('name'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, height: 1.15),
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (!compact) property.text('area'),
              if (property.has('rating')) '★ ${property.text('rating')}',
              if (distance != null) '${distance.toStringAsFixed(1)} km',
            ].join(' · '),
            style: const TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            '${rupiah(property.number('price'))} / bln',
            style: const TextStyle(
              color: primary,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 5),
          StatusBadge(
            count > 0 ? 'available' : 'full',
            label: count > 0 ? '$count kamar tersedia' : 'Kamar penuh',
          ),
        ],
      ),
    );
    return Panel(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KosPhoto(photos.firstOrNull ?? '', height: 104),
                  contents,
                ],
              )
            : Row(
                children: [
                  SizedBox(
                    width: 98,
                    child: KosPhoto(photos.firstOrNull ?? '', height: 112),
                  ),
                  Expanded(child: contents),
                  const Padding(
                    padding: EdgeInsets.only(right: 10),
                    child: Icon(Icons.chevron_right, color: primary),
                  ),
                ],
              ),
      ),
    );
  }
}

void showCatalogLocationIssue(
  BuildContext context,
  CatalogLocationIssue issue,
) {
  final settings = switch (issue) {
    CatalogLocationIssue.serviceOff => Geolocator.openLocationSettings,
    CatalogLocationIssue.blocked => Geolocator.openAppSettings,
    _ => null,
  };
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(issue.message),
      action: settings == null
          ? null
          : SnackBarAction(label: 'Pengaturan', onPressed: () => settings()),
    ),
  );
}

class CatalogPage extends StatefulWidget {
  const CatalogPage({
    super.key,
    required this.repository,
    required this.booking,
    required this.reviews,
  });
  final CatalogRepository repository;
  final BookingRepository booking;
  final ReviewRepository reviews;
  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  late final vm = CatalogViewModel(widget.repository)..load();
  final search = TextEditingController();
  bool locating = false;
  @override
  void dispose() {
    search.dispose();
    vm.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    vm.query = search.text.trim();
    await vm.load(record: true);
  }

  Future<void> applyCriteria(CatalogCriteria criteria) async {
    search.text = criteria.keyword;
    vm.query = criteria.keyword;
    vm.minimum = criteria.minimum;
    vm.maximum = criteria.maximum;
    vm.facilities = criteria.facilities;
    vm.sort = criteria.sort;
    if (criteria.sort == 'distance' && vm.location == null) {
      setState(() => locating = true);
      try {
        vm.location = await currentPosition();
      } on CatalogLocationIssue catch (issue) {
        if (mounted) showCatalogLocationIssue(context, issue);
      } on Exception {
        if (mounted) showMessage(context, 'Lokasi belum tersedia.');
      } finally {
        if (mounted) setState(() => locating = false);
      }
      if (!mounted) return;
      if (vm.location == null) vm.sort = 'name';
    }
    await vm.load(record: vm.sort == criteria.sort);
  }

  Future<void> gps() async {
    setState(() => locating = true);
    try {
      final location = await currentPosition();
      if (!mounted) return;
      vm.location = location;
      vm.sort = 'distance';
      await vm.load(record: true);
    } on CatalogLocationIssue catch (issue) {
      if (mounted) showCatalogLocationIssue(context, issue);
    } on Exception {
      if (mounted) {
        showMessage(
          context,
          'Lokasi tidak dapat dibaca. Coba lagi atau cari kos secara manual.',
        );
      }
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  Future<void> showFilters() async {
    final criteria = await editSearchCriteria(
      context,
      widget.repository,
      CatalogCriteria(
        keyword: search.text.trim(),
        minimum: vm.minimum,
        maximum: vm.maximum,
        facilities: vm.facilities,
        sort: vm.sort,
      ),
      canSortDistance: vm.location != null,
    );
    if (mounted && criteria != null) await applyCriteria(criteria);
  }

  void open(RecordData row) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PropertyPage(
          repository: widget.repository,
          bookings: widget.booking,
          reviews: widget.reviews,
          id: row.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm,
    builder: (context, _) => RefreshIndicator(
      onRefresh: vm.load,
      child: ListView(
        padding: const EdgeInsets.all(20),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const Heading(
            'Temukan kos',
            subtitle: 'Cari berdasarkan nama kos atau lokasi.',
          ),
          TextField(
            controller: search,
            textInputAction: TextInputAction.search,
            onSubmitted: locating || vm.busy ? null : (_) => submit(),
            decoration: InputDecoration(
              hintText: 'Cari nama kos atau lokasi',
              prefixIcon: IconButton(
                icon: const Glyph('90d28', color: primary),
                tooltip: 'Cari sekarang',
                onPressed: locating || vm.busy ? null : () => submit(),
              ),
              suffixIcon: IconButton(
                icon: const Glyph('a63f3', color: primary),
                tooltip: 'Filter pencarian',
                onPressed: locating || vm.busy ? null : showFilters,
              ),
            ),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 6,
            children: [
              ActionChip(
                avatar: const Icon(Icons.my_location, size: 17),
                label: Text(
                  locating
                      ? 'Mencari lokasi…'
                      : vm.location == null
                      ? 'Gunakan lokasi'
                      : 'GPS aktif',
                ),
                onPressed: locating || vm.busy ? null : gps,
              ),
              ActionChip(
                avatar: const Glyph('38340', size: 16),
                label: const Text('Favorit'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => FavoritesPage(
                      repository: widget.repository,
                      onOpen: open,
                    ),
                  ),
                ),
              ),
              ActionChip(
                avatar: const Icon(Icons.history, size: 17),
                label: const Text('Riwayat'),
                onPressed: () async {
                  final selected = await Navigator.push<CatalogCriteria>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SearchHistoryPage(widget.repository),
                    ),
                  );
                  if (mounted && selected != null) {
                    await applyCriteria(selected);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (vm.busy) const LinearProgressIndicator(),
          if (vm.error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(vm.error!, style: const TextStyle(color: red)),
            ),
          if (vm.value?.isEmpty == true)
            Column(
              children: [
                const EmptyMessage(
                  'Kos tidak ditemukan',
                  'Ubah kata kunci atau atur ulang filter pencarian.',
                  icon: Icons.search_off,
                ),
                TextButton(
                  onPressed: () {
                    vm.minimum = '';
                    vm.maximum = '';
                    vm.facilities = [];
                    vm.sort = 'name';
                    vm.query = '';
                    search.clear();
                    vm.load();
                  },
                  child: const Text('Atur ulang pencarian'),
                ),
              ],
            ),
          if (vm.value?.isNotEmpty == true) ...[
            Text(
              '${vm.value!.length} kos ditemukan',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 8),
            for (final row in vm.value!)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: KosCard(row, onTap: () => open(row)),
              ),
          ],
        ],
      ),
    ),
  );
}

class PropertyPage extends StatefulWidget {
  const PropertyPage({
    super.key,
    required this.repository,
    required this.bookings,
    required this.reviews,
    required this.id,
  });
  final CatalogRepository repository;
  final BookingRepository bookings;
  final ReviewRepository reviews;
  final int id;
  @override
  State<PropertyPage> createState() => _PropertyPageState();
}

class _PropertyPageState extends State<PropertyPage> {
  late final vm = PropertyViewModel(widget.repository, widget.id)..load();
  int photoIndex = 0;
  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Future<void> _shareProperty(RecordData property) async {
    final name = property.text('name');
    final address = property.text('address');
    final lat = property.decimal('lat');
    final lng = property.decimal('lng');
    final mapQuery = lat != null && lng != null ? '$lat,$lng' : address;
    final mapUrl = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': mapQuery,
    });
    final listing = PropertyLinks.listing(property.id);
    final text = [
      name,
      if (property.has('price'))
        'Harga mulai ${rupiah(property.number('price'))} per bulan',
      address,
      if (listing != null) 'Lihat di SiKos: $listing',
      if (mapQuery.isNotEmpty) 'Peta: $mapUrl',
    ].where((line) => line.isNotEmpty).join('\n');

    try {
      await DeviceService().shareText(title: name, text: text);
    } on MissingPluginException {
      await _copyShareText(text);
    } on PlatformException {
      await _copyShareText(text);
    }
  }

  Future<void> _copyShareText(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) showMessage(context, 'Info kos disalin.');
    } on PlatformException {
      if (mounted) showMessage(context, 'Info kos belum bisa dibagikan.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Detail kos'),
      actions: [
        ListenableBuilder(
          listenable: vm,
          builder: (context, _) {
            final property = vm.value;
            return IconButton(
              tooltip: 'Bagikan info kos',
              onPressed: property == null
                  ? null
                  : () => _shareProperty(property),
              icon: const Icon(Icons.share_outlined, color: primary),
            );
          },
        ),
        ListenableBuilder(
          listenable: vm,
          builder: (context, _) => IconButton(
            tooltip: 'Simpan atau hapus dari favorit',
            onPressed: vm.value == null || vm.busy
                ? null
                : () async {
                    if (!await vm.toggle() && context.mounted) {
                      showMessage(
                        context,
                        vm.error ?? 'Favorit tidak dapat diperbarui.',
                      );
                    }
                  },
            icon: vm.value?.has('favorite_alerts') == true
                ? const Icon(Icons.favorite, color: red)
                : const Glyph('98a6f', color: primary),
          ),
        ),
      ],
    ),
    body: AsyncBody(
      model: vm,
      retry: vm.load,
      builder: (property) {
        final photos = property.strings('photos');
        final index = photoIndex < photos.length ? photoIndex : 0;
        return RefreshIndicator(
          onRefresh: () async {
            await vm.load();
          },
          child: ListView(
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Heading(
                property.text('name'),
                subtitle: property.text('address'),
              ),
              Panel(
                padding: EdgeInsets.zero,
                child: Stack(
                  children: [
                    KosPhoto(photos.isEmpty ? '' : photos[index], height: 196),
                    if (photos.length > 1)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: FilledButton(
                          onPressed: () => setState(
                            () => photoIndex = (index + 1) % photos.length,
                          ),
                          child: Text('${index + 1} / ${photos.length} foto'),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => KosMapPage(property)),
                      ),
                      icon: const Icon(Icons.place_outlined),
                      label: const Text('Lihat peta'),
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PropertyReviewsPage(
                              repository: widget.reviews,
                              property: property,
                            ),
                          ),
                        );
                        if (mounted) await vm.load();
                      },
                      icon: const Icon(Icons.star_outline),
                      label: Text(
                        property.has('rating')
                            ? '${property.text('rating')} · Semua ulasan'
                            : 'Semua ulasan',
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                property.text('description'),
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 12),
              const Text(
                'Fasilitas',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final facility in property.strings('facilities'))
                    Chip(label: Text(facility)),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Pilih kamar',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              for (final type in property.records('room_types'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      leading: const Glyph('2a5cf', color: primary),
                      title: Text(
                        type.text('name'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${rupiah(type.number('price'))} / bulan · ${type.number('available') > 0 ? 'Tersedia hari ini' : 'Penuh hari ini'}',
                      ),
                      trailing: const Glyph('ffd28', color: primary),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => BookingFormPage(
                              repository: widget.bookings,
                              property: property,
                              type: type,
                            ),
                          ),
                        );
                        if (mounted) await vm.load();
                      },
                    ),
                  ),
                ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Kontak pemilik',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(property.text('owner_name')),
                    TextButton(
                      onPressed: () async {
                        final opened = await launchUrl(
                          Uri(
                            scheme: 'tel',
                            path: property.text('owner_phone'),
                          ),
                        );
                        if (!opened && context.mounted) {
                          showMessage(
                            context,
                            'Aplikasi telepon tidak tersedia.',
                          );
                        }
                      },
                      child: Text(property.text('owner_phone')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({
    super.key,
    required this.repository,
    required this.onOpen,
  });
  final CatalogRepository repository;
  final ValueChanged<RecordData> onOpen;
  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  final vm = AsyncViewModel<List<RecordData>>();
  Future<bool> load() => vm.run(widget.repository.favorites);
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Future<void> change(RecordData property, bool? alerts) async {
    await vm.run(() async {
      if (alerts == null) {
        await widget.repository.unfavorite(property.id);
      } else {
        await widget.repository.favorite(property.id, alerts);
      }
      return widget.repository.favorites();
    });
    if (mounted && vm.error != null) showMessage(context, vm.error!);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Favorit')),
    body: AsyncBody(
      model: vm,
      retry: load,
      builder: (rows) => RefreshIndicator(
        onRefresh: () async {
          await load();
        },
        child: ListView(
          padding: const EdgeInsets.all(20),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const Heading(
              'Kos favorit',
              subtitle: 'Lihat lagi kos yang kamu simpan.',
            ),
            if (rows.isEmpty)
              const EmptyMessage(
                'Belum ada kos favorit',
                'Ketuk ikon hati pada detail kos untuk menyimpannya.',
                icon: Icons.favorite_outline,
              ),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  children: [
                    KosCard(row, onTap: () => widget.onOpen(row)),
                    Row(
                      children: [
                        Expanded(
                          child: SwitchListTile(
                            title: const Text(
                              'Pengingat kamar',
                              style: TextStyle(fontSize: 13),
                            ),
                            value: row.flag('favorite_alerts'),
                            dense: true,
                            onChanged: vm.busy
                                ? null
                                : (value) => change(row, value),
                          ),
                        ),
                        TextButton(
                          onPressed: vm.busy ? null : () => change(row, null),
                          child: const Text(
                            'Hapus',
                            style: TextStyle(color: red),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<CatalogCriteria?> editSearchCriteria(
  BuildContext context,
  CatalogRepository repository,
  CatalogCriteria initial, {
  required bool canSortDistance,
  bool editHistory = false,
}) async {
  final choices = <String>{...initial.facilities};
  try {
    choices.addAll(await repository.facilities());
  } on Exception {
    if (context.mounted) {
      showMessage(context, 'Daftar fasilitas belum dapat dimuat.');
    }
  }
  if (!context.mounted) return null;
  final facilities = initial.facilities.toSet();
  var keyword = initial.keyword;
  var minimum = initial.minimum;
  var maximum = initial.maximum;
  var sort = initial.sort;
  String? error;
  return showModalBottomSheet<CatalogCriteria>(
    context: context,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            20 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Heading(
                editHistory ? 'Ubah kriteria pencarian' : 'Sesuaikan pencarian',
              ),
              if (editHistory)
                TextFormField(
                  initialValue: keyword,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: 'Kata kunci'),
                  onChanged: (value) => keyword = value.trim(),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      initialValue: minimum,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Harga minimum',
                      ),
                      onChanged: (value) => minimum = value.trim(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      initialValue: maximum,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Harga maksimum',
                      ),
                      onChanged: (value) => maximum = value.trim(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Fasilitas',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final item in choices)
                    FilterChip(
                      label: Text(item),
                      selected: facilities.contains(item),
                      onSelected: (selected) => update(() {
                        if (selected) {
                          facilities.add(item);
                        } else {
                          facilities.remove(item);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: sort,
                decoration: const InputDecoration(labelText: 'Urutkan'),
                items: [
                  const DropdownMenuItem(
                    value: 'name',
                    child: Text('Nama kos'),
                  ),
                  const DropdownMenuItem(
                    value: 'price',
                    child: Text('Harga termurah'),
                  ),
                  if (canSortDistance)
                    const DropdownMenuItem(
                      value: 'distance',
                      child: Text('Jarak terdekat'),
                    ),
                ],
                onChanged: (value) => update(() => sort = value!),
              ),
              if (error != null)
                Text(error!, style: const TextStyle(color: red)),
              const SizedBox(height: 14),
              SikosButton(
                editHistory ? 'Simpan' : 'Terapkan filter',
                onPressed: () {
                  final low = minimum.isEmpty ? 0 : int.tryParse(minimum);
                  final high = maximum.isEmpty
                      ? 100000000
                      : int.tryParse(maximum);
                  if (low == null ||
                      high == null ||
                      low < 0 ||
                      high > 100000000 ||
                      low > high) {
                    update(() => error = 'Masukkan rentang harga yang valid.');
                    return;
                  }
                  Navigator.pop(
                    context,
                    CatalogCriteria(
                      keyword: keyword,
                      minimum: minimum,
                      maximum: maximum,
                      facilities: facilities.toList(),
                      sort: sort,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class SearchHistoryPage extends StatefulWidget {
  const SearchHistoryPage(this.repository, {super.key});
  final CatalogRepository repository;
  @override
  State<SearchHistoryPage> createState() => _SearchHistoryPageState();
}

class _SearchHistoryPageState extends State<SearchHistoryPage> {
  final vm = AsyncViewModel<List<RecordData>>();
  Future<bool> load() => vm.run(widget.repository.history);
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Future<void> remove([int? id]) async {
    await vm.run(() async {
      await widget.repository.deleteHistory(id);
      return widget.repository.history();
    });
    if (mounted && vm.error != null) showMessage(context, vm.error!);
  }

  Future<void> edit(RecordData row) async {
    final changed = await editSearchCriteria(
      context,
      widget.repository,
      CatalogCriteria.fromHistory(row),
      editHistory: true,
      canSortDistance: true,
    );
    if (!mounted || changed == null) return;
    await vm.run(() async {
      await widget.repository.editHistory(
        row.id,
        changed.keyword,
        changed.toJson(),
      );
      return widget.repository.history();
    });
    if (mounted && vm.error != null) showMessage(context, vm.error!);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Riwayat pencarian')),
    body: AsyncBody(
      model: vm,
      retry: load,
      builder: (rows) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Heading(
            'Riwayat pencarian',
            subtitle: 'Gunakan ulang kata kunci dan filter yang tersimpan.',
          ),
          if (rows.isEmpty)
            const EmptyMessage(
              'Riwayat kosong',
              'Kata kunci pencarian akan muncul di sini.',
            ),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  title: Text(
                    row.text('keyword').isEmpty
                        ? 'Filter pencarian'
                        : row.text('keyword'),
                  ),
                  subtitle: Text(timeLabel(row.text('searched_at'))),
                  onTap: () =>
                      Navigator.pop(context, CatalogCriteria.fromHistory(row)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Ubah kriteria pencarian',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: vm.busy ? null : () => edit(row),
                      ),
                      IconButton(
                        tooltip: 'Hapus pencarian',
                        icon: const Icon(Icons.delete_outline, color: red),
                        onPressed: vm.busy ? null : () => remove(row.id),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (rows.isNotEmpty)
            OutlinedButton(
              onPressed: vm.busy ? null : () => remove(),
              child: const Text('Hapus semua riwayat'),
            ),
        ],
      ),
    ),
  );
}

class KosMapPage extends StatefulWidget {
  const KosMapPage(this.property, {super.key});
  final RecordData property;
  @override
  State<KosMapPage> createState() => _KosMapPageState();
}

class _KosMapPageState extends State<KosMapPage> {
  Position? here;
  bool waiting = false;
  Future<void> location() async {
    setState(() => waiting = true);
    try {
      final result = await currentPosition();
      if (!mounted) return;
      setState(() => here = result);
    } on CatalogLocationIssue catch (issue) {
      if (mounted) showCatalogLocationIssue(context, issue);
    } on Exception {
      if (mounted) showMessage(context, 'Lokasi belum tersedia.');
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final point = LatLng(
      widget.property.decimal('lat')!,
      widget.property.decimal('lng')!,
    );
    final km = here == null
        ? null
        : Geolocator.distanceBetween(
                here!.latitude,
                here!.longitude,
                point.latitude,
                point.longitude,
              ) /
              1000;
    return Scaffold(
      appBar: AppBar(title: const Text('Peta kos')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Heading(
            widget.property.text('name'),
            subtitle: widget.property.text('address'),
          ),
          SizedBox(
            height: 300,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: point,
                  initialZoom: 15,
                  maxZoom: 19,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'id.sikos.sikos',
                  ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: point,
                        width: 36,
                        height: 42,
                        child: const Icon(
                          Icons.location_on,
                          color: red,
                          size: 38,
                        ),
                      ),
                    ],
                  ),
                  SimpleAttributionLayer.singleLink(
                    text: '© OpenStreetMap contributors',
                    onTap: () => launchUrl(
                      Uri.https('www.openstreetmap.org', '/copyright'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (km != null)
            Panel(child: Text('${km.toStringAsFixed(1)} km dari lokasi kamu')),
          TextButton.icon(
            onPressed: waiting ? null : location,
            icon: const Icon(Icons.my_location),
            label: const Text('Ukur jarak dari lokasi saya'),
          ),
          SikosButton(
            'Buka rute di aplikasi peta',
            onPressed: () => openRoute(context, widget.property),
          ),
        ],
      ),
    );
  }
}
