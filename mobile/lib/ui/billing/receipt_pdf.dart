import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../domain/models/record.dart';
import '../core/widgets.dart';
import 'billing_amounts.dart';

String receiptNumber(int id) => 'KWT-${id.toString().padLeft(4, '0')}';

Future<Uint8List> buildReceipt(RecordData bill, String tenantName) {
  final pdf = pw.Document();
  final account = [
    bill.text('bank'),
    bill.text('account_number'),
  ].where((part) => part.isNotEmpty).join(' - ');
  final rows = <(String, String)>[
    ('Nomor', receiptNumber(bill.id)),
    ('Penyewa', tenantName),
    ('Nama kos', bill.text('property_name')),
    ('Tipe kamar', bill.text('room_type')),
    ('Periode', billingPeriod(bill.text('starts_on'))),
    ('Sewa', rupiah(bill.number('amount'))),
    (feeLabel(bill), rupiah(bill.number('late_fee'))),
    ('Total', rupiah(totalDue(bill))),
    ('Tanggal lunas', dateLabel(bill.text('paid_at'))),
    ('Status', 'LUNAS'),
    ('Penerima', bill.text('owner_name')),
    ('Rekening tujuan', account),
  ];

  pdf.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'Kuitansi Pembayaran Sewa',
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('SIMULASI PEMBAYARAN'),
          pw.SizedBox(height: 20),
          for (final (label, value) in rows)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 5),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.SizedBox(width: 128, child: pw.Text(label)),
                  pw.Expanded(child: pw.Text(_ascii(value))),
                ],
              ),
            ),
          pw.SizedBox(height: 20),
          pw.Text('Dokumen ini dibuat otomatis oleh SiKos.'),
        ],
      ),
    ),
  );
  return pdf.save();
}

// Font bawaan PDF memakai karakter ASCII untuk isi kuitansi ini.
String _ascii(String value) => value.isEmpty
    ? '-'
    : value.replaceAll(RegExp(r'[^ -~]', unicode: true), '?');
