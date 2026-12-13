import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/data/repositories/booking_repository.dart';
import 'package:sikos/data/repositories/catalog_repository.dart';
import 'package:sikos/data/repositories/review_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/main.dart';
import 'package:sikos/ui/reviews/widgets/review_home_page.dart';
import 'package:sikos/ui/reviews/widgets/review_pages.dart';
import 'package:sikos/ui/reviews/widgets/review_reminder_page.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  http.Response json(Object payload, [int status = 200]) => http.Response(
    jsonEncode(payload),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  final property = {
    'id': 1,
    'name': 'Kos Dahlia',
    'price': 900000,
    'available': 2,
    'rating': 4,
    'review_count': 1,
  };

  Future<void> signInAndOpenReviews(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const SiKosApp());
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'raka@example.test',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'demo-password');
    await tester.tap(find.text('Masuk Sekarang'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ulasan'));
    await tester.tap(find.text('Ulasan'));
    await tester.pumpAndSettle();
    expect(find.text('Ulasan & Rating'), findsOneWidget);
  }

  testWidgets(
    'home shortcut opens property reviews and keyword search uses the signed-in session',
    (tester) async {
      final requests = <Uri>[];
      const comment = 'WiFi stabil dan kamar bersih.';
      await http.runWithClient(
        () async {
          await signInAndOpenReviews(tester);
          await tester.tap(find.text('Kos Dahlia'));
          await tester.pumpAndSettle();
          expect(find.text('Ulasan kos'), findsOneWidget);
          await tester.enterText(find.byType(TextField), '  WIFI  ');
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text(comment),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          expect(requests.last.path, '/api/reviews/property/1');
          expect(requests.last.queryParameters['q'], 'WIFI');
          expect(find.text(comment), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
        () => MockClient((request) async {
          requests.add(request.url);
          if (request.url.path == '/api/auth/login') {
            return json({
              'token': 'reviews-test-token',
              'user': {'id': 1, 'name': 'Raka'},
            });
          }
          expect(request.headers['Authorization'], 'Bearer reviews-test-token');
          switch (request.url.path) {
            case '/api/notifications':
              return json([]);
            case '/api/catalog/properties':
              return json([property]);
            case '/api/reviews/property/1':
              return json({
                'rating': 4,
                'total': 1,
                'counts': [0, 0, 0, 1, 0],
                'reviews': [
                  {
                    'id': 1,
                    'reviewer': 'Penyewa',
                    'stars': 4,
                    'comment': comment,
                    'created_at': '2026-12-10 08:00:00',
                  },
                ],
              });
            default:
              throw StateError('Unexpected API request: ${request.url}');
          }
        }),
      );
    },
  );

  testWidgets(
    'home shortcut reaches eligible bookings and preserves input after duplicate rejection',
    (tester) async {
      const duplicate =
          'Kamu sudah pernah mengirim ulasan yang sama untuk kos ini.';
      const newComment = 'Kamar lebih tenang setelah renovasi.';
      var submissions = 0;
      var saved = false;
      await http.runWithClient(
        () async {
          await signInAndOpenReviews(tester);
          await tester.tap(find.text('Ulasan saya'));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(ChoiceChip, 'Belum diulas (1)'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Tulis ulasan'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('5 bintang'));
          await tester.enterText(
            find.byType(TextField),
            'Kos nyaman dan WiFi cepat.',
          );
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          await tester.tap(find.text('Kirim ulasan'));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text(duplicate),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text(duplicate), findsOneWidget);
          expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            'Kos nyaman dan WiFi cepat.',
          );

          await tester.ensureVisible(find.byType(TextField));
          await tester.enterText(find.byType(TextField), newComment);
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          await tester.tap(find.text('Kirim ulasan'));
          await tester.pumpAndSettle();
          expect(submissions, 2);
          expect(
            find.widgetWithText(ChoiceChip, 'Belum diulas (0)'),
            findsOneWidget,
          );
          await tester.tap(find.widgetWithText(ChoiceChip, 'Dipublikasikan'));
          await tester.pumpAndSettle();
          expect(find.text(newComment), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
        () => MockClient((request) async {
          if (request.url.path == '/api/auth/login') {
            return json({
              'token': 'reviews-test-token',
              'user': {'id': 1, 'name': 'Raka'},
            });
          }
          expect(request.headers['Authorization'], 'Bearer reviews-test-token');
          switch (request.url.path) {
            case '/api/notifications':
              return json([]);
            case '/api/catalog/properties':
              return json([property]);
            case '/api/reviews/mine':
              return json([
                if (saved)
                  {
                    'id': 3,
                    'booking_id': 2,
                    'property_id': 1,
                    'property_name': 'Kos Dahlia',
                    'stars': 5,
                    'comment': newComment,
                  },
              ]);
            case '/api/bookings':
              expect(request.url.queryParameters['lease'], 'ended');
              return json([
                if (!saved)
                  {
                    'id': 2,
                    'property_id': 1,
                    'property_name': 'Kos Dahlia',
                    'ends_on': '2026-12-01',
                  },
              ]);
            case '/api/reviews':
              expect(request.method, 'POST');
              submissions++;
              if (submissions == 1) {
                return json({
                  'error': {'message': duplicate},
                }, 409);
              }
              expect(request.body, contains(newComment));
              saved = true;
              return json({'id': 3}, 201);
            default:
              throw StateError('Unexpected API request: ${request.url}');
          }
        }),
      );
    },
  );

  testWidgets(
    'signed-in review hub compares properties through the main application',
    (tester) async {
      var comparisons = 0;
      await http.runWithClient(
        () async {
          await signInAndOpenReviews(tester);
          await tester.tap(find.text('Bandingkan kos'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Bandingkan sekarang'));
          await tester.pumpAndSettle();
          expect(comparisons, 1);
          expect(
            find.text('Kos Dahlia memiliki rata-rata rating lebih tinggi'),
            findsOneWidget,
          );
          expect(find.text('Selisih rating: 1,00 dari 5.'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.text('Baca ulasan Kos Melati'),
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Baca ulasan Kos Melati'));
          await tester.pumpAndSettle();
          expect(find.byType(PropertyReviewsPage), findsOneWidget);
          expect(find.text('Belum ada ulasan'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
        () => MockClient((request) async {
          if (request.url.path == '/api/auth/login') {
            return json({
              'token': 'reviews-test-token',
              'user': {'id': 1, 'name': 'Raka'},
            });
          }
          expect(request.headers['Authorization'], 'Bearer reviews-test-token');
          switch (request.url.path) {
            case '/api/notifications':
              return json([]);
            case '/api/catalog/properties':
              return json([
                property,
                {...property, 'id': 2, 'name': 'Kos Melati'},
              ]);
            case '/api/reviews/compare':
              comparisons++;
              expect(request.url.queryParameters, {
                'first': '1',
                'second': '2',
              });
              return json({
                'properties': [
                  {
                    'id': 1,
                    'name': 'Kos Dahlia',
                    'rating': 4,
                    'total': 1,
                    'positive_count': 1,
                    'positive_percentage': 100,
                  },
                  {
                    'id': 2,
                    'name': 'Kos Melati',
                    'rating': 3,
                    'total': 1,
                    'positive_count': 0,
                    'positive_percentage': 0,
                  },
                ],
                'comparable': true,
                'higher_rated_property_id': 1,
                'rating_difference': 1,
                'positive_percentage_difference': 100,
              });
            case '/api/reviews/property/2':
              return json({
                'rating': null,
                'total': 0,
                'counts': [0, 0, 0, 0, 0],
                'reviews': [],
              });
            default:
              throw StateError('Unexpected API request: ${request.url}');
          }
        }),
      );
    },
  );

  testWidgets('review inbox notifications open the matching review form', (
    tester,
  ) async {
    const device = MethodChannel('id.sikos.sikos/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    var read = false;
    await http.runWithClient(
      () async {
        await signInAndOpenReviews(tester);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Notifikasi'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ceritakan pengalamanmu'));
        await tester.pumpAndSettle();
        expect(read, isTrue);
        expect(find.byType(ReviewReminderPage), findsOneWidget);
        expect(find.byType(ReviewFormPage), findsOneWidget);
        expect(find.byType(ReviewHomePage), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      () => MockClient((request) async {
        if (request.url.path == '/api/auth/login') {
          return json({
            'token': 'reviews-test-token',
            'user': {'id': 1, 'name': 'Raka'},
          });
        }
        expect(request.headers['Authorization'], 'Bearer reviews-test-token');
        switch (request.url.path) {
          case '/api/catalog/properties':
            return json([property]);
          case '/api/notifications':
            return json([
              {
                'id': 9,
                'module': 'reviews',
                'entity_id': 2,
                'title': 'Ceritakan pengalamanmu',
                'message': 'Masa sewa selesai. Kamu bisa mengirim ulasan.',
                'created_at': '2026-12-12 08:00:00',
                'read_at': read ? '2026-12-13 08:00:00' : null,
              },
            ]);
          case '/api/notifications/9/read':
            expect(request.method, 'PATCH');
            read = true;
            return http.Response('', 204);
          case '/api/reviews/mine':
            return json([]);
          case '/api/bookings':
            return json([
              {'id': 2, 'property_name': 'Kos Dahlia', 'ends_on': '2026-12-01'},
            ]);
          default:
            throw StateError('Unexpected API request: ${request.url}');
        }
      }),
    );
  });

  testWidgets(
    'my reviews remain accessible when the property catalog is unavailable',
    (tester) async {
      final api = ApiService(
        'http://localhost',
        () => 'reviews-test-token',
        client: MockClient((request) async {
          if (request.url.path == '/api/catalog/properties') {
            return json({
              'error': {'message': 'Katalog sedang tidak tersedia.'},
            }, 503);
          }
          if (request.url.path == '/api/reviews/mine' ||
              request.url.path == '/api/bookings') {
            return json([]);
          }
          throw StateError('Unexpected API request: ${request.url}');
        }),
      );
      addTearDown(api.close);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: ReviewHomePage(
            catalog: CatalogRepository(api),
            bookings: BookingRepository(api),
            reviews: ReviewRepository(api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Katalog sedang tidak tersedia.'), findsOneWidget);
      await tester.tap(find.text('Ulasan saya'));
      await tester.pumpAndSettle();
      expect(find.text('Belum ada ulasan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
