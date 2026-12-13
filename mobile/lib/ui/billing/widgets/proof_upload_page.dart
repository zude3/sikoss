import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../data/repositories/billing_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/photo_field.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../billing_amounts.dart';
import '../view_models/billing_view_models.dart';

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
            eyebrow: 'SIMULASI PEMBAYARAN',
            subtitle:
                'Tagihan ${billingPeriod(widget.bill.text('starts_on'))} · ${billedTotal(widget.bill)}',
          ),
          Panel(child: BillingAmounts(widget.bill)),
          if (widget.bill.has('used_payment_code'))
            DetailsRow(
              'Kode terpakai (simulasi)',
              widget.bill.text('used_payment_code'),
            ),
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
              'Gunakan foto JPG, PNG, atau WebP maksimal 5 MB. '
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
