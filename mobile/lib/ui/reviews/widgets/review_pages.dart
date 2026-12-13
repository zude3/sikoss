import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/review_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/photo_field.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/review_view_models.dart';

String starsLabel(int stars) => List.filled(stars.clamp(0, 5), '★').join();

class ReviewsPage extends StatefulWidget {
  const ReviewsPage({
    super.key,
    required this.repository,
    required this.bookings,
  });
  final ReviewRepository repository;
  final BookingRepository bookings;
  @override
  State<ReviewsPage> createState() => _ReviewsPageState();
}

class _ReviewsPageState extends State<ReviewsPage> {
  late final vm = MyReviewsViewModel(widget.repository, widget.bookings)
    ..load();
  bool eligible = false;
  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Future<void> open(RecordData data, bool editing) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewFormPage(
          repository: widget.repository,
          item: data,
          editing: editing,
        ),
      ),
    );
    if (mounted && saved == true) await vm.load();
  }

  Future<void> remove(RecordData review) async {
    if (!await confirmAction(
      context,
      'Hapus ulasan?',
      'Rating kos akan diperbarui setelah ulasan dihapus.',
      'Ya, hapus',
    )) {
      return;
    }
    if (!await vm.delete(review.id) && mounted) {
      showMessage(context, vm.error ?? 'Ulasan tidak dapat dihapus.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ulasan saya')),
    body: AsyncBody(
      model: vm,
      retry: vm.load,
      builder: (data) => RefreshIndicator(
        onRefresh: () async {
          await vm.load();
        },
        child: ListView(
          padding: const EdgeInsets.all(20),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const Heading(
              'Ulasan saya',
              subtitle: 'Lihat dan kelola ulasan yang kamu kirim.',
            ),
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Dipublikasikan'),
                  selected: !eligible,
                  onSelected: (_) => setState(() => eligible = false),
                ),
                ChoiceChip(
                  label: Text('Belum diulas (${data.$2.length})'),
                  selected: eligible,
                  onSelected: (_) => setState(() => eligible = true),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (eligible) ...[
              if (data.$2.isEmpty)
                const EmptyMessage(
                  'Belum ada sewa siap diulas',
                  'Ulasan tersedia setelah sewa berakhir.',
                ),
              for (final lease in data.$2)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lease.text('property_name'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Masa sewa berakhir ${dateLabel(lease.text('ends_on'))}.',
                        ),
                        const SizedBox(height: 8),
                        SikosButton(
                          'Tulis ulasan',
                          onPressed: () => open(lease, false),
                        ),
                      ],
                    ),
                  ),
                ),
            ] else ...[
              if (data.$1.isEmpty)
                const EmptyMessage(
                  'Belum ada ulasan',
                  'Ulasan yang dipublikasikan akan muncul di sini.',
                  icon: Icons.star_border,
                ),
              for (final review in data.$1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          review.text('property_name'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          starsLabel(review.number('stars')),
                          style: const TextStyle(color: amber, fontSize: 20),
                        ),
                        Text(review.text('comment')),
                        Wrap(
                          spacing: 6,
                          children: [
                            if (review.flag('has_photo'))
                              TextButton(
                                onPressed: () => openPhoto(
                                  context,
                                  'Foto ulasan',
                                  widget.repository.photo(review.id),
                                ),
                                child: const Text('Lihat foto'),
                              ),
                            TextButton(
                              onPressed: () => open(review, true),
                              child: const Text('Ubah ulasan'),
                            ),
                            TextButton(
                              onPressed: vm.busy ? null : () => remove(review),
                              child: const Text(
                                'Hapus ulasan',
                                style: TextStyle(color: red),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}

class ReviewFormPage extends StatefulWidget {
  const ReviewFormPage({
    super.key,
    required this.repository,
    required this.item,
    this.editing = false,
  });
  final ReviewRepository repository;
  final RecordData item;
  final bool editing;
  @override
  State<ReviewFormPage> createState() => _ReviewFormPageState();
}

class _ReviewFormPageState extends State<ReviewFormPage> {
  late final vm = ReviewFormViewModel(widget.repository);
  late final comment = TextEditingController(
    text: widget.editing ? widget.item.text('comment') : '',
  );
  late int stars = widget.editing ? widget.item.number('stars') : 0;
  bool removePhoto = false;
  XFile? file;
  @override
  void dispose() {
    comment.dispose();
    vm.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (stars == 0 ||
        comment.text.trim().length < 10 ||
        comment.text.trim().length > 500) {
      showMessage(context, 'Pilih bintang dan tulis komentar 10–500 karakter.');
      return;
    }
    final saved = await vm.save(
      booking: widget.editing
          ? widget.item.number('booking_id')
          : widget.item.id,
      stars: stars,
      comment: comment.text.trim(),
      id: widget.editing ? widget.item.id : null,
      file: file,
      removePhoto: removePhoto,
    );
    if (mounted && saved) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: Text(widget.editing ? 'Ubah ulasan' : 'Form ulasan'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Heading(
            widget.editing ? 'Perbarui ulasan' : 'Bagikan pengalamanmu',
            subtitle: 'Ulasan membantu calon penyewa memilih kos.',
          ),
          Panel(
            child: Row(
              children: [
                const Glyph('2a5cf', color: primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.item.text('property_name'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (!widget.editing)
                        Text(
                          'Sewa berakhir ${dateLabel(widget.item.text('ends_on'))}',
                          style: const TextStyle(color: muted),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Rating kamu',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          Wrap(
            children: [
              for (int score = 1; score <= 5; score++)
                IconButton(
                  tooltip: '$score bintang',
                  color: amber,
                  iconSize: 28,
                  onPressed: () => setState(() => stars = score),
                  icon: Icon(score <= stars ? Icons.star : Icons.star_border),
                ),
            ],
          ),
          TextField(
            controller: comment,
            minLines: 3,
            maxLines: 5,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Komentar'),
          ),
          const Text(
            'Foto ulasan (opsional)',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          PhotoField(
            file: file,
            maxMegabytes: 3,
            existing:
                widget.editing && widget.item.flag('has_photo') && !removePhoto,
            onChanged: (value) => setState(() {
              file = value;
              removePhoto = false;
            }),
            onRemove: () => setState(() {
              file = null;
              removePhoto = true;
            }),
          ),
          const SizedBox(height: 8),
          const Text(
            'Satu ulasan untuk setiap booking yang selesai.',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          if (vm.error != null)
            Text(vm.error!, style: const TextStyle(color: red)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SikosButton(
            widget.editing ? 'Simpan ulasan' : 'Kirim ulasan',
            onPressed: save,
            busy: vm.busy,
          ),
        ),
      ),
    ),
  );
}

class PropertyReviewsPage extends StatefulWidget {
  const PropertyReviewsPage({
    super.key,
    required this.repository,
    required this.property,
  });
  final ReviewRepository repository;
  final RecordData property;
  @override
  State<PropertyReviewsPage> createState() => _PropertyReviewsPageState();
}

class _PropertyReviewsPageState extends State<PropertyReviewsPage> {
  final search = TextEditingController();
  late final vm = PropertyReviewsViewModel(
    widget.repository,
    widget.property.id,
  )..load();
  @override
  void dispose() {
    search.dispose();
    vm.dispose();
    super.dispose();
  }

  Future<void> findReviews() async {
    if (vm.busy) return;
    FocusScope.of(context).unfocus();
    vm.search = search.text.trim();
    await vm.load();
  }

  Future<void> clearSearch() async {
    if (vm.busy) return;
    search.clear();
    vm.search = '';
    await vm.load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ulasan kos')),
    body: AsyncBody(
      model: vm,
      retry: vm.load,
      builder: (data) {
        final counts = (data.fields['counts'] as List).cast<num>();
        final rows = data.records('reviews');
        final rating = data.decimal('rating');
        final ratingText = data.text('rating').replaceAll('.', ',');
        final halves = ((rating ?? 0).clamp(0, 5) * 2).round();
        return RefreshIndicator(
          onRefresh: () async {
            await vm.load();
          },
          child: ListView(
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Heading(
                widget.property.text('name'),
                subtitle: '${data.number('total')} ulasan',
              ),
              Panel(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          if (rating == null)
                            const Text(
                              'Belum ada rating',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: muted, fontSize: 13),
                            )
                          else
                            Text(
                              ratingText,
                              style: const TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          const SizedBox(height: 5),
                          Semantics(
                            label: rating == null
                                ? null
                                : '$ratingText dari 5 bintang',
                            excludeSemantics: true,
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              children: [
                                for (var index = 0; index < 5; index++)
                                  Icon(
                                    switch (halves - index * 2) {
                                      >= 2 => Icons.star_rounded,
                                      1 => Icons.star_half_rounded,
                                      _ => Icons.star_border_rounded,
                                    },
                                    color: halves > index * 2 ? amber : muted,
                                    size: 16,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Column(
                        children: [
                          for (int score = 5; score >= 1; score--)
                            DetailsRow('$score ★', '${counts[score - 1]}'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: search,
                textInputAction: TextInputAction.search,
                maxLength: 100,
                decoration: InputDecoration(
                  labelText: 'Cari isi ulasan',
                  hintText: 'Contoh: wifi atau berisik',
                  counterText: '',
                  suffixIcon: IconButton(
                    tooltip: 'Cari ulasan',
                    onPressed: vm.busy ? null : findReviews,
                    icon: const Icon(Icons.search),
                  ),
                ),
                onSubmitted: vm.busy ? null : (_) => findReviews(),
              ),
              if (vm.search.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: vm.busy ? null : clearSearch,
                    child: const Text('Hapus pencarian'),
                  ),
                ),
              if (vm.error != null)
                Text(vm.error!, style: const TextStyle(color: red)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  for (final score in [null, 5, 4, 3, 2, 1])
                    ChoiceChip(
                      label: Text(score == null ? 'Semua' : '$score ★'),
                      selected: vm.stars == score,
                      onSelected: vm.busy
                          ? null
                          : (_) {
                              vm.stars = score;
                              vm.load();
                            },
                    ),
                ],
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: vm.sort,
                decoration: const InputDecoration(labelText: 'Urutan ulasan'),
                items: const [
                  DropdownMenuItem(value: 'recent', child: Text('Terbaru')),
                  DropdownMenuItem(
                    value: 'highest',
                    child: Text('Rating tertinggi'),
                  ),
                  DropdownMenuItem(
                    value: 'lowest',
                    child: Text('Rating terendah'),
                  ),
                ],
                onChanged: vm.busy
                    ? null
                    : (value) {
                        vm.sort = value!;
                        vm.load();
                      },
              ),
              const SizedBox(height: 10),
              if (rows.isEmpty && vm.error == null)
                if (vm.search.isNotEmpty || vm.stars != null)
                  const EmptyMessage(
                    'Ulasan tidak ditemukan',
                    'Coba kata kunci atau filter bintang lain.',
                    icon: Icons.search_off,
                  )
                else
                  const EmptyMessage(
                    'Belum ada ulasan',
                    'Ulasan akan tampil ketika dikirim oleh penyewa.',
                  ),
              for (final review in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          review.text('reviewer'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${starsLabel(review.number('stars'))} · ${dateLabel(review.text('created_at'))}',
                          style: const TextStyle(color: amber),
                        ),
                        const SizedBox(height: 4),
                        Text(review.text('comment')),
                        if (review.flag('has_photo'))
                          TextButton(
                            onPressed: () => openPhoto(
                              context,
                              'Foto ulasan',
                              widget.repository.photo(review.id),
                            ),
                            child: const Text('Lihat foto'),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}
