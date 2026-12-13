import 'dart:async';

import 'package:flutter/material.dart';

import '../../../data/repositories/billing_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../view_models/billing_view_models.dart';

String extensionLabel(String status) =>
    const {
      'pending': 'Menunggu',
      'approved': 'Disetujui',
      'rejected': 'Ditolak',
      'cancelled': 'Dibatalkan',
    }[status] ??
    status;

class ExtensionPage extends StatefulWidget {
  const ExtensionPage({
    super.key,
    required this.repository,
    required this.billId,
  });
  final BillingRepository repository;
  final int billId;

  @override
  State<ExtensionPage> createState() => _ExtensionPageState();
}

class _ExtensionPageState extends State<ExtensionPage> {
  late final vm = ExtensionViewModel(widget.repository, widget.billId);
  final form = GlobalKey<FormState>();
  final reason = TextEditingController();
  DateTime? requested;
  String? dateError;
  Timer? pulse;

  @override
  void initState() {
    super.initState();
    vm.load();
    pulse = Timer.periodic(const Duration(seconds: 5), (_) {
      if (vm.value?.$2.any((item) => item.text('status') == 'pending') ??
          false) {
        vm.load();
      }
    });
  }

  @override
  void dispose() {
    pulse?.cancel();
    reason.dispose();
    vm.dispose();
    super.dispose();
  }

  Future<void> pickDate(DateTime due, int maxDays) async {
    final first = DateUtils.addDaysToDate(due, 1);
    final last = DateUtils.addDaysToDate(due, maxDays);
    final date = await showDatePicker(
      context: context,
      initialDate: requested ?? first,
      firstDate: first,
      lastDate: last,
    );
    if (mounted && date != null) {
      setState(() {
        requested = date;
        dateError = null;
      });
    }
  }

  Future<void> submit() async {
    final validReason = form.currentState!.validate();
    final date = requested;
    setState(() => dateError = date == null ? 'Pilih tanggal baru.' : null);
    if (!validReason || date == null) return;
    if (await vm.request(isoDay(date), reason.text.trim()) && mounted) {
      reason.clear();
      setState(() => requested = null);
    }
  }

  Future<void> cancel(RecordData item) async {
    final confirmed = await confirmAction(
      context,
      'Batalkan pengajuan?',
      'Batas jatuh tempo tagihan tetap sama.',
      'Batalkan pengajuan',
    );
    if (confirmed && mounted) await vm.cancel(item.id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Perpanjangan jatuh tempo')),
    body: AsyncBody(
      model: vm,
      retry: vm.load,
      builder: (data) {
        final (bill, history) = data;
        final due = DateTime.tryParse(bill.text('due_on'));
        final maxDays = bill.number('extension_max_days');
        return RefreshIndicator(
          onRefresh: () async {
            await vm.load();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              Heading(
                'Perpanjangan jatuh tempo',
                subtitle:
                    "Jatuh tempo saat ini ${dateLabel(bill.text('due_on'))}.",
              ),
              if (bill.flag('can_extend') && due != null && maxDays > 0)
                Panel(
                  child: Form(
                    key: form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tanggal baru maksimal $maxDays hari setelah jatuh tempo. Keputusan diproses oleh simulator.',
                        ),
                        OutlinedButton(
                          onPressed: vm.busy
                              ? null
                              : () => pickDate(due, maxDays),
                          child: Text(
                            requested == null
                                ? 'Pilih tanggal baru'
                                : dateLabel(isoDay(requested!)),
                          ),
                        ),
                        if (dateError case final error?)
                          Text(error, style: const TextStyle(color: red)),
                        TextFormField(
                          controller: reason,
                          enabled: !vm.busy,
                          maxLength: 255,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Alasan',
                          ),
                          validator: (value) => (value?.trim().length ?? 0) < 10
                              ? 'Alasan minimal 10 karakter.'
                              : null,
                        ),
                        SikosButton(
                          'Kirim pengajuan',
                          onPressed: vm.busy ? null : submit,
                        ),
                      ],
                    ),
                  ),
                ),
              if (vm.error case final error?)
                Text(error, style: const TextStyle(color: red)),
              const SizedBox(height: 16),
              const Text(
                'Riwayat pengajuan',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              if (history.isEmpty) const Text('Belum ada pengajuan.'),
              for (final item in history)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StatusBadge(
                          item.text('status'),
                          label: extensionLabel(item.text('status')),
                        ),
                        DetailsRow(
                          'Tanggal lama',
                          dateLabel(item.text('previous_due_on')),
                        ),
                        DetailsRow(
                          'Tanggal diminta',
                          dateLabel(item.text('requested_due_on')),
                        ),
                        Text(item.text('reason')),
                        if (item.has('decision_note'))
                          Text(item.text('decision_note')),
                        if (item.text('status') == 'pending')
                          TextButton(
                            onPressed: vm.busy ? null : () => cancel(item),
                            child: const Text('Batalkan pengajuan'),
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
