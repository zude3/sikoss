import 'package:flutter/material.dart';

import '../../../data/repositories/billing_repository.dart';
import '../../core/widgets.dart';
import '../billing_amounts.dart';
import '../view_models/billing_view_models.dart';

class QuotePage extends StatefulWidget {
  const QuotePage({super.key, required this.repository, required this.billId});
  final BillingRepository repository;
  final int billId;

  @override
  State<QuotePage> createState() => _QuotePageState();
}

class _QuotePageState extends State<QuotePage> {
  late final vm = QuoteViewModel(widget.repository, widget.billId);
  final today = DateUtils.dateOnly(DateTime.now());
  late DateTime selected = today;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Future<bool> load() => vm.load(isoDay(selected));

  void select(DateTime date) {
    if (vm.busy) return;
    setState(() => selected = date);
    load();
  }

  Future<void> pickDate() async {
    final month = DateTime(today.year, today.month + 3);
    final lastDay = DateUtils.getDaysInMonth(month.year, month.month);
    final date = await showDatePicker(
      context: context,
      initialDate: selected,
      firstDate: today,
      lastDate: DateTime(
        month.year,
        month.month,
        today.day > lastDay ? lastDay : today.day,
      ),
    );
    if (mounted && date != null) select(date);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Simulasi pelunasan')),
    body: ListenableBuilder(
      listenable: vm,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Heading(
            'Pilih tanggal bayar',
            eyebrow: 'SIMULASI',
            subtitle: 'Perkirakan total tagihan pada tanggal pilihanmu.',
          ),
          OutlinedButton.icon(
            onPressed: vm.busy ? null : pickDate,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(dateLabel(isoDay(selected))),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final (days, label) in [
                (0, 'Hari ini'),
                (3, '+3 hari'),
                (7, '+7 hari'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: selected == DateUtils.addDaysToDate(today, days),
                  onSelected: vm.busy
                      ? null
                      : (_) => select(DateUtils.addDaysToDate(today, days)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (vm.busy)
            const LinearProgressIndicator()
          else if (vm.error case final error?) ...[
            Text(error),
            TextButton(onPressed: load, child: const Text('Coba lagi')),
          ] else if (vm.value case final quote?) ...[
            Panel(child: BillingAmounts(quote)),
            const SizedBox(height: 8),
            Text(
              "Denda ${quote.number('percent_per_day')}% per hari, "
              "maksimal ${quote.number('max_percent')}% dari tagihan pokok.",
            ),
            if (quote.flag('frozen'))
              const Text('Denda dibekukan saat menunggu verifikasi.'),
          ],
        ],
      ),
    ),
  );
}
