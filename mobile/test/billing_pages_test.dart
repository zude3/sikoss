import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/data/repositories/billing_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/ui/billing/widgets/quote_page.dart';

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
