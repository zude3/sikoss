import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/main.dart';
import 'package:sikos/ui/billing/widgets/billing_pages.dart';
import 'package:sikos/ui/booking/widgets/booking_pages.dart';
import 'package:sikos/ui/catalog/widgets/catalog_pages.dart';
import 'package:sikos/ui/complaints/widgets/complaint_pages.dart';
import 'package:sikos/ui/notifications/widgets/inbox_page.dart';
import 'package:sikos/ui/reviews/widgets/review_home_page.dart';
import 'package:sikos/ui/reviews/widgets/review_pages.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  testWidgets('home shortcuts open the five integrated modules', (
    tester,
  ) async {
    const device = MethodChannel('id.sikos.sikos/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    await tester.binding.setSurfaceSize(const Size(420, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final catalogEntry = {
      'id': 1,
      'name': 'Kos Dahlia',
      'address': 'Padang',
      'price': 900000,
      'available': 2,
    };

    await http.runWithClient(
      () async {
        await tester.pumpWidget(const SiKosApp());
        await tester.pumpAndSettle();
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'penyewa@example.test');
        await tester.enterText(fields.at(1), 'demo-password');
        await tester.tap(find.text('Masuk Sekarang'));
        await tester.pumpAndSettle();

        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
          expect(
            find.textContaining('belum tersedia di versi dasar'),
            findsNothing,
          );
        }

        Finder tab(String title) => find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(title),
        );

        await tap(find.text('Cari nama kos atau lokasi'));
        expect(find.byType(CatalogPage), findsOneWidget);
        await tap(tab('Beranda'));

        await tap(find.text('Kos Dahlia'));
        expect(find.byType(PropertyPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tap(find.text('Booking').first);
        expect(find.byType(BookingListPage), findsOneWidget);
        await tap(tab('Beranda'));

        await tap(find.text('Tagihan').first);
        expect(find.byType(BillingListPage), findsOneWidget);
        await tap(tab('Beranda'));

        await tap(find.text('Komplain').first);
        expect(find.byType(ComplaintListPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tap(tab('Komplain'));
        expect(find.byType(ComplaintListPage), findsOneWidget);
        await tap(tab('Beranda'));

        await tap(find.text('Ulasan'));
        expect(find.byType(ReviewHomePage), findsOneWidget);
        await tap(find.text('Ulasan saya'));
        expect(find.byType(ReviewsPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tap(find.text('Kos favorit'));
        expect(find.byType(FavoritesPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tap(find.byTooltip('Notifikasi'));
        expect(find.byType(InboxPage), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        final Object payload = switch (request.url.path) {
          '/api/auth/login' => {
            'token': 'test-token',
            'user': {'id': 1, 'name': 'Raka'},
          },
          '/api/catalog/properties' => [catalogEntry],
          '/api/catalog/properties/1' => catalogEntry,
          '/api/bookings' ||
          '/api/bills' ||
          '/api/complaints' ||
          '/api/reviews/mine' ||
          '/api/catalog/favorites' ||
          '/api/notifications' => [],
          _ => throw StateError('Unexpected request: ${request.url.path}'),
        };
        return http.Response(jsonEncode(payload), 200);
      }),
    );
  });
}
