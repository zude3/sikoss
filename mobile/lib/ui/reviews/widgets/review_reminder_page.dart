import 'package:flutter/material.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/review_repository.dart';
import '../../core/widgets.dart';
import '../view_models/review_view_models.dart';
import 'review_pages.dart';

class ReviewReminderPage extends StatefulWidget {
  const ReviewReminderPage({
    super.key,
    required this.repository,
    required this.bookings,
    required this.bookingId,
  });

  final ReviewRepository repository;
  final BookingRepository bookings;
  final int bookingId;

  @override
  State<ReviewReminderPage> createState() => _ReviewReminderPageState();
}

class _ReviewReminderPageState extends State<ReviewReminderPage> {
  late final vm = MyReviewsViewModel(widget.repository, widget.bookings)
    ..load();

  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm,
    builder: (context, _) {
      final data = vm.value;
      final reviewed =
          data?.$1.any(
            (review) => review.number('booking_id') == widget.bookingId,
          ) ??
          false;
      final booking = data?.$2
          .where((booking) => booking.id == widget.bookingId)
          .firstOrNull;
      if (!reviewed && booking != null) {
        return ReviewFormPage(repository: widget.repository, item: booking);
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Pengingat ulasan')),
        body: AsyncBody(
          model: vm,
          retry: vm.load,
          builder: (_) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              EmptyMessage(
                reviewed ? 'Ulasan sudah diberikan' : 'Sewa belum bisa diulas',
                reviewed ? 'Terima kasih! Booking ini sudah memiliki ulasan.' : 'Pengingat ini tidak lagi sesuai dengan kondisi sewa. Ulasan tersedia untuk sewa milikmu yang sudah berakhir dan belum diulas.',
                icon: Icons.rate_review_outlined,
              ),
              const SizedBox(height: 16),
              SikosButton(
                'Buka ulasan saya',
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ReviewsPage(
                      repository: widget.repository,
                      bookings: widget.bookings,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
