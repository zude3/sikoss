import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../../domain/models/record.dart';
import '../receipt_pdf.dart';

class ReceiptPage extends StatelessWidget {
  const ReceiptPage({super.key, required this.bill, required this.tenantName});
  final RecordData bill;
  final String tenantName;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kuitansi pembayaran')),
    body: PdfPreview(
      build: (_) => buildReceipt(bill, tenantName),
      initialPageFormat: PdfPageFormat.a4,
      pdfFileName: '${receiptNumber(bill.id)}.pdf',
      canChangePageFormat: false,
      canChangeOrientation: false,
      canDebug: false,
    ),
  );
}
