import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/services/device_service.dart';
import '../../../domain/models/record.dart';
import '../../catalog/view_models/catalog_view_model.dart'
    show CatalogLocationIssue, currentPosition;
import '../../core/photo_field.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/booking_view_models.dart';

String bookingCode(int id) => 'BK-${id.toString().padLeft(4, '0')}';

String lastLeaseDay(RecordData booking) {
  if (booking.has('checkout_on')) return dateLabel(booking.text('checkout_on'));
  final end = DateTime.tryParse(booking.text('ends_on'));
  return end == null
      ? '–'
      : dateLabel(isoDay(end.subtract(const Duration(days: 1))));
}

Future<bool> confirmFinishLease(BuildContext context) => confirmAction(
  context,
  'Selesaikan sewa sekarang?',
  'Kamar dilepas hari ini dan kamu bisa memberi ulasan. Tagihan dan booking perpanjangan yang sudah dibuat tetap tercatat.',
  'Ya, selesaikan sewa',
);

Future<void> openRoute(
  BuildContext context,
  RecordData location, {
  Position? origin,
}) async {
  final latitude = location.decimal('lat');
  final longitude = location.decimal('lng');
  if (latitude == null || longitude == null) {
    showMessage(context, 'Lokasi kos belum tersedia.');
    return;
  }
  final uri = Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    if (origin != null) 'origin': '${origin.latitude},${origin.longitude}',
    'destination': '$latitude,$longitude',
  });
  try {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        context.mounted) {
      showMessage(context, 'Aplikasi peta tidak dapat dibuka.');
    }
  } on PlatformException {
    if (context.mounted) {
      showMessage(context, 'Aplikasi peta tidak dapat dibuka.');
    }
  }
}

class BookingListPage extends StatefulWidget {
  const BookingListPage({super.key, required this.repository, this.onSearch});
  final BookingRepository repository;
  final VoidCallback? onSearch;
  @override
  State<BookingListPage> createState() => _BookingListPageState();
}

class _BookingListPageState extends State<BookingListPage> {
  late final vm = BookingListViewModel(widget.repository)..load();
  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AsyncBody(
    model: vm,
    retry: vm.load,
    builder: (rows) => RefreshIndicator(
      onRefresh: vm.load,
      child: ListView(
        padding: const EdgeInsets.all(20),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const Heading(
            'Booking saya',
            subtitle: 'Pantau semua pengajuan kamarmu.',
          ),
          Wrap(
            spacing: 7,
            children: [
              for (final status in [
                null,
                'pending',
                'approved',
                'rejected',
                'cancelled',
              ])
                ChoiceChip(
                  label: Text(status == null ? 'Semua' : statusLabel(status)),
                  selected: status == vm.status,
                  onSelected: vm.busy ? null : (_) => vm.filter(status),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (vm.error != null)
            Text(vm.error!, style: const TextStyle(color: red)),
          if (rows.isEmpty)
            const EmptyMessage(
              'Belum ada pengajuan',
              'Pengajuan booking akan muncul di sini.',
              icon: Icons.calendar_today_outlined,
            ),
          for (final booking in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const Glyph('16c29', color: primary),
                  title: Text(
                    booking.text('property_name'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${bookingCode(booking.id)} · ${booking.text('room_type')}\n${dateLabel(booking.text('starts_on'))}',
                  ),
                  trailing: StatusBadge(
                    booking.has('checkout_on')
                        ? 'done'
                        : booking.text('status'),
                  ),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => BookingDetailPage(
                          repository: widget.repository,
                          id: booking.id,
                        ),
                      ),
                    );
                    if (mounted) await vm.load();
                  },
                ),
              ),
            ),
          if (widget.onSearch != null)
            OutlinedButton(
              onPressed: widget.onSearch,
              child: const Text('Cari Kos'),
            ),
        ],
      ),
    ),
  );
}

class BookingFormPage extends StatefulWidget {
  const BookingFormPage({
    super.key,
    required this.repository,
    required this.property,
    this.type,
    this.booking,
    this.extensionOf,
  });
  final BookingRepository repository;
  final RecordData property;
  final RecordData? type;
  final RecordData? booking;
  final RecordData? extensionOf;
  @override
  State<BookingFormPage> createState() => _BookingFormPageState();
}

class _BookingFormPageState extends State<BookingFormPage> {
  late final vm = BookingFormViewModel(widget.repository);
  late DateTime starts = widget.extensionOf != null
      ? DateTime.parse(widget.extensionOf!.text('ends_on'))
      : widget.booking != null
      ? DateTime.parse(widget.booking!.text('starts_on'))
      : DateUtils.dateOnly(DateTime.now());
  late int months = widget.booking?.number('months') ?? 1;
  Future<RecordData>? availability;
  bool get editing => widget.booking != null;
  bool get extending => widget.extensionOf != null;
  RecordData? get existing => widget.booking ?? widget.extensionOf;
  int get roomId => existing?.number('type_id') ?? widget.type!.id;
  DateTime get displayEnd {
    final last = DateTime(starts.year, starts.month + months + 1, 0).day;
    final exclusive = DateTime(
      starts.year,
      starts.month + months,
      starts.day > last ? last : starts.day,
    );
    return exclusive.subtract(const Duration(days: 1));
  }

  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Future<void> selectDate() async {
    final min = DateUtils.dateOnly(DateTime.now());
    final max = DateTime(min.year + 1, min.month, min.day);
    final selected = await showDatePicker(
      context: context,
      firstDate: min,
      lastDate: max,
      initialDate: starts.isBefore(min) || starts.isAfter(max) ? min : starts,
    );
    if (mounted && selected != null) {
      setState(() {
        starts = selected;
        availability = null;
      });
    }
  }

  void checkAvailability() {
    final check = widget.repository.availability(
      roomId,
      isoDay(starts),
      months,
    );
    setState(() {
      availability = check;
    });
  }

  Future<void> submit() async {
    final saved = editing
        ? await vm.reschedule(
            widget.booking!.id,
            isoDay(starts),
            widget.booking!.number('version'),
          )
        : extending
        ? await vm.extend(widget.extensionOf!.id, months)
        : await vm.submit(roomId, isoDay(starts), months);
    if (!mounted || !saved) return;
    if (editing) {
      Navigator.pop(context, true);
    } else if (extending) {
      Navigator.pop(context, vm.value!.id);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => BookingDetailPage(
            repository: widget.repository,
            id: vm.value!.id,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm,
    builder: (context, _) {
      final name =
          existing?.text('property_name') ?? widget.property.text('name');
      final type = existing?.text('room_type') ?? widget.type!.text('name');
      final price =
          existing?.number('monthly_price') ?? widget.type!.number('price');
      return Scaffold(
        appBar: AppBar(
          title: Text(
            extending
                ? 'Perpanjang sewa'
                : editing
                ? 'Ubah tanggal booking'
                : 'Form booking',
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Heading(
              extending
                  ? 'Perpanjang sewa'
                  : editing
                  ? 'Ubah tanggal masuk'
                  : 'Ajukan booking',
              subtitle: extending
                  ? 'Periode tambahan dimulai setelah sewa sekarang berakhir.'
                  : editing
                  ? 'Perubahan tersedia selama booking masih menunggu.'
                  : 'Cek tanggal dan durasi sebelum mengajukan.',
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
                          name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '$type · ${rupiah(price)} / bulan',
                          style: const TextStyle(color: muted),
                        ),
                      ],
                    ),
                  ),
                  if ((widget.type?.number('available') ?? 0) > 0)
                    const StatusBadge('available', label: 'Tersedia'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Tanggal mulai',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 5),
            OutlinedButton(
              onPressed: vm.busy || extending ? null : selectDate,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(dateLabel(isoDay(starts))),
                  const Glyph('227fe', color: primary),
                ],
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              initialValue: months,
              decoration: const InputDecoration(labelText: 'Durasi sewa'),
              items: [
                for (var i = 1; i <= 12; i++)
                  DropdownMenuItem(value: i, child: Text('$i bulan')),
              ],
              onChanged: editing || vm.busy
                  ? null
                  : (value) => setState(() {
                      months = value!;
                      availability = null;
                    }),
            ),
            const SizedBox(height: 12),
            Panel(
              child: Column(
                children: [
                  DetailsRow('Mulai sewa', dateLabel(isoDay(starts))),
                  DetailsRow('Hari terakhir', dateLabel(isoDay(displayEnd))),
                  DetailsRow('Tarif bulanan', rupiah(price)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: vm.busy ? null : checkAvailability,
              icon: const Icon(Icons.event_available_outlined),
              label: const Text('Cek ketersediaan'),
            ),
            if (availability != null)
              FutureBuilder<RecordData>(
                future: availability,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError) {
                    return Text(
                      snapshot.error.toString(),
                      style: const TextStyle(color: red),
                    );
                  }
                  final result = snapshot.requireData;
                  final suggestions = result.records('suggestions');
                  if (result.flag('available')) {
                    return const Panel(
                      color: tint,
                      child: Text('Kamar tersedia untuk periode ini.'),
                    );
                  }
                  return Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Kamar tidak tersedia untuk periode ini.'),
                        if (!extending && suggestions.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          const Text('Alternatif tanggal mulai'),
                          for (final suggestion in suggestions)
                            TextButton(
                              onPressed: vm.busy
                                  ? null
                                  : () => setState(() {
                                      starts = DateTime.parse(
                                        suggestion.text('starts_on'),
                                      );
                                      availability = null;
                                    }),
                              child: Text(
                                'Pakai ${dateLabel(suggestion.text('starts_on'))}',
                              ),
                            ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            const SizedBox(height: 12),
            const Panel(
              color: tint,
              child: Text(
                'Status awal Menunggu. Server akan memeriksa ulang ketersediaan kamar untuk periode yang dipilih.',
              ),
            ),
            if (vm.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(vm.error!, style: const TextStyle(color: red)),
              ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: SikosButton(
              extending
                  ? 'Ajukan perpanjangan'
                  : editing
                  ? 'Simpan tanggal baru'
                  : 'Ajukan booking',
              onPressed: submit,
              busy: vm.busy,
            ),
          ),
        ),
      );
    },
  );
}

class BookingDetailPage extends StatefulWidget {
  const BookingDetailPage({
    super.key,
    required this.repository,
    required this.id,
  });
  final BookingRepository repository;
  final int id;
  @override
  State<BookingDetailPage> createState() => _BookingDetailPageState();
}

class _BookingDetailPageState extends State<BookingDetailPage> {
  late final vm = BookingDetailViewModel(widget.repository, widget.id);
  Timer? _poll;
  bool _findingLocation = false;
  bool _exportingPdf = false;
  @override
  void initState() {
    super.initState();
    vm.load();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) {
      if (vm.value?.text('status') == 'pending' &&
          (ModalRoute.of(context)?.isCurrent ?? false)) {
        vm.load();
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    vm.dispose();
    super.dispose();
  }

  Future<void> cancel() async {
    final booking = vm.value!;
    if (!await confirmAction(
      context,
      'Batalkan booking?',
      'Kamar akan dilepas. Riwayat booking tetap bisa dilihat.',
      'Ya, batalkan',
    )) {
      return;
    }
    await vm.cancel(booking.number('version'));
    if (mounted && vm.error != null) {
      showMessage(context, vm.error!);
      await vm.load();
    }
  }

  Future<void> finish(RecordData booking) async {
    if (!await confirmFinishLease(context) || !mounted) return;
    final saved = await vm.finish(booking.number('version'));
    if (!mounted) return;
    if (saved) {
      showMessage(
        context,
        'Sewa selesai. Kamu bisa memberi ulasan dari Beranda.',
      );
    } else {
      showMessage(context, vm.error ?? 'Sewa belum dapat diselesaikan.');
    }
  }

  Future<void> exportPdf(RecordData booking) async {
    final share = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('Simpan PDF'),
              onTap: () => Navigator.pop(sheetContext, false),
            ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('Bagikan PDF'),
              onTap: () => Navigator.pop(sheetContext, true),
            ),
          ],
        ),
      ),
    );
    if (!mounted || share == null) return;

    final room = booking.has('room_label')
        ? booking.text('room_label')
        : booking.text('room_type');
    setState(() => _exportingPdf = true);
    try {
      final exported = await DeviceService().exportBookingPdf(
        share: share,
        code: bookingCode(booking.id),
        property: booking.text('property_name'),
        room: room,
        startsOn: dateLabel(booking.text('starts_on')),
        lastDay: lastLeaseDay(booking),
      );
      if (mounted && !share && exported) {
        showMessage(context, 'PDF konfirmasi booking sudah disimpan.');
      }
    } on PlatformException catch (error) {
      if (mounted) {
        showMessage(context, error.message ?? 'PDF gagal diekspor.');
      }
    } on MissingPluginException {
      if (mounted) showMessage(context, 'Ekspor PDF tersedia di Android.');
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> routeFromHere(RecordData booking) async {
    setState(() => _findingLocation = true);
    try {
      final position = await currentPosition();
      if (mounted) await openRoute(context, booking, origin: position);
    } on CatalogLocationIssue catch (error) {
      if (mounted) showMessage(context, error.message);
    } on Exception {
      if (mounted) showMessage(context, 'Lokasi perangkat belum dapat dibaca.');
    } finally {
      if (mounted) setState(() => _findingLocation = false);
    }
  }

  Future<void> reschedule(RecordData booking) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BookingFormPage(
          repository: widget.repository,
          property: booking,
          booking: booking,
        ),
      ),
    );
    if (mounted && changed == true) await vm.load();
  }

  Future<void> openExtension(int id) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            BookingDetailPage(repository: widget.repository, id: id),
      ),
    );
    if (mounted) await vm.load();
  }

  Future<void> extend(RecordData booking) async {
    final extensionId = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => BookingFormPage(
          repository: widget.repository,
          property: booking,
          extensionOf: booking,
        ),
      ),
    );
    if (!mounted || extensionId == null) return;
    await openExtension(extensionId);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail booking')),
    bottomNavigationBar: ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        final booking = vm.value;
        if (booking == null) return const SizedBox.shrink();
        final status = booking.text('status');
        final canEdit = status == 'pending' && !booking.has('extension_of');
        if (!canEdit && status != 'approved') {
          return const SizedBox.shrink();
        }
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: status == 'approved'
                ? SikosButton(
                    _exportingPdf ? 'Menyiapkan PDF…' : 'Ekspor PDF booking',
                    onPressed: _exportingPdf ? null : () => exportPdf(booking),
                  )
                : SikosButton(
                    'Ubah tanggal booking',
                    onPressed: vm.busy ? null : () => reschedule(booking),
                  ),
          ),
        );
      },
    ),
    body: AsyncBody(
      model: vm,
      retry: vm.load,
      builder: (booking) {
        final status = booking.text('status');
        final complaints = booking.records('complaints');
        return RefreshIndicator(
          onRefresh: () async {
            await vm.load();
          },
          child: ListView(
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Heading(
                bookingCode(booking.id),
                subtitle: 'Pengajuan booking kamu',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: StatusBadge(
                  booking.has('checkout_on') ? 'done' : status,
                ),
              ),
              const SizedBox(height: 12),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      booking.text('property_name'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 7),
                    DetailsRow(
                      'Kamar',
                      {
                        booking.text('room_type'),
                        booking.text('room_label'),
                      }.where((value) => value.isNotEmpty).join(' · '),
                    ),
                    DetailsRow(
                      'Tanggal mulai',
                      dateLabel(booking.text('starts_on')),
                    ),
                    DetailsRow('Durasi', '${booking.number('months')} bulan'),
                    if (booking.has('checkout_on'))
                      DetailsRow(
                        'Checkout',
                        dateLabel(booking.text('checkout_on')),
                      )
                    else
                      DetailsRow('Hari terakhir', lastLeaseDay(booking)),
                    if (booking.has('extension_of'))
                      DetailsRow(
                        'Perpanjangan dari',
                        bookingCode(booking.number('extension_of')),
                      ),
                  ],
                ),
              ),
              if (complaints.isNotEmpty) ...[
                const SizedBox(height: 15),
                const Text(
                  'Komplain booking',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final complaint in complaints)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            complaint.text('category'),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(complaint.text('description')),
                          const SizedBox(height: 8),
                          StatusBadge(complaint.text('status')),
                          if (complaint.records('photos').isNotEmpty) ...[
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
                                    in complaint.records('photos').indexed)
                                  FutureBuilder(
                                    future: widget.repository.complaintPhoto(
                                      complaint.id,
                                      image.id,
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
                                            'Foto komplain ${index + 1}',
                                            widget.repository.complaintPhoto(
                                              complaint.id,
                                              image.id,
                                            ),
                                          ),
                                          child: Image.memory(
                                            snapshot.data!,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) =>
                                                const Icon(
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
                  ),
              ],
              const SizedBox(height: 15),
              const Text(
                'Riwayat status',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Panel(
                child: Column(
                  children: [
                    for (final entry in booking.records('timeline'))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Glyph('16ea0', size: 18, color: primary),
                        title: Text(statusLabel(entry.text('status'))),
                        subtitle: Text(
                          '${timeLabel(entry.text('created_at'))}\n${entry.text('note')}',
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (status == 'pending')
                Panel(
                  color: tint,
                  child: Text(
                    booking.has('extension_of')
                        ? 'Perpanjangan mengikuti akhir masa sewa sebelumnya. SiKos sedang memeriksa periode tambahan.'
                        : 'Jadwal masih bisa diubah. SiKos akan memperbarui status setelah pemeriksaan kamar.',
                  ),
                ),
              if (booking.flag('can_finish'))
                OutlinedButton(
                  onPressed: vm.busy ? null : () => finish(booking),
                  child: const Text('Selesaikan sewa'),
                ),
              if (booking.flag('can_cancel')) ...[
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: vm.busy ? null : cancel,
                  child: const Text(
                    'Batalkan booking',
                    style: TextStyle(color: red),
                  ),
                ),
              ],
              if (status == 'approved') ...[
                if (booking.flag('can_extend'))
                  OutlinedButton(
                    onPressed: vm.busy ? null : () => extend(booking),
                    child: const Text('Perpanjang sewa'),
                  ),
                if (booking.has('next_extension_id'))
                  OutlinedButton(
                    onPressed: () =>
                        openExtension(booking.number('next_extension_id')),
                    child: const Text('Lihat perpanjangan'),
                  ),
                OutlinedButton.icon(
                  onPressed: _findingLocation
                      ? null
                      : () => routeFromHere(booking),
                  icon: const Glyph('4d5aa', color: primary),
                  label: Text(
                    _findingLocation
                        ? 'Mencari lokasi…'
                        : 'Rute ke kos dari lokasi saya',
                  ),
                ),
              ],
              if (vm.error != null)
                Text(vm.error!, style: const TextStyle(color: red)),
            ],
          ),
        );
      },
    ),
  );
}
