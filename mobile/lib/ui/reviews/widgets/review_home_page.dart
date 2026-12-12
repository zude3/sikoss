import 'package:flutter/material.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../data/repositories/review_repository.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/review_view_models.dart';
import 'review_comparison_page.dart';
import 'review_pages.dart';

class ReviewHomePage extends StatefulWidget {
  const ReviewHomePage({
    super.key,
    required this.catalog,
    required this.bookings,
    required this.reviews,
  });

  final CatalogRepository catalog;
  final BookingRepository bookings;
  final ReviewRepository reviews;

  @override
  State<ReviewHomePage> createState() => _ReviewHomePageState();
}

class _ReviewHomePageState extends State<ReviewHomePage> {
  late final vm = ReviewPropertiesViewModel(widget.catalog)..load();

  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ulasan & Rating')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Panel(
            padding: EdgeInsets.zero,
            child: Material(
              type: MaterialType.transparency,
              child: ListTile(
                leading: const Icon(Icons.rate_review_outlined, color: primary),
                title: const Text('Ulasan saya'),
                subtitle: const Text('Tulis dan kelola ulasan dari sewa kamu.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReviewsPage(
                        repository: widget.reviews,
                        bookings: widget.bookings,
                      ),
                    ),
                  );
                  if (mounted) await vm.load();
                },
              ),
            ),
          ),
        ),
        Expanded(
          child: AsyncBody(
            model: vm,
            retry: vm.load,
            builder: (properties) => RefreshIndicator(
              onRefresh: () async {
                await vm.load();
              },
              child: ListView(
                padding: const EdgeInsets.all(20),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const Heading(
                    'Ulasan kos',
                    subtitle: 'Pilih kos untuk membaca pengalaman penyewa.',
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: OutlinedButton.icon(
                      onPressed: properties.length < 2
                          ? null
                          : () => Navigator.push<void>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ReviewComparisonPage(
                                  repository: widget.reviews,
                                  properties: properties,
                                ),
                              ),
                            ),
                      icon: const Icon(Icons.compare_arrows),
                      label: const Text('Bandingkan kos'),
                    ),
                  ),
                  if (properties.length == 1)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 14),
                      child: Text('Perbandingan membutuhkan minimal dua kos.'),
                    ),
                  if (properties.isEmpty)
                    const EmptyMessage(
                      'Belum ada kos',
                      'Ulasan kos dapat dibaca setelah katalog tersedia.',
                    ),
                  for (final property in properties)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Panel(
                        padding: EdgeInsets.zero,
                        child: Material(
                          type: MaterialType.transparency,
                          child: ListTile(
                            leading: const Icon(
                              Icons.star_outline,
                              color: amber,
                            ),
                            title: Text(property.text('name')),
                            subtitle: Text(
                              property.has('rating')
                                  ? 'Rating ${property.text('rating').replaceAll('.', ',')} · ${property.number('review_count')} ulasan'
                                  : 'Belum ada rating',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.push<void>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PropertyReviewsPage(
                                  repository: widget.reviews,
                                  property: property,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
