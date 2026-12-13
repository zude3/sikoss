import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/repositories/billing_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../payment_labels.dart';
import '../view_models/billing_view_models.dart';
import 'proof_upload_page.dart';

class PaymentMethodPage extends StatefulWidget {
  const PaymentMethodPage({
    super.key,
    required this.repository,
    required this.billId,
  });
  final BillingRepository repository;
  final int billId;

  @override
  State<PaymentMethodPage> createState() => _PaymentMethodPageState();
}

class _PaymentMethodPageState extends State<PaymentMethodPage> {
  late final vm = PaymentMethodViewModel(widget.repository, widget.billId);
  String method = 'transfer_bank';
  Timer? countdown;
  int secondsLeft = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    countdown?.cancel();
    vm.dispose();
    super.dispose();
  }

  Future<void> load() => update(vm.load);

  Future<void> update(Future<bool> Function() operation) async {
    if (!await operation() || !mounted) return;
    countdown?.cancel();
    final active = vm.value?.$2
        .where((row) => row.text('status') == 'active')
        .firstOrNull;
    final initialSeconds = active?.number('seconds_left') ?? 0;
    setState(() => secondsLeft = initialSeconds);
    if (initialSeconds == 0) return;
    // Mulai dari sisa waktu server. Timer berhenti saat habis atau halaman ditutup.
    countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = initialSeconds - timer.tick;
      setState(() => secondsLeft = remaining > 0 ? remaining : 0);
      if (remaining <= 0) timer.cancel();
    });
  }

  String get timeLeft {
    final duration = Duration(seconds: secondsLeft);
    return [
      duration.inHours,
      duration.inMinutes.remainder(60),
      duration.inSeconds.remainder(60),
    ].map((part) => part.toString().padLeft(2, '0')).join(':');
  }

  Future<void> cancel(RecordData code) async {
    final confirmed = await confirmAction(
      context,
      'Batalkan kode pembayaran?',
      'Kamu dapat membuat kode baru setelah kode dibatalkan.',
      'Batalkan kode',
    );
    if (confirmed && mounted) await update(() => vm.cancel(code.id));
  }

  Future<void> upload(RecordData bill) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ProofUploadPage(repository: widget.repository, bill: bill),
      ),
    );
    if (changed == true && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Metode pembayaran'),
      actions: [
        IconButton(
          onPressed: load,
          icon: const Icon(Icons.refresh),
          tooltip: 'Segarkan kode',
        ),
      ],
    ),
    body: Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Panel(color: tint, child: Text(paymentSimulation)),
        ),
        Expanded(
          child: AsyncBody(
            model: vm,
            retry: load,
            builder: (data) {
              final (bill, codes) = data;
              final canPay = [
                'unpaid',
                'overdue',
              ].contains(bill.text('status'));
              final latest = codes.firstOrNull;
              final active =
                  secondsLeft > 0 && latest?.text('status') == 'active'
                  ? latest
                  : null;
              final expired =
                  latest?.text('status') == 'expired' ||
                  (latest?.text('status') == 'active' && secondsLeft == 0);
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (canPay) ...[
                    const Heading('Pilih metode'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (value, label) in [
                          ('transfer_bank', 'Transfer bank'),
                          ('ewallet', 'E-wallet'),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: method == value,
                            onSelected: vm.busy
                                ? null
                                : (_) => setState(() => method = value),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (expired) const Text('Kode kedaluwarsa'),
                  if (canPay)
                    SikosButton(
                      expired ? 'Buat kode baru' : 'Buat kode pembayaran',
                      busy: vm.busy,
                      onPressed: () => update(() => vm.create(method)),
                    ),
                  if (active != null) ...[
                    const SizedBox(height: 12),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Kode pembayaran simulasi'),
                          SelectableText(
                            active.text('code'),
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: active.text('code')),
                              );
                              if (context.mounted) {
                                showMessage(context, 'Kode disalin.');
                              }
                            },
                            icon: const Icon(Icons.copy_outlined),
                            label: const Text('Salin'),
                          ),
                          DetailsRow(
                            'Nominal kode',
                            rupiah(active.number('amount')),
                          ),
                          DetailsRow('Sisa waktu', timeLeft),
                          Text(
                            paymentInstructions(bill, active.text('method')),
                          ),
                          if (active.flag('amount_changed'))
                            const Text(
                              'Denda berubah, buat kode baru',
                              style: TextStyle(color: red),
                            ),
                          TextButton(
                            onPressed: vm.busy ? null : () => cancel(active),
                            child: const Text('Batalkan kode'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (vm.error case final error?)
                    Text(error, style: const TextStyle(color: red)),
                  if (canPay)
                    OutlinedButton(
                      onPressed: vm.busy ? null : () => upload(bill),
                      child: const Text('Sudah bayar? Unggah bukti'),
                    ),
                  const SizedBox(height: 12),
                  const Text(
                    'Riwayat kode',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (codes.isEmpty) const Text('Belum ada kode pembayaran.'),
                  for (final code in codes)
                    if (code.id != active?.id)
                      DetailsRow(
                        code.text('code'),
                        codeStatusLabel(
                          expired && code.id == latest?.id
                              ? 'expired'
                              : code.text('status'),
                        ),
                      ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}
