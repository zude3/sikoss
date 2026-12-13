import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/data/models/push_target.dart';
import 'package:sikos/data/models/review_push_target.dart';
import 'package:sikos/data/services/firebase_messaging_service.dart';
import 'package:sikos/data/services/property_links.dart';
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
    final deviceCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(device, (call) async {
      deviceCalls.add(call);
      return null;
    });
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
        await tap(find.byTooltip('Bagikan info kos'));
        final share = deviceCalls.singleWhere(
          (call) => call.method == 'shareText',
        );
        final shareText = share.arguments['text'] as String;
        expect(share.arguments['title'], 'Kos Dahlia');
        expect(shareText, contains('Kos Dahlia'));
        expect(shareText, contains('Harga mulai'));
        expect(shareText, contains('Padang'));
        expect(shareText, contains('https://www.google.com/maps/search/'));
        if (PropertyLinks.origin.isNotEmpty) {
          final origin = Uri.parse(PropertyLinks.origin);
          expect(
            shareText,
            contains(origin.replace(path: '/iklan/kos/1').toString()),
          );
        }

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

  testWidgets('a shared listing link opens its property after login', (
    tester,
  ) async {
    const links = MethodChannel('id.sikos.sikos/links');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final listingUrl = Uri.parse(PropertyLinks.origin)
        .replace(path: '/iklan/kos/1001');
    messenger.setMockMethodCallHandler(links, (call) async {
      expect(call.method, 'takeLink');
      return listingUrl.toString();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(links, null));

    final propertyRequests = <String>[];
    await http.runWithClient(
      () async {
        await tester.pumpWidget(const SiKosApp());
        await tester.pumpAndSettle();
        expect(find.byType(PropertyPage), findsNothing);
        expect(propertyRequests, isEmpty);

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'penyewa@example.test');
        await tester.enterText(fields.at(1), 'demo-password');
        await tester.tap(find.text('Masuk Sekarang'));
        await tester.pumpAndSettle();

        final page = tester.widget<PropertyPage>(find.byType(PropertyPage));
        expect(page.id, 1001);
        expect(propertyRequests, ['/api/catalog/properties/1001']);
        expect(find.text('Kos Sela Seturan'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        final Object payload = switch (request.url.path) {
          '/api/auth/login' => {
            'token': 'test-token',
            'user': {'id': 1, 'name': 'Raka'},
          },
          '/api/catalog/properties' || '/api/notifications' => [],
          '/api/catalog/properties/1001' => {
            'id': 1001,
            'name': 'Kos Sela Seturan',
            'available': 1,
          },
          _ => throw StateError('Unexpected request: ${request.url.path}'),
        };
        if (request.url.path.startsWith('/api/catalog/properties/')) {
          propertyRequests.add(request.url.path);
        }
        return http.Response(jsonEncode(payload), 200);
      }),
    );
  }, skip: PropertyLinks.origin.isEmpty);

  for (final module in PushModule.values) {
    testWidgets('a ${module.name} push waits for login and opens its detail', (
      tester,
    ) async {
      final push = _TestPushService();
      final (idKey, detailPath, detailPage) = switch (module) {
        PushModule.catalog => (
          'propertyId',
          '/api/catalog/properties/9',
          PropertyPage,
        ),
        PushModule.complaints => (
          'complaintId',
          '/api/complaints/9',
          ComplaintDetailPage,
        ),
        PushModule.booking => (
          'bookingId',
          '/api/bookings/9',
          BookingDetailPage,
        ),
        PushModule.billing => ('billId', '/api/bills/9', BillingDetailPage),
      };
      final requests = <String>[];
      final property = {
        'id': 9,
        'name': 'Kos Dahlia',
        'address': 'Padang',
        'price': 900000,
        'available': 1,
      };

      await http.runWithClient(
        () async {
          await tester.pumpWidget(SiKosApp(push: push));
          push.opened.add(
            PushTarget.fromData({
              'module': module.name,
              idKey: '9',
              'notificationId': '42',
            })!,
          );
          await tester.pumpAndSettle();
          expect(requests, isEmpty);

          final fields = find.byType(TextFormField);
          await tester.enterText(fields.at(0), 'penyewa@example.test');
          await tester.enterText(fields.at(1), 'demo-password');
          await tester.tap(find.text('Masuk Sekarang'));
          await tester.pumpAndSettle();

          expect(find.byType(detailPage), findsOneWidget);
          for (final otherPage in [
            PropertyPage,
            ComplaintDetailPage,
            BookingDetailPage,
            BillingDetailPage,
          ]) {
            if (otherPage != detailPage) {
              expect(find.byType(otherPage), findsNothing);
            }
          }
          expect(requests, contains('GET $detailPath'));
          expect(requests, contains('PATCH /api/notifications/42/read'));
          if (module == PushModule.catalog) {
            expect(find.byTooltip('Bagikan info kos'), findsOneWidget);
          } else if (module == PushModule.booking) {
            expect(find.text('BK-0009'), findsOneWidget);
          }

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
        () => MockClient((request) async {
          requests.add('${request.method} ${request.url.path}');
          if (request.url.path == '/api/notifications/42/read') {
            return http.Response('', 204);
          }
          final Object payload = switch (request.url.path) {
            '/api/auth/login' => {
              'token': 'test-token',
              'user': {'id': 1, 'name': 'Raka'},
            },
            '/api/catalog/properties' => [property],
            '/api/catalog/properties/9' => property,
            '/api/complaints/9' => {'id': 9, 'status': 'done'},
            '/api/bills/9' => {
              'id': 9,
              'status': 'paid',
              'property_name': 'Kos Dahlia',
              'starts_on': '2026-12-12',
              'ends_on': '2027-01-12',
              'due_on': '2026-12-12',
              'amount': 900000,
            },
            '/api/bookings/9' => {
              'id': 9,
              'status': 'approved',
              'property_name': 'Kos Dahlia',
              'room_type': 'A-03',
              'starts_on': '2026-12-12',
              'ends_on': '2027-01-12',
              'months': 1,
              'timeline': [],
            },
            '/api/notifications/42' => {
              'id': 42,
              'module': module.name,
              'entity_id': 9,
            },
            '/api/notifications' => [],
            _ => throw StateError('Unexpected request: ${request.url.path}'),
          };
          return http.Response(jsonEncode(payload), 200);
        }),
      );
    });
  }

  for (final (description, inboxModule, inboxId) in [
    ('a different booking', 'booking', 10),
    ('a different module', 'complaints', 9),
  ]) {
    testWidgets('a booking push for $description does not open or read it', (
      tester,
    ) async {
      final push = _TestPushService();
      final requests = <String>[];

      await http.runWithClient(
        () async {
          await tester.pumpWidget(SiKosApp(push: push));
          final fields = find.byType(TextFormField);
          await tester.enterText(fields.at(0), 'penyewa@example.test');
          await tester.enterText(fields.at(1), 'demo-password');
          await tester.tap(find.text('Masuk Sekarang'));
          await tester.pumpAndSettle();

          push.opened.add(
            PushTarget.fromData({
              'module': 'booking',
              'bookingId': '9',
              'notificationId': '42',
            })!,
          );
          await tester.pumpAndSettle();

          expect(
            tester.takeException(),
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('tidak cocok'),
            ),
          );
          expect(find.byType(BookingDetailPage), findsNothing);
          expect(find.byType(ComplaintDetailPage), findsNothing);
          expect(
            requests.where(
              (request) => request.contains('/api/notifications/42'),
            ),
            ['GET /api/notifications/42'],
          );
          expect(
            requests.any((request) => request.contains('/api/bookings/')),
            isFalse,
          );
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          final key = '${request.method} ${request.url.path}';
          requests.add(key);
          final Object payload = switch (key) {
            'POST /api/auth/login' => {
              'token': 'test-token',
              'user': {'id': 1, 'name': 'Raka'},
            },
            'GET /api/catalog/properties' || 'GET /api/notifications' => [],
            'GET /api/notifications/42' => {
              'id': 42,
              'module': inboxModule,
              'entity_id': inboxId,
            },
            _ => throw StateError('Unexpected request: $key'),
          };
          return http.Response(jsonEncode(payload), 200);
        }),
      );
    });
  }
}

class _TestPushService extends Fake implements FirebaseMessagingService {
  final opened = StreamController<PushTarget>();

  @override
  Stream<PushTarget> get openedMessages => opened.stream;

  @override
  Stream<ReviewPushTarget> get reviewOpenedMessages => const Stream.empty();

  @override
  Stream<({PushTarget target, String title})> get catalogBanners =>
      const Stream.empty();

  @override
  Stream<String> get registrations => const Stream.empty();

  @override
  Stream<String> get unregistrations => const Stream.empty();

  @override
  Future<NotificationSettings> requestPermission() async =>
      const NotificationSettings(
        alert: AppleNotificationSetting.enabled,
        announcement: AppleNotificationSetting.notSupported,
        authorizationStatus: AuthorizationStatus.authorized,
        badge: AppleNotificationSetting.enabled,
        carPlay: AppleNotificationSetting.notSupported,
        lockScreen: AppleNotificationSetting.enabled,
        notificationCenter: AppleNotificationSetting.enabled,
        showPreviews: AppleShowPreviewSetting.always,
        timeSensitive: AppleNotificationSetting.notSupported,
        criticalAlert: AppleNotificationSetting.notSupported,
        sound: AppleNotificationSetting.enabled,
        providesAppNotificationSettings: AppleNotificationSetting.notSupported,
      );

  @override
  Future<String?> ensureRegistrationToken() async => null;

  @override
  Future<void> start() async {}

  @override
  Future<void> dispose() => opened.close();
}
