import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../domain/models/record.dart';
import '../core/widgets.dart';
import 'billing_amounts.dart';

String receiptNumber(int id) => 'KWT-${id.toString().padLeft(4, '0')}';

Future<Uint8List> buildReceipt(RecordData bill, String tenantName) {
  final pdf = pw.Document();
  const header = PdfColor.fromInt(0xff123541);
  const highlight = PdfColor.fromInt(0xffeaf2f4);
  const ink = PdfColor.fromInt(0xff152e39);
  const muted = PdfColor.fromInt(0xff536972);
  final account = [
    bill.text('bank'),
    bill.text('account_number'),
  ].where((part) => part.isNotEmpty).join(' - ');
  final rows = <(String, String)>[
    ('Status', 'LUNAS'),
    ('Penyewa', tenantName),
    ('Nama kos', bill.text('property_name')),
    ('Nomor kamar', bill.text('room_type')),
    ('Periode', billingPeriod(bill.text('starts_on'))),
    ('Sewa', rupiah(bill.number('amount'))),
    (feeLabel(bill), rupiah(bill.number('late_fee'))),
    ('Total bayar', rupiah(totalDue(bill))),
    ('Tanggal lunas', dateLabel(bill.text('paid_at'))),
    ('Penerima', bill.text('owner_name')),
    ('Rekening tujuan', account),
  ];

  pw.Widget field(String label, String value, {double valueSize = 16}) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 11, color: muted)),
          pw.SizedBox(height: 4),
          pw.Text(
            _ascii(value),
            style: pw.TextStyle(
              fontSize: valueSize,
              color: ink,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      );

  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.only(bottom: 24),
      header: (_) => pw.Container(
        width: double.infinity,
        color: header,
        padding: const pw.EdgeInsets.fromLTRB(40, 30, 40, 26),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'SiKos',
              style: pw.TextStyle(
                fontSize: 18,
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 12),
            pw.Text(
              'Kuitansi Pembayaran Sewa',
              style: pw.TextStyle(
                fontSize: 29,
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              'SIMULASI PEMBAYARAN',
              style: const pw.TextStyle(fontSize: 10, color: highlight),
            ),
          ],
        ),
      ),
      build: (_) => [
        pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(40, 32, 40, 28),
          child: pw.Container(
            width: double.infinity,
            decoration: pw.BoxDecoration(
              color: highlight,
              borderRadius: pw.BorderRadius.circular(9),
            ),
            padding: const pw.EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 14,
            ),
            child: field(
              'Nomor kuitansi',
              receiptNumber(bill.id),
              valueSize: 23,
            ),
          ),
        ),
        for (final (label, value) in rows)
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(40, 0, 40, 10),
            child: field(label, value),
          ),
        pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(40, 4, 40, 0),
          child: pw.Text(
            'Dokumen ini dibuat otomatis oleh SiKos.',
            style: const pw.TextStyle(fontSize: 11, color: muted),
          ),
        ),
      ],
    ),
  );
  return pdf.save();
}

// Ganti karakter di luar ASCII agar dapat ditampilkan oleh font bawaan kuitansi.
String _ascii(String value) => value.isEmpty
    ? '-'
    : value.replaceAll(RegExp(r'[^ -~]', unicode: true), '?');
