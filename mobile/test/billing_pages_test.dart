import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/data/repositories/billing_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/domain/models/record.dart';
import 'package:sikos/main.dart';
import 'package:sikos/ui/billing/receipt_pdf.dart';
import 'package:sikos/ui/billing/widgets/billing_pages.dart';
import 'package:sikos/ui/billing/widgets/extension_page.dart';
import 'package:sikos/ui/billing/widgets/payment_method_page.dart';
import 'package:sikos/ui/billing/widgets/quote_page.dart';
import 'package:sikos/ui/home/widgets/sikos_shell.dart';

BillingRepository mockBilling(MockClientHandler handler) {
  final api = ApiService(
    'http://localhost',
    () => null,
    client: MockClient(handler),
  );
  addTearDown(api.close);
  return BillingRepository(api);
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  const paidBill = {
    'id': 1,
    'status': 'paid',
    'starts_on': '2026-12-01',
    'ends_on': '2027-01-01',
    'due_on': '2026-12-05',
    'paid_at': '2026-12-06',
    'property_name': 'Kos Dahlia',
    'room_type': 'STD',
    'amount': 100000,
    'late_fee': 1000,
    'late_days': 1,
    'total_due': 101000,
  };

  test('kuitansi membuat dokumen PDF dengan data tagihan', () async {
    final bytes = await buildReceipt(const RecordData(paidBill), 'Penyewa');
    expect(ascii.decode(bytes.take(4).toList()), '%PDF');
    expect(receiptNumber(1), 'KWT-0001');
  });

  testWidgets('pintasan dan tab Tagihan terhubung dari aplikasi', (
    tester,
  ) async {
    const device = MethodChannel('id.sikos.sikos/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var listsLoaded = 0;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(const SiKosApp());
        await tester.pumpAndSettle();
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'penyewa@example.test');
        await tester.enterText(fields.at(1), 'demo-password');
        await tester.tap(find.text('Masuk Sekarang'));
        await tester.pumpAndSettle();

        for (final parent in [HomePage, NavigationBar]) {
          final entry = find.descendant(
            of: find.byType(parent),
            matching: find.text('Tagihan'),
          );
          await tester.ensureVisible(entry);
          await tester.tap(entry);
          await tester.pumpAndSettle();
          expect(find.text('Tagihan sewa'), findsOneWidget);
          await tester.tap(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text('Beranda'),
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(listsLoaded, 2);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      () => MockClient((request) async {
        switch (request.url.path) {
          case '/api/auth/login':
            return http.Response(
              '{"token":"token","user":{"id":1,"name":"Penyewa"}}',
              200,
            );
          case '/api/catalog/properties':
          case '/api/notifications':
            return http.Response('[]', 200);
          case '/api/bills':
            listsLoaded++;
            expect(request.headers['Authorization'], 'Bearer token');
            return http.Response(jsonEncode([paidBill]), 200);
          default:
            throw StateError('Endpoint tak terduga: ${request.url.path}');
        }
      }),
    );
  });

  testWidgets('unggah bukti menampilkan total_due dari tagihan', (
    tester,
  ) async {
    final repository = mockBilling(
      (_) async => throw StateError('Tidak ada permintaan API'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ProofUploadPage(
          repository: repository,
          bill: RecordData({
            ...paidBill,
            'total_due': 107000,
            'used_payment_code': '000000123456',
          }),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rp107.000'), findsOneWidget);
    expect(find.text('000000123456'), findsOneWidget);
  });

  testWidgets('kode pembayaran memakai hitung mundur dari server', (
    tester,
  ) async {
    final repository = mockBilling((request) async {
      final Object result;
      if (request.url.path == '/api/bills/1/payment-codes') {
        result = [
          {
            'id': 8,
            'code': '000000123456',
            'method': 'ewallet',
            'status': 'active',
            'amount': 101000,
            'seconds_left': 2,
          },
        ];
      } else {
        expect(request.url.path, '/api/bills/1');
        result = {...paidBill, 'status': 'unpaid'};
      }
      return http.Response(jsonEncode(result), 200);
    });
    await tester.pumpWidget(
      MaterialApp(home: PaymentMethodPage(repository: repository, billId: 1)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('SIMULASI: tidak ada uang'), findsOneWidget);
    expect(find.text('000000123456'), findsOneWidget);
    expect(find.text('00:00:02'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:00:01'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Kode kedaluwarsa'), findsOneWidget);
    expect(find.text('Buat kode baru'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final status in ['paid', 'unpaid']) {
    testWidgets('tombol kuitansi sesuai status $status', (tester) async {
      final repository = mockBilling((request) async {
        expect(request.url.path, '/api/bills/1');
        return http.Response(jsonEncode({...paidBill, 'status': status}), 200);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: BillingDetailPage(
            repository: repository,
            id: 1,
            tenantName: 'Penyewa',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(
        find.text('Lihat kuitansi'),
        status == 'paid' ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('perpanjangan menolak alasan kurang dari 10 karakter', (
    tester,
  ) async {
    final repository = mockBilling((request) async {
      expect(request.method, 'GET');
      final result = request.url.path.endsWith('/extensions')
          ? []
          : {
              'can_extend': true,
              'due_on': '2026-12-16',
              'extension_max_days': 14,
            };
      return http.Response(jsonEncode(result), 200);
    });
    await tester.pumpWidget(
      MaterialApp(home: ExtensionPage(repository: repository, billId: 1)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Gaji');
    final submit = find.text('Kirim pengajuan');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Alasan minimal 10 karakter.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('simulasi memakai tanggal pilihan dan total dari API', (
    tester,
  ) async {
    final dates = <String>[];
    final repository = mockBilling((request) async {
      expect(request.url.path, '/api/bills/1/quote');
      dates.add(request.url.queryParameters['date']!);
      return http.Response(
        jsonEncode({
          'amount': 100000,
          'late_fee': 1000 * dates.length,
          'late_days': dates.length,
          'total_due': 100000 + 1000 * dates.length,
          'percent_per_day': 1,
          'max_percent': 10,
        }),
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(home: QuotePage(repository: repository, billId: 1)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rp101.000'), findsOneWidget);
    await tester.tap(find.text('+3 hari'));
    await tester.pumpAndSettle();
    expect(find.text('Rp102.000'), findsOneWidget);
    expect(
      DateTime.parse(dates.last).difference(DateTime.parse(dates.first)).inDays,
      3,
    );
  });
}
