import 'package:flutter/material.dart';

import '../../domain/models/record.dart';
import '../core/widgets.dart';

int totalDue(RecordData bill) => bill.has('total_due')
    ? bill.number('total_due')
    : bill.number('amount') + bill.number('late_fee');

String billedTotal(RecordData bill) =>
    "${rupiah(totalDue(bill))}${bill.number('late_fee') > 0 ? ' + denda' : ''}";

String feeLabel(RecordData bill) => "Denda (${bill.number('late_days')} hari)";

class BillingAmounts extends StatelessWidget {
  const BillingAmounts(this.bill, {super.key});

  final RecordData bill;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      DetailsRow('Tagihan pokok', rupiah(bill.number('amount'))),
      DetailsRow(feeLabel(bill), rupiah(bill.number('late_fee'))),
      DetailsRow('Total bayar', rupiah(totalDue(bill))),
    ],
  );
}
