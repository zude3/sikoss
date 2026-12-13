import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/complaint_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/photo_field.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/complaint_view_models.dart';

class ComplaintListPage extends StatefulWidget {
  const ComplaintListPage({
    super.key,
    required this.repository,
    required this.bookings,
    this.embedded = false,
  });
  final ComplaintRepository repository;
  final BookingRepository bookings;
  final bool embedded;
  @override
  State<ComplaintListPage> createState() => _ComplaintListPageState();
}

class _ComplaintListPageState extends State<ComplaintListPage> {
  late final vm = ComplaintListViewModel(widget.repository)..load();
  String? status;
  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Future<void> create() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ComplaintFormPage(
          repository: widget.repository,
          bookings: widget.bookings,
        ),
      ),
    );
    if (mounted) await vm.load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: widget.embedded
        ? null
        : AppBar(title: const Text('Daftar komplain')),
    floatingActionButton: widget.embedded
        ? FloatingActionButton.extended(
            onPressed: create,
            icon: const Icon(Icons.add),
            label: const Text('Buat komplain'),
          )
        : null,
    body: AsyncBody(
      model: vm,
      retry: vm.load,
      builder: (rows) {
        final visible = rows.where(
          (row) => status == null || row.text('status') == status,
        );
        return RefreshIndicator(
          onRefresh: () async {
            await vm.load();
          },
          child: ListView(
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const Heading(
                'Komplain saya',
                subtitle: 'Pantau penanganan masalah kamarmu.',
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final item in [
                    null,
                    'received',
                    'processing',
                    'ready',
                    'done',
                  ])
                    ChoiceChip(
                      label: Text(item == null ? 'Semua' : statusLabel(item)),
                      selected: status == item,
                      onSelected: (_) => setState(() => status = item),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (visible.isEmpty)
                const EmptyMessage(
                  'Belum ada komplain',
                  'Laporkan kendala untuk kamar yang sedang disewa.',
                  icon: Icons.build_outlined,
                ),
              for (final row in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Panel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      leading: row.flag('has_photo')
                          ? FutureBuilder(
                              future: widget.repository.photo(row.id),
                              builder: (context, snapshot) => snapshot.hasData
                                  ? Image.memory(
                                      snapshot.data!,
                                      width: 40,
                                      height: 40,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          const Glyph('3de73', color: primary),
                                    )
                                  : const Glyph('3de73', color: primary),
                            )
                          : const Glyph('3de73', color: primary),
                      title: Text(
                        row.text('description'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${row.text('property_name')} · ${row.text('room_type')}',
                      ),
                      trailing: StatusBadge(row.text('status')),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ComplaintDetailPage(
                              repository: widget.repository,
                              bookings: widget.bookings,
                              id: row.id,
                            ),
                          ),
                        );
                        if (mounted) await vm.load();
                      },
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
    bottomNavigationBar: widget.embedded
        ? null
        : SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: SikosButton('Buat komplain', onPressed: create),
            ),
          ),
  );
}

class ComplaintDetailPage extends StatefulWidget {
  const ComplaintDetailPage({
    super.key,
    required this.repository,
    required this.bookings,
    required this.id,
  });
  final ComplaintRepository repository;
  final BookingRepository bookings;
  final int id;
  @override
  State<ComplaintDetailPage> createState() => _ComplaintDetailPageState();
}

class _ComplaintDetailPageState extends State<ComplaintDetailPage> {
  late final vm = ComplaintDetailViewModel(widget.repository, widget.id);
  Timer? poll;
  @override
  void initState() {
    super.initState();
    vm.load();
    poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (['received', 'processing'].contains(vm.value?.text('status')) &&
          (ModalRoute.of(context)?.isCurrent ?? false)) {
        vm.load();
      }
    });
  }

  @override
  void dispose() {
    poll?.cancel();
    vm.dispose();
    super.dispose();
  }

  Future<void> confirm() async {
    if (!await confirmAction(
      context,
      'Masalah sudah beres?',
      'Konfirmasi setelah kamu memeriksa hasil perbaikan.',
      'Tandai selesai',
    )) {
      return;
    }
    final changed = await vm.confirm();
    if (!mounted) return;
    if (!changed) {
      showMessage(context, vm.error ?? 'Status komplain tidak dapat diubah.');
    } else if (!vm.value!.has('handling_rating')) {
      await rate();
    }
  }

  Future<void> reportNotResolved() async {
    var reasonText = '';
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Perbaikan belum tuntas?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Jelaskan bagian yang masih perlu diperbaiki agar penanganan dapat dilanjutkan.',
              ),
              const SizedBox(height: 12),
              TextField(
                autofocus: true,
                maxLength: 200,
                onChanged: (value) => setDialogState(() => reasonText = value),
                decoration: const InputDecoration(
                  labelText: 'Alasan',
                  hintText: 'Contoh: keran masih bocor',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Kembali'),
            ),
            FilledButton(
              onPressed: reasonText.trim().length < 5
                  ? null
                  : () => Navigator.pop(context, reasonText.trim()),
              child: const Text('Kirim dan lanjutkan penanganan'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || reason == null) return;
    if (!await vm.reportNotResolved(reason)) {
      if (mounted) {
        showMessage(context, vm.error ?? 'Permintaan belum dapat dikirim.');
      }
      return;
    }
    if (mounted) {
      showMessage(context, 'Komplain dikirim kembali untuk penanganan.');
    }
  }

  Future<void> rate() async {
    int stars = 0;
    String comment = '';
    final decision = await showDialog<(int, String)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Nilai penanganan'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                children: [
                  for (var score = 1; score <= 5; score++)
                    IconButton(
                      tooltip: '$score bintang',
                      color: amber,
                      onPressed: () => setDialogState(() => stars = score),
                      icon: Icon(
                        score <= stars ? Icons.star : Icons.star_border,
                      ),
                    ),
                ],
              ),
              TextField(
                onChanged: (value) => comment = value,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Komentar (opsional)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Nanti'),
            ),
            FilledButton(
              onPressed: stars == 0
                  ? null
                  : () => Navigator.pop(context, (stars, comment)),
              child: const Text('Kirim penilaian'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || decision == null) return;
    if (!await vm.rate(decision.$1, decision.$2) && mounted) {
      showMessage(context, vm.error ?? 'Penilaian belum tersimpan.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail komplain')),
    body: AsyncBody(
      model: vm,
      retry: vm.load,
      builder: (row) {
        final status = row.text('status');
        return RefreshIndicator(
          onRefresh: () async {
            await vm.load();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              Heading(
                row.text('category'),
                subtitle:
                    'KM-${row.id} · ${row.text('property_name')} · ${row.text('room_type')}',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: StatusBadge(status),
              ),
              const SizedBox(height: 12),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.text('description')),
                    if (row.records('photos').isNotEmpty) ...[
                      const SizedBox(height: 10),
                      GridView.count(
                        crossAxisCount: 3,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        childAspectRatio: 1,
                        children: [
                          for (final (index, image)
                              in row.records('photos').indexed)
                            FutureBuilder(
                              future: widget.repository.photo(
                                row.id,
                                photoId: image.id,
                              ),
                              builder: (context, snapshot) {
                                if (!snapshot.hasData) {
                                  return const Panel(
                                    child: Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                  );
                                }
                                return Material(
                                  clipBehavior: Clip.antiAlias,
                                  borderRadius: BorderRadius.circular(10),
                                  child: InkWell(
                                    onTap: () => openPhoto(
                                      context,
                                      'Foto masalah ${index + 1}',
                                      widget.repository.photo(
                                        row.id,
                                        photoId: image.id,
                                      ),
                                    ),
                                    child: Image.memory(
                                      snapshot.data!,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.broken_image_outlined,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (status == 'ready')
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Panel(
                    color: tint,
                    child: Text(
                      'Perbaikan dilaporkan tuntas. Periksa hasil sebelum mengonfirmasi.',
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              const Text(
                'Linimasa komplain',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Panel(
                child: Column(
                  children: [
                    for (final event in row.records('timeline'))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Glyph('16ea0', color: primary),
                        title: Text(event.text('note')),
                        subtitle: Text(timeLabel(event.text('created_at'))),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (row.has('handling_rating'))
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Penilaian penanganan · ${row.number('handling_rating')} dari 5 bintang',
                      ),
                      if (row.has('handling_comment'))
                        Text(row.text('handling_comment')),
                    ],
                  ),
                ),
              if (status == 'done' && !row.has('handling_rating'))
                SikosButton(
                  'Nilai penanganan',
                  onPressed: vm.busy ? null : rate,
                ),
              if (status == 'received')
                SikosButton(
                  'Ubah komplain',
                  onPressed: vm.busy
                      ? null
                      : () async {
                          final action = await Navigator.push<String>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ComplaintFormPage(
                                repository: widget.repository,
                                bookings: widget.bookings,
                                item: row,
                              ),
                            ),
                          );
                          if (!context.mounted) return;
                          if (action == 'deleted') {
                            Navigator.pop(context);
                          } else if (action == 'saved') {
                            await vm.load();
                          }
                        },
                ),
              if (status == 'ready')
                SikosButton(
                  'Konfirmasi selesai',
                  onPressed: vm.busy ? null : confirm,
                ),
              if (status == 'ready')
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: vm.busy ? null : reportNotResolved,
                    icon: const Icon(Icons.replay_outlined),
                    label: const Text('Belum sepenuhnya diselesaikan'),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

class _ComplaintPhotoTile extends StatelessWidget {
  const _ComplaintPhotoTile({
    required this.title,
    required this.bytes,
    required this.busy,
    required this.onRemove,
    required this.onOpen,
  });
  final String title;
  final Future<Uint8List> bytes;
  final bool busy;
  final VoidCallback onRemove;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      FutureBuilder<Uint8List>(
        future: bytes,
        builder: (context, snapshot) {
          if (snapshot.hasError || snapshot.data == null) {
            return const Panel(
              child: Center(child: Icon(Icons.broken_image_outlined)),
            );
          }
          return Material(
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: onOpen,
              child: Image.memory(
                snapshot.data!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.broken_image_outlined),
              ),
            ),
          );
        },
      ),
      Positioned(
        top: 4,
        right: 4,
        child: Material(
          color: Colors.white,
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: 'Hapus $title',
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
            onPressed: busy ? null : onRemove,
            icon: const Icon(Icons.close, size: 18),
          ),
        ),
      ),
    ],
  );
}

class ComplaintFormPage extends StatefulWidget {
  const ComplaintFormPage({
    super.key,
    required this.repository,
    required this.bookings,
    this.item,
  });
  final ComplaintRepository repository;
  final BookingRepository bookings;
  final RecordData? item;
  @override
  State<ComplaintFormPage> createState() => _ComplaintFormPageState();
}

class _ComplaintFormPageState extends State<ComplaintFormPage> {
  static const categories = [
    'Air & pipa',
    'Listrik & pencahayaan',
    'Internet',
    'Perabot',
    'Kebersihan',
    'Lainnya',
  ];
  late final vm = ComplaintFormViewModel(widget.repository, widget.bookings);
  late final leases = widget.item == null
      ? vm.activeLeases()
      : Future.value(<RecordData>[]);
  late final description = TextEditingController(
    text: widget.item?.text('description'),
  );
  late String? category = widget.item?.text('category');
  int? booking;
  final files = <XFile>[];
  late final existingPhotoIds =
      widget.item?.records('photos').map((entry) => entry.id).toList() ??
      <int>[];
  @override
  void dispose() {
    description.dispose();
    vm.dispose();
    super.dispose();
  }

  Future<void> save(int bookingId) async {
    final selectedCategory = category;
    if (selectedCategory == null || description.text.trim().length < 10) {
      showMessage(
        context,
        'Pilih kategori dan tulis deskripsi minimal 10 karakter.',
      );
      return;
    }
    final saved = await vm.save(
      booking: bookingId,
      category: selectedCategory,
      description: description.text.trim(),
      id: widget.item?.id,
      files: List.of(files),
      keepPhotoIds: widget.item == null ? null : List.of(existingPhotoIds),
    );
    if (mounted && saved) Navigator.pop(context, 'saved');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm,
    builder: (context, _) => FutureBuilder(
      future: leases,
      builder: (context, snapshot) {
        final editing = widget.item != null;
        final available = snapshot.data ?? [];
        final selected = editing
            ? widget.item!.number('booking_id')
            : booking ?? available.firstOrNull?.id;
        return Scaffold(
          appBar: AppBar(
            title: Text(editing ? 'Ubah komplain' : 'Form komplain'),
          ),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Heading(
                editing ? 'Ubah komplain' : 'Laporkan masalah',
                subtitle: editing
                    ? 'Laporan masih diterima dan belum diproses.'
                    : 'Buat laporan untuk kamar yang sedang disewa.',
              ),
              if (!editing && snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator(),
              if (snapshot.hasError)
                Text(
                  snapshot.error.toString(),
                  style: const TextStyle(color: red),
                ),
              if (!editing && snapshot.hasData && available.isEmpty)
                const EmptyMessage(
                  'Belum ada sewa aktif',
                  'Komplain tersedia selama masa sewa berlangsung.',
                ),
              if (selected != null) ...[
                if (editing)
                  Panel(
                    child: Text(
                      '${widget.item!.text('property_name')} · ${widget.item!.text('room_type')}',
                    ),
                  )
                else
                  DropdownButtonFormField<int>(
                    initialValue: selected,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Sewa aktif'),
                    items: available
                        .map(
                          (lease) => DropdownMenuItem(
                            value: lease.id,
                            child: Text(
                              '${lease.text('property_name')} · ${lease.text('room_type')}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => booking = value),
                  ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Kategori'),
                  items: {...categories, ?category}
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => category = value),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: description,
                  maxLength: 1500,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Deskripsi'),
                ),
                const Text(
                  'Foto masalah (opsional, maksimal 3)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                Builder(
                  builder: (context) {
                    final photoCount = existingPhotoIds.length + files.length;
                    return Column(
                      children: [
                        if (existingPhotoIds.isNotEmpty || files.isNotEmpty)
                          GridView.count(
                            crossAxisCount: 3,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            childAspectRatio: 0.82,
                            children: [
                              for (final (index, photoId)
                                  in existingPhotoIds.indexed)
                                _ComplaintPhotoTile(
                                  title: 'Foto tersimpan ${index + 1}',
                                  bytes: widget.repository.photo(
                                    widget.item!.id,
                                    photoId: photoId,
                                  ),
                                  busy: vm.busy,
                                  onRemove: () => setState(
                                    () => existingPhotoIds.remove(photoId),
                                  ),
                                  onOpen: () => openPhoto(
                                    context,
                                    'Foto komplain',
                                    widget.repository.photo(
                                      widget.item!.id,
                                      photoId: photoId,
                                    ),
                                  ),
                                ),
                              for (final (index, file) in files.indexed)
                                _ComplaintPhotoTile(
                                  title: file.name,
                                  bytes: file.readAsBytes(),
                                  busy: vm.busy,
                                  onRemove: () =>
                                      setState(() => files.remove(file)),
                                  onOpen: () => openPhoto(
                                    context,
                                    'Pratinjau foto ${index + 1}',
                                    file.readAsBytes(),
                                  ),
                                ),
                            ],
                          ),
                        const SizedBox(height: 8),
                        if (!vm.busy)
                          PhotoField(
                            enabled: photoCount < 3,
                            onChanged: (file) {
                              if (photoCount >= 3) {
                                showMessage(
                                  context,
                                  'Lampirkan maksimal 3 foto.',
                                );
                                return;
                              }
                              setState(() => files.add(file));
                            },
                          ),
                      ],
                    );
                  },
                ),
                if (editing)
                  TextButton(
                    onPressed: vm.busy
                        ? null
                        : () async {
                            if (!await confirmAction(
                              context,
                              'Hapus komplain?',
                              'Laporan dan linimasanya akan dihapus.',
                              'Hapus',
                            )) {
                              return;
                            }
                            final deleted = await vm.delete(widget.item!.id);
                            if (deleted && context.mounted) {
                              Navigator.pop(context, 'deleted');
                            }
                          },
                    child: const Text(
                      'Hapus komplain',
                      style: TextStyle(color: red),
                    ),
                  ),
              ],
              if (vm.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(vm.error!, style: const TextStyle(color: red)),
                ),
            ],
          ),
          bottomNavigationBar: selected == null
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: SikosButton(
                      editing ? 'Simpan perubahan' : 'Kirim komplain',
                      busy: vm.busy,
                      onPressed: () => save(selected),
                    ),
                  ),
                ),
        );
      },
    ),
  );
}
