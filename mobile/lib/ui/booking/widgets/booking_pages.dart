import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/services/device_service.dart';
import '../../../domain/models/record.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/booking_view_models.dart';

String bookingCode(int id) => 'BK-${id.toString().padLeft(4, '0')}';

Future<void> openRoute(BuildContext context, RecordData location) async {
  final target = '${location.decimal('lat')},${location.decimal('lng')}';
  final uri = Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': target,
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
                  trailing: StatusBadge(booking.text('status')),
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
  });
  final BookingRepository repository;
  final RecordData property;
  final RecordData? type;
  final RecordData? booking;
  @override
  State<BookingFormPage> createState() => _BookingFormPageState();
}

class _BookingFormPageState extends State<BookingFormPage> {
  late final vm = BookingFormViewModel(widget.repository);
  late DateTime starts = widget.booking == null
      ? DateUtils.dateOnly(DateTime.now())
      : DateTime.parse(widget.booking!.text('starts_on'));
  late int months = widget.booking?.number('months') ?? 1;
  bool get editing => widget.booking != null;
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
    if (mounted && selected != null) setState(() => starts = selected);
  }

  Future<void> submit() async {
    final saved = editing
        ? await vm.reschedule(
            widget.booking!.id,
            isoDay(starts),
            widget.booking!.number('version'),
          )
        : await vm.submit(widget.type!.id, isoDay(starts), months);
    if (!mounted || !saved) return;
    if (editing) {
      Navigator.pop(context, true);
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
      final name = editing
          ? widget.booking!.text('property_name')
          : widget.property.text('name');
      final type = editing
          ? widget.booking!.text('room_type')
          : widget.type!.text('name');
      final price = editing
          ? widget.booking!.number('monthly_price')
          : widget.type!.number('price');
      return Scaffold(
        appBar: AppBar(
          title: Text(editing ? 'Ubah tanggal booking' : 'Form booking'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Heading(
              editing ? 'Ubah tanggal masuk' : 'Ajukan booking',
              subtitle: editing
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
                  if (!editing && widget.type!.number('available') > 0)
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
              onPressed: vm.busy ? null : selectDate,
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
                  : (value) => setState(() => months = value!),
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
              editing ? 'Simpan tanggal baru' : 'Ajukan booking',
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

  Future<void> calendar(RecordData booking) async {
    try {
      await DeviceService().addCalendar(
        title: 'Masuk kos · ${booking.text('property_name')}',
        location: booking.text('address'),
        startDate: booking.text('starts_on'),
      );
    } on PlatformException {
      if (mounted) {
        showMessage(
          context,
          'Kalender perangkat tidak tersedia. Gunakan tombol rute jika diperlukan.',
        );
      }
    } on MissingPluginException {
      if (mounted) {
        showMessage(context, 'Fitur kalender tersedia pada Android.');
      }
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail booking')),
    bottomNavigationBar: ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        final booking = vm.value;
        if (booking == null) return const SizedBox.shrink();
        final status = booking.text('status');
        if (status != 'pending' && status != 'approved') {
          return const SizedBox.shrink();
        }
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: status == 'approved'
                ? SikosButton(
                    'Tambah ke kalender',
                    onPressed: () => calendar(booking),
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
                child: StatusBadge(status),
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
                  ],
                ),
              ),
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
                const Panel(
                  color: tint,
                  child: Text(
                    'Jadwal masih bisa diubah. SiKos akan memperbarui status setelah pemeriksaan kamar.',
                  ),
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
                OutlinedButton.icon(
                  onPressed: () => openRoute(context, booking),
                  icon: const Glyph('4d5aa', color: primary),
                  label: const Text('Buka rute ke kos'),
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
