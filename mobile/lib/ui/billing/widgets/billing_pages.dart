import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../data/repositories/billing_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/photo_field.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../billing_amounts.dart';
import '../view_models/billing_view_models.dart';
import 'extension_page.dart';
import 'quote_page.dart';
import 'receipt_page.dart';

String invoiceCode(int id) => 'INV-${id.toString().padLeft(4, '0')}';

class BillingListPage extends StatefulWidget {
  const BillingListPage({
    super.key,
    required this.repository,
    required this.tenantName,
  });
  final BillingRepository repository;
  final String tenantName;
  @override
  State<BillingListPage> createState() => _BillingListPageState();
}

class _BillingListPageState extends State<BillingListPage> {
  late final vm = BillingListViewModel(widget.repository)..load();
  String? status;
  int? paymentYear;
  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Future<void> open(RecordData bill) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BillingDetailPage(
          repository: widget.repository,
          id: bill.id,
          tenantName: widget.tenantName,
        ),
      ),
    );
    if (mounted) await vm.load();
  }

  @override
  Widget build(BuildContext context) => AsyncBody(
    model: vm,
    retry: vm.load,
    builder: (all) {
      final unpaid =
          all
              .where(
                (bill) => ['unpaid', 'overdue'].contains(bill.text('status')),
              )
              .toList()
            ..sort((a, b) => a.text('due_on').compareTo(b.text('due_on')));
      int? yearOf(RecordData bill) =>
          DateTime.tryParse(bill.text('paid_at'))?.year;
      final paymentYears = {
        for (final bill in all)
          if (bill.text('status') == 'paid' && yearOf(bill) != null)
            yearOf(bill)!,
      }.toList()..sort((a, b) => b.compareTo(a));
      final selectedYear =
          status == 'paid' && paymentYears.contains(paymentYear)
          ? paymentYear
          : null;
      final rows = all.where(
        (bill) =>
            (status == null || bill.text('status') == status) &&
            (selectedYear == null || yearOf(bill) == selectedYear),
      );
      return RefreshIndicator(
        onRefresh: () async {
          await vm.load();
        },
        child: ListView(
          padding: const EdgeInsets.all(20),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Heading(
              'Tagihan sewa',
              subtitle: all.isEmpty
                  ? 'Tagihan muncul setelah booking disetujui.'
                  : all.first.text('property_name'),
            ),
            if (unpaid.isNotEmpty && status != 'paid')
              InkWell(
                onTap: () => open(unpaid.first),
                borderRadius: BorderRadius.circular(16),
                child: Ink(
                  decoration: BoxDecoration(
                    gradient: gradient,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'JATUH TEMPO ${dateLabel(unpaid.first.text('due_on')).toUpperCase()}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          billedTotal(unpaid.first),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Tagihan ${billingPeriod(unpaid.first.text('starts_on'))} · ${statusLabel(unpaid.first.text('status'))}',
                          style: const TextStyle(color: Colors.white),
                        ),
                        Text(
                          "Tagihan pokok ${rupiah(unpaid.first.number('amount'))} · "
                          "${feeLabel(unpaid.first)} ${rupiah(unpaid.first.number('late_fee'))}",
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  status == 'paid' ? 'Riwayat pembayaran' : 'Daftar tagihan',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => status = status == 'paid' ? null : 'paid'),
                  child: Text(status == 'paid' ? 'Semua tagihan' : 'Riwayat'),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final value in [
                  null,
                  'unpaid',
                  'verifying',
                  'paid',
                  'overdue',
                ])
                  ChoiceChip(
                    label: Text(value == null ? 'Semua' : statusLabel(value)),
                    selected: status == value,
                    onSelected: (_) => setState(() => status = value),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (status == 'paid' && paymentYears.isNotEmpty)
              DropdownButton<int>(
                value: selectedYear ?? 0,
                isExpanded: true,
                onChanged: (value) =>
                    setState(() => paymentYear = value == 0 ? null : value),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('Semua tahun')),
                  for (final year in paymentYears)
                    DropdownMenuItem(value: year, child: Text('$year')),
                ],
              ),
            if (rows.isEmpty)
              EmptyMessage(
                'Belum ada tagihan',
                status == null
                    ? 'Tagihan akan muncul di sini.'
                    : 'Tidak ada tagihan dengan status ini.',
              ),
            for (final bill in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Panel(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Glyph('ecadc', color: primary),
                    title: Text(
                      billingPeriod(bill.text('starts_on')),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      "Total bayar ${billedTotal(bill)} · ${dateLabel(bill.text('due_on'))}\n"
                      "Tagihan pokok ${rupiah(bill.number('amount'))} · "
                      "${feeLabel(bill)} ${rupiah(bill.number('late_fee'))}",
                    ),
                    trailing: StatusBadge(bill.text('status')),
                    onTap: () => open(bill),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class BillingDetailPage extends StatefulWidget {
  const BillingDetailPage({
    super.key,
    required this.repository,
    required this.id,
    required this.tenantName,
  });
  final BillingRepository repository;
  final int id;
  final String tenantName;
  @override
  State<BillingDetailPage> createState() => _BillingDetailPageState();
}

class _BillingDetailPageState extends State<BillingDetailPage> {
  late final vm = BillingDetailViewModel(widget.repository, widget.id);
  Timer? pulse;
  @override
  void initState() {
    super.initState();
    vm.load();
    pulse = Timer.periodic(const Duration(seconds: 5), (_) {
      if ((vm.value?.text('status') == 'verifying' ||
              vm.value?.text('extension_status') == 'pending') &&
          (ModalRoute.of(context)?.isCurrent ?? false)) {
        vm.load();
      }
    });
  }

  @override
  void dispose() {
    pulse?.cancel();
    vm.dispose();
    super.dispose();
  }

  Future<void> remove() async {
    if (!await confirmAction(
      context,
      'Hapus bukti pembayaran?',
      'Kamu dapat mengunggah bukti baru setelah penghapusan.',
      'Hapus bukti',
    )) {
      return;
    }
    if (!await vm.deleteProof() && mounted) {
      showMessage(context, vm.error ?? 'Bukti tidak dapat dihapus.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail tagihan')),
    body: AsyncBody(
      model: vm,
      retry: vm.load,
      builder: (bill) {
        final status = bill.text('status');
        return RefreshIndicator(
          onRefresh: () async {
            await vm.load();
          },
          child: ListView(
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Heading(
                'Tagihan ${billingPeriod(bill.text('starts_on'))}',
                subtitle:
                    '${invoiceCode(bill.id)} · ${bill.text('property_name')}',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: StatusBadge(status),
              ),
              const SizedBox(height: 12),
              Panel(
                color: tint,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'TOTAL PEMBAYARAN',
                      style: TextStyle(
                        color: primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      billedTotal(bill),
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    BillingAmounts(bill),
                    Text('Jatuh tempo ${dateLabel(bill.text('due_on'))}'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Panel(
                child: Column(
                  children: [
                    DetailsRow('Kamar', bill.text('room_type')),
                    DetailsRow(
                      'Awal periode',
                      dateLabel(bill.text('starts_on')),
                    ),
                    DetailsRow(
                      'Akhir periode',
                      dateLabel(
                        isoDay(
                          DateTime.parse(bill.text('ends_on'))
                              .subtract(const Duration(days: 1)),
                        ),
                      ),
                    ),
                    DetailsRow(
                      'Rekening tujuan',
                      bill.has('account_number')
                          ? [
                              bill.text('bank'),
                              bill.text('account_number'),
                            ].where((part) => part.isNotEmpty).join(' · ')
                          : 'Hubungi pemilik kos',
                    ),
                    DetailsRow('Penerima', bill.text('owner_name')),
                    if (status == 'paid')
                      DetailsRow(
                        'Diverifikasi',
                        timeLabel(bill.text('paid_at')),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (bill.has('extension_id'))
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Pengajuan perpanjangan terakhir'),
                      StatusBadge(
                        bill.text('extension_status'),
                        label: extensionLabel(bill.text('extension_status')),
                      ),
                      DetailsRow(
                        'Tanggal diminta',
                        dateLabel(bill.text('extension_requested_due_on')),
                      ),
                      if (bill.has('extension_decision_note'))
                        Text(bill.text('extension_decision_note')),
                    ],
                  ),
                ),
              if (bill.has('proof_reason'))
                Panel(
                  color: const Color(0xFFF9E7E3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Bukti sebelumnya ditolak',
                        style: TextStyle(
                          color: red,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(bill.text('proof_reason')),
                    ],
                  ),
                ),
              if (bill.has('proof_id'))
                TextButton.icon(
                  onPressed: () => openPhoto(
                    context,
                    'Bukti pembayaran',
                    widget.repository.proof(bill.id),
                  ),
                  icon: const Icon(Icons.image_outlined),
                  label: Text(
                    bill.text('proof_name').isEmpty
                        ? 'Lihat bukti pembayaran'
                        : bill.text('proof_name'),
                  ),
                ),
              if (bill.has('proof_id') &&
                  (status == 'verifying' ||
                      bill.text('proof_status') == 'rejected'))
                OutlinedButton(
                  onPressed: vm.busy ? null : remove,
                  child: const Text(
                    'Hapus bukti',
                    style: TextStyle(color: red),
                  ),
                ),
              if (status == 'unpaid' || status == 'overdue')
                OutlinedButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => QuotePage(
                        repository: widget.repository,
                        billId: bill.id,
                      ),
                    ),
                  ),
                  child: const Text('Simulasi pelunasan'),
                ),
              if (bill.flag('can_extend') || bill.has('extension_id'))
                OutlinedButton(
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ExtensionPage(
                          repository: widget.repository,
                          billId: bill.id,
                        ),
                      ),
                    );
                    if (mounted) await vm.load();
                  },
                  child: Text(
                    bill.flag('can_extend')
                        ? 'Ajukan perpanjangan'
                        : 'Riwayat perpanjangan',
                  ),
                ),
              if (status != 'paid')
                SikosButton(
                  bill.has('proof_id')
                      ? 'Ganti bukti pembayaran'
                      : 'Unggah bukti pembayaran',
                  onPressed: vm.busy
                      ? null
                      : () async {
                          final changed = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ProofUploadPage(
                                repository: widget.repository,
                                bill: bill,
                              ),
                            ),
                          );
                          if (mounted && changed == true) await vm.load();
                        },
                ),
              if (status == 'paid')
                SikosButton(
                  'Lihat kuitansi',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReceiptPage(
                        bill: bill,
                        tenantName: widget.tenantName,
                      ),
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

class ProofUploadPage extends StatefulWidget {
  const ProofUploadPage({
    super.key,
    required this.repository,
    required this.bill,
  });
  final BillingRepository repository;
  final RecordData bill;
  @override
  State<ProofUploadPage> createState() => _ProofUploadPageState();
}

class _ProofUploadPageState extends State<ProofUploadPage> {
  late final vm = ProofUploadViewModel(widget.repository, widget.bill.id);
  XFile? file;
  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Unggah bukti')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Heading(
            'Unggah bukti',
            subtitle:
                'Tagihan ${billingPeriod(widget.bill.text('starts_on'))} · ${billedTotal(widget.bill)}',
          ),
          Panel(child: BillingAmounts(widget.bill)),
          PhotoField(
            file: file,
            allowWebp: true,
            onChanged: (value) => setState(() => file = value),
            onRemove: () => setState(() => file = null),
          ),
          const SizedBox(height: 12),
          const Panel(
            color: tint,
            child: Text(
              'Bukti dapat diganti atau dihapus saat menunggu verifikasi atau setelah ditolak.',
            ),
          ),
          if (vm.error != null)
            Text(vm.error!, style: const TextStyle(color: red)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SikosButton(
            'Kirim bukti pembayaran',
            busy: vm.busy,
            onPressed: file == null
                ? null
                : () async {
                    final saved = await vm.upload(file!);
                    if (saved && context.mounted) Navigator.pop(context, true);
                  },
          ),
        ),
      ),
    ),
  );
}
