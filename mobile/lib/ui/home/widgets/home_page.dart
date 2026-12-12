import 'package:flutter/material.dart';

import '../../../data/repositories/catalog_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/home_view_model.dart';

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
  late final vm = HomeViewModel(widget.repository)..load();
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
          child: Material(
            type: MaterialType.transparency,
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
                        child: _KosCard(
                          row,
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
            Expanded(child: _Shortcut('Booking', '16c29', widget.onBooking)),
            const SizedBox(width: 6),
            Expanded(child: _Shortcut('Tagihan', 'ecadc', widget.onBill)),
            const SizedBox(width: 6),
            Expanded(
              child: _Shortcut('Komplain', '3de73', widget.onComplaints),
            ),
            const SizedBox(width: 6),
            Expanded(child: _Shortcut('Ulasan', 'a64a9', widget.onReviews)),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          padding: EdgeInsets.zero,
          child: Material(
            type: MaterialType.transparency,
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
        ),
      ],
    ),
  );
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(this.label, this.icon, this.onTap);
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

class _KosPhoto extends StatelessWidget {
  const _KosPhoto(this.asset, {required this.height});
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

class _KosCard extends StatelessWidget {
  const _KosCard(this.property, {required this.onTap});
  final RecordData property;
  final VoidCallback onTap;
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _KosPhoto(photos.firstOrNull ?? '', height: 104),
            contents,
          ],
        ),
      ),
    );
  }
}
