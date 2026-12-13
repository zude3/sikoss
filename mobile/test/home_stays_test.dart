import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/data/repositories/booking_repository.dart';
import 'package:sikos/data/repositories/catalog_repository.dart';
import 'package:sikos/data/repositories/review_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/ui/home/widgets/sikos_shell.dart';
import 'package:sikos/ui/reviews/widgets/review_pages.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  testWidgets(
    'home finishes an active stay and submits its rating and review',
    (tester) async {
      const comment = 'Kamarnya nyaman dan pemiliknya ramah.';
      final active = {
        'id': 9,
        'property_name': 'Kos Cendana',
        'room_type': 'A-01',
        'ends_on': '2027-01-13',
        'can_finish': true,
        'version': 2,
      };
      final ended = {...active, 'ends_on': '2026-12-13'};
      var checkedOut = false;
      var submissionCount = 0;

      final api = ApiService(
        'https://sikos.test',
        () => 'test-token',
        client: MockClient((request) async {
          switch (request.url.path) {
            case '/api/bookings':
              final lease = request.url.queryParameters['lease'];
              if (lease == 'active') {
                return http.Response(
                  jsonEncode([if (!checkedOut) active]),
                  200,
                );
              }
              expect(lease, 'ended');
              return http.Response(
                jsonEncode([if (checkedOut && submissionCount == 0) ended]),
                200,
              );
            case '/api/bookings/9/finish':
              expect(request.method, 'POST');
              expect(jsonDecode(request.body), {'version': 2});
              checkedOut = true;
              return http.Response('', 204);
            case '/api/reviews/mine':
              return http.Response(
                jsonEncode([
                  {
                    'id': 60,
                    'booking_id': 7,
                    'property_name': 'Paviliun Taman',
                    'stars': 4,
                  },
                  if (submissionCount > 0)
                    {
                      'id': 61,
                      'booking_id': 9,
                      'property_name': 'Kos Cendana',
                      'stars': 5,
                    },
                ]),
                200,
              );
            case '/api/reviews':
              expect(request.method, 'POST');
              expect(request.body, contains('name="booking_id"\r\n\r\n9'));
              expect(request.body, contains('name="stars"\r\n\r\n5'));
              expect(request.body, contains(comment));
              submissionCount++;
              return http.Response('', 204);
            case '/api/catalog/properties':
              return http.Response('[]', 200);
            default:
              throw StateError('Unexpected request: ${request.url.path}');
          }
        }),
      );
      addTearDown(api.close);
      await tester.binding.setSurfaceSize(const Size(400, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomePage(
              repository: CatalogRepository(api),
              bookings: BookingRepository(api),
              reviews: ReviewRepository(api),
              name: 'Raka',
              onSearch: () {},
              onProperty: (_) {},
              onBooking: () {},
              onBill: () {},
              onComplaints: () {},
              onReviews: () async {},
              onFavorites: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finish = find.text('Selesaikan sewa');
      await tester.ensureVisible(finish);
      expect(find.text('Beri ulasan & rating'), findsNothing);
      await tester.tap(finish);
      await tester.pumpAndSettle();
      expect(checkedOut, isFalse);
      await tester.tap(find.text('Ya, selesaikan sewa'));
      await tester.pumpAndSettle();
      expect(checkedOut, isTrue);
      expect(finish, findsNothing);
      expect(find.text('Belum ada masa sewa aktif.'), findsOneWidget);

      final button = find.text('Beri ulasan & rating');
      await tester.ensureVisible(button);
      expect(find.text('Sedang ditinggali'), findsOneWidget);
      expect(find.text('Kos Cendana'), findsOneWidget);
      expect(find.text('Riwayat tinggal'), findsOneWidget);
      expect(find.text('Paviliun Taman'), findsOneWidget);
      expect(find.text('Sudah diulas, 4/5 bintang'), findsOneWidget);
      expect(button, findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();
      final form = tester.widget<ReviewFormPage>(find.byType(ReviewFormPage));
      expect(form.item.id, 9);
      await tester.tap(find.byTooltip('5 bintang'));
      await tester.enterText(find.byType(TextField), comment);
      await tester.tap(find.text('Kirim ulasan'));
      await tester.pumpAndSettle();

      expect(submissionCount, 1);
      expect(find.byType(ReviewFormPage), findsNothing);
      expect(find.text('Kos Cendana'), findsOneWidget);
      expect(find.text('Sudah diulas, 5/5 bintang'), findsOneWidget);
      expect(button, findsNothing);
    },
  );
}
