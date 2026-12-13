import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sikos/data/repositories/booking_repository.dart';
import 'package:sikos/data/repositories/complaint_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/ui/complaints/widgets/complaint_pages.dart';

void main() {
  testWidgets('a tenant can report incomplete work with a reason', (
    tester,
  ) async {
    final requests = <http.Request>[];
    var status = 'ready';
    final api = ApiService(
      'http://sikos.test',
      () => 'tenant',
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/complaints/7/not-resolved') {
          expect(request.method, 'POST');
          expect(jsonDecode(request.body), {'reason': 'Keran masih bocor'});
          status = 'processing';
          return http.Response('', 204);
        }
        if (request.url.path == '/api/complaints/7') {
          return http.Response(
            jsonEncode({
              'id': 7,
              'description': 'Keran bocor',
              'category': 'Air & pipa',
              'status': status,
              'property_name': 'Kos Dahlia',
              'room_type': 'A-03',
              'timeline': [],
              'photos': [],
            }),
            200,
          );
        }
        throw StateError('Unexpected request: ${request.url}');
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ComplaintDetailPage(
          repository: ComplaintRepository(api),
          bookings: BookingRepository(api),
          id: 7,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Belum sepenuhnya diselesaikan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Keran masih bocor');
    await tester.pump();
    await tester.tap(find.text('Kirim dan lanjutkan penanganan'));
    await tester.pumpAndSettle();

    expect(find.text('Diproses'), findsOneWidget);
    expect(
      requests.where(
        (request) => request.url.path == '/api/complaints/7/not-resolved',
      ),
      hasLength(1),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
