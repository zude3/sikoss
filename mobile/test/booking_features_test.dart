import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/data/repositories/booking_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/domain/models/record.dart';
import 'package:sikos/ui/booking/widgets/booking_pages.dart';
import 'package:sikos/ui/core/widgets.dart' show dateLabel, isoDay;

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  testWidgets('a suggested date replaces the unavailable booking start', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 1050));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final today = DateUtils.dateOnly(DateTime.now());
    final alternative = DateUtils.addDaysToDate(today, 35);
    final queriedDates = <String>[];
    final repository = BookingRepository(
      ApiService(
        'http://sikos.test',
        () => 'tenant',
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/bookings/availability');
          final query = request.url.queryParameters;
          expect(query['room_id'], '7');
          expect(query['months'], '1');
          queriedDates.add(query['starts_on']!);
          return http.Response(
            jsonEncode(
              query['starts_on'] == isoDay(today)
                  ? {
                      'available': false,
                      'suggestions': [
                        {'starts_on': isoDay(alternative)},
                      ],
                    }
                  : {'available': true, 'suggestions': []},
            ),
            200,
          );
        }),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: BookingFormPage(
          repository: repository,
          property: const RecordData({'name': 'Kos Dahlia'}),
          type: const RecordData({'id': 7, 'name': 'A-03', 'price': 900000}),
        ),
      ),
    );
    final check = find.text('Cek ketersediaan');
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pumpAndSettle();

    expect(
      find.text('Kamar tidak tersedia untuk periode ini.'),
      findsOneWidget,
    );
    final suggestion = find.text('Pakai ${dateLabel(isoDay(alternative))}');
    await tester.ensureVisible(suggestion);
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pumpAndSettle();

    expect(find.text('Kamar tersedia untuk periode ini.'), findsOneWidget);
    expect(queriedDates, [isoDay(today), isoDay(alternative)]);
  });

  testWidgets('approved booking can save or share its PDF', (tester) async {
    const channel = MethodChannel('id.sikos.sikos/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final repository = BookingRepository(
      ApiService(
        'http://sikos.test',
        () => 'tenant',
        client: MockClient((request) async {
          if (request.url.path == '/api/complaints/7/photos/11') {
            return http.Response.bytes(
              base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAF'
                'gAI/akRWTAAAAAElFTkSuQmCC',
              ),
              200,
              headers: {'Content-Type': 'image/png'},
            );
          }
          expect(request.url.path, '/api/bookings/42');
          return http.Response(
            jsonEncode({
              'id': 42,
              'status': 'approved',
              'property_name': 'Kos Dahlia',
              'room_type': 'Standar',
              'room_label': 'A-03',
              'starts_on': '2026-12-12',
              'ends_on': '2027-01-12',
              'months': 1,
              'timeline': [],
              'complaints': [
                {
                  'id': 7,
                  'category': 'Air & pipa',
                  'description': 'Keran bocor',
                  'status': 'received',
                  'photos': [
                    {'id': 11},
                  ],
                },
              ],
            }),
            200,
          );
        }),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: BookingDetailPage(repository: repository, id: 42)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Lihat foto'), findsNothing);
    expect(find.text('Komplain booking'), findsOneWidget);
    final expectedDetails = {
      'code': 'BK-0042',
      'property': 'Kos Dahlia',
      'room': 'A-03',
      'startsOn': dateLabel('2026-12-12'),
      'lastDay': dateLabel('2027-01-11'),
    };
    for (final (label, sharing) in [
      ('Bagikan PDF', true),
      ('Simpan PDF', false),
    ]) {
      await tester.tap(find.text('Ekspor PDF booking'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls.last.method, 'exportBookingPdf');
      expect(calls.last.arguments, {...expectedDetails, 'share': sharing});
    }

    expect(calls, hasLength(2));
    expect(find.text('PDF konfirmasi booking sudah disimpan.'), findsOneWidget);
  });
}
