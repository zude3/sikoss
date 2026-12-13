import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_messaging_platform_interface/firebase_messaging_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/data/models/push_target.dart';
import 'package:sikos/data/models/review_push_target.dart';
import 'package:sikos/data/services/firebase_messaging_service.dart';
import 'package:sikos/main.dart';
import 'package:sikos/ui/reviews/widgets/review_pages.dart';

class TestSettings extends Fake implements NotificationSettings {}

class TestMessagingClient extends Fake implements FirebaseMessaging {
  @override
  Future<NotificationSettings> requestPermission({
    bool alert = true,
    bool announcement = false,
    bool badge = true,
    bool carPlay = false,
    bool criticalAlert = false,
    bool provisional = false,
    bool sound = true,
    bool providesAppNotificationSettings = false,
  }) async => TestSettings();

  @override
  Future<String?> getToken({
    String? vapidKey,
    String? serviceWorkerScriptPath,
  }) async => null;
  @override
  Stream<String> get onTokenRefresh => const Stream.empty();
  @override
  Stream<String> get onUnregistered => const Stream.empty();
  @override
  Future<RemoteMessage?> getInitialMessage() async => null;
}

// Exercise application routing without contacting Firebase or a device plugin.
class TestReviewPush extends Fake implements FirebaseMessagingService {
  TestReviewPush({this.initial});
  final ReviewPushTarget? initial;
  final opened = StreamController<ReviewPushTarget>.broadcast();

  @override
  Stream<ReviewPushTarget> get reviewOpenedMessages => opened.stream;
  @override
  Stream<PushTarget> get openedMessages => const Stream.empty();
  @override
  Stream<({PushTarget target, String title})> get catalogBanners =>
      const Stream.empty();
  @override
  Stream<String> get registrations => const Stream.empty();
  @override
  Stream<String> get unregistrations => const Stream.empty();
  @override
  String? get currentRegistrationToken => null;
  @override
  Future<String?> ensureRegistrationToken() async => null;
  @override
  Future<NotificationSettings> requestPermission() async => TestSettings();
  @override
  Future<void> start() async {
    if (initial case final target?) opened.add(target);
  }

  @override
  Future<void> dispose() => opened.close();
}

class ReminderApi {
  bool reviewed = false;
  bool available = true;
  bool submitted = false;
  bool read = false;
  int failures = 0;
  int notificationBooking = 42;
  int notificationStatus = 200;
  final requests = <String>[];

  http.Response json(Object value, [int status = 200]) => http.Response(
    jsonEncode(value),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Future<http.Response> respond(http.Request request) async {
    requests.add(request.url.path);
    if (request.url.path == '/api/auth/login') {
      return json({
        'token': 'reminder-test-token',
        'user': {'id': 1, 'name': 'Raka'},
      });
    }
    expect(request.headers['Authorization'], 'Bearer reminder-test-token');
    switch (request.url.path) {
      case '/api/catalog/properties':
      case '/api/notifications':
        return json([]);
      case '/api/notifications/50':
        if (notificationStatus != 200) {
          return json({
            'error': {'message': 'Notifikasi tidak ditemukan.'},
          }, notificationStatus);
        }
        return json({
          'id': 50,
          'module': 'reviews',
          'entity_id': notificationBooking,
        });
      case '/api/notifications/50/read':
        expect(request.method, 'PATCH');
        read = true;
        return http.Response('', 204);
      case '/api/reviews/mine':
        if (failures > 0) {
          failures--;
          return json({
            'error': {'message': 'Ulasan sementara tidak tersedia.'},
          }, 503);
        }
        return json([
          if (reviewed)
            {'id': 8, 'booking_id': 42, 'stars': 5, 'comment': 'Sudah diulas.'},
        ]);
      case '/api/bookings':
        if (request.url.queryParameters['lease'] == 'active') return json([]);
        expect(request.url.queryParameters['lease'], 'ended');
        return json([
          if (available && !reviewed)
            {'id': 42, 'property_name': 'Kos Dahlia', 'ends_on': '2026-12-01'},
          {'id': 99, 'property_name': 'Kos lain', 'ends_on': '2026-12-01'},
        ]);
      case '/api/reviews':
        expect(request.method, 'POST');
        expect(
          request.body,
          matches(RegExp(r'name="booking_id"\r\n\r\n42\r\n')),
        );
        submitted = true;
        return json({'id': 8}, 201);
      default:
        throw StateError('Unexpected request: ${request.url}');
    }
  }
}

Future<void> signIn(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).at(0), 'raka@example.test');
  await tester.enterText(find.byType(TextFormField).at(1), 'demo-password');
  await tester.tap(find.text('Masuk Sekarang'));
  await tester.pumpAndSettle();
}

Future<void> runAppTest(
  WidgetTester tester,
  ReminderApi api,
  FirebaseMessagingService push,
  Future<void> Function() body,
) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await http.runWithClient(() async {
    await tester.pumpWidget(SiKosApp(push: push));
    await tester.pumpAndSettle();
    await body();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }, () => MockClient(api.respond));
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  const deviceChannel = MethodChannel('id.sikos.sikos/device');

  for (final withInboxId in [false, true]) {
    testWidgets(
      'a foreground Firebase review keeps its booking through an Android tap (inbox: $withInboxId)',
      (tester) async {
        final api = ReminderApi();
        final push = FirebaseMessagingService(messaging: TestMessagingClient());
        final messenger = tester.binding.defaultBinaryMessenger;
        Map<dynamic, dynamic>? displayed;
        String? pending;
        var legacyReads = 0;
        messenger.setMockMethodCallHandler(deviceChannel, (call) async {
          switch (call.method) {
            case 'notification':
              displayed = call.arguments as Map<dynamic, dynamic>;
            case 'takeNotificationData':
              final result = pending;
              pending = null;
              return result;
            case 'takeNotification':
              legacyReads++;
          }
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(deviceChannel, null),
        );
        await runAppTest(tester, api, push, () async {
          await signIn(tester);
          FirebaseMessagingPlatform.onMessage.add(
            RemoteMessage(
              messageId: 'review-foreground-$withInboxId',
              data: {
                'module': 'reviews',
                'bookingId': '42',
                if (withInboxId) 'notificationId': '50',
              },
              notification: const RemoteNotification(
                title: 'Ceritakan pengalamanmu',
                body: 'Masa sewa berakhir. Bagikan ulasanmu.',
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(displayed, isNotNull);
          pending = displayed!['data'] as String;
          expect(jsonDecode(pending!), containsPair('bookingId', '42'));
          final legacyBeforeTap = legacyReads;
          tester.binding.channelBuffers.push(
            deviceChannel.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('notificationOpened'),
            ),
            (_) {},
          );
          await tester.pumpAndSettle();
          expect(find.byType(ReviewFormPage), findsOneWidget);
          expect(find.text('Kos Dahlia'), findsOneWidget);
          expect(find.text('Notifikasi ini tidak dapat dibuka.'), findsNothing);
          expect(legacyReads, legacyBeforeTap);
          expect(api.read, withInboxId);
          expect(
            api.requests.where(
              (path) => path.startsWith('/api/notifications/'),
            ),
            withInboxId
                ? ['/api/notifications/50', '/api/notifications/50/read']
                : isEmpty,
          );
        });
      },
    );
  }

  testWidgets('an Android review tap survives restarting before login', (
    tester,
  ) async {
    final api = ReminderApi();
    String? pending = jsonEncode({'module': 'reviews', 'bookingId': '42'});
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceChannel, (call) async {
      if (call.method == 'takeNotificationData') {
        final result = pending;
        pending = null;
        return result;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceChannel, null));
    await runAppTest(tester, api, TestReviewPush(), () async {
      expect(find.text('Masuk Sekarang'), findsOneWidget);
      expect(pending, isNotNull);
      await signIn(tester);
      expect(find.byType(ReviewFormPage), findsOneWidget);
      expect(find.text('Kos Dahlia'), findsOneWidget);
      expect(pending, isNull);
    });
  });

  for (final unavailable in [false, true]) {
    testWidgets(
      'an Android tap rejects a mismatched or unavailable booking ($unavailable)',
      (tester) async {
        final api = ReminderApi()
          ..available = !unavailable
          ..notificationBooking = 99;
        String? pending = jsonEncode({
          'module': 'reviews',
          'bookingId': '42',
          if (!unavailable) 'notificationId': '50',
        });
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(deviceChannel, (call) async {
          if (call.method == 'takeNotificationData') {
            final result = pending;
            pending = null;
            return result;
          }
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(deviceChannel, null),
        );
        await runAppTest(tester, api, TestReviewPush(), () async {
          await signIn(tester);
          expect(find.byType(ReviewFormPage), findsNothing);
          expect(
            find.text(
              unavailable
                  ? 'Sewa belum bisa diulas'
                  : 'Notifikasi ini tidak dapat dibuka.',
            ),
            findsOneWidget,
          );
          expect(api.read, isFalse);
        });
      },
    );
  }

  testWidgets('Android notifications with only an inbox ID remain supported', (
    tester,
  ) async {
    final api = ReminderApi();
    int? pending = 50;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceChannel, (call) async {
      if (call.method == 'takeNotification') {
        final result = pending;
        pending = null;
        return result;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceChannel, null));
    await runAppTest(tester, api, TestReviewPush(), () async {
      await signIn(tester);
      expect(find.byType(ReviewFormPage), findsOneWidget);
      expect(find.text('Kos Dahlia'), findsOneWidget);
      expect(api.read, isTrue);
    });
  });

  testWidgets(
    'a cold-start reminder waits for login and submits a review for its booking',
    (tester) async {
      final api = ReminderApi();
      final push = TestReviewPush(
        initial: const ReviewPushTarget(bookingId: 42, notificationId: 50),
      );
      await runAppTest(tester, api, push, () async {
        expect(find.text('Masuk Sekarang'), findsOneWidget);
        expect(find.byType(ReviewFormPage), findsNothing);
        await signIn(tester);
        expect(find.byType(ReviewFormPage), findsOneWidget);
        expect(find.text('Kos Dahlia'), findsOneWidget);
        expect(api.read, isTrue);
        await tester.tap(find.byTooltip('5 bintang'));
        await tester.enterText(
          find.byType(TextField),
          'Kamar nyaman dan lingkungan bersih.',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Kirim ulasan'));
        await tester.tap(find.text('Kirim ulasan'));
        await tester.pumpAndSettle();
        expect(api.submitted, isTrue);
        expect(find.byType(ReviewFormPage), findsNothing);
      });
    },
  );

  testWidgets(
    'a background-open review event routes an already signed-in user',
    (tester) async {
      final api = ReminderApi();
      final push = TestReviewPush();
      await runAppTest(tester, api, push, () async {
        await signIn(tester);
        push.opened.add(
          const ReviewPushTarget(bookingId: 42, notificationId: 50),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ReviewFormPage), findsOneWidget);
        expect(find.text('Kos Dahlia'), findsOneWidget);
        expect(api.read, isTrue);
      });
    },
  );

  testWidgets(
    'an old reminder explains that its booking has already been reviewed',
    (tester) async {
      final api = ReminderApi()..reviewed = true;
      final push = TestReviewPush(
        initial: const ReviewPushTarget(bookingId: 42),
      );
      await runAppTest(tester, api, push, () async {
        await signIn(tester);
        expect(find.text('Ulasan sudah diberikan'), findsOneWidget);
        expect(find.byType(ReviewFormPage), findsNothing);
        expect(api.requests, isNot(contains('/api/notifications/50')));
      });
    },
  );

  testWidgets(
    'an unavailable booking cannot open a form for another eligible booking',
    (tester) async {
      final api = ReminderApi()..available = false;
      final push = TestReviewPush(
        initial: const ReviewPushTarget(bookingId: 42),
      );
      await runAppTest(tester, api, push, () async {
        await signIn(tester);
        expect(find.text('Sewa belum bisa diulas'), findsOneWidget);
        expect(find.byType(ReviewFormPage), findsNothing);
      });
    },
  );

  testWidgets(
    'mismatched or unauthorized inbox identifiers cannot open review forms',
    (tester) async {
      final api = ReminderApi()..notificationBooking = 99;
      final push = TestReviewPush(
        initial: const ReviewPushTarget(bookingId: 42, notificationId: 50),
      );
      await runAppTest(tester, api, push, () async {
        await signIn(tester);
        expect(find.byType(ReviewFormPage), findsNothing);
        expect(
          find.text(
            'Pengingat ulasan tidak dapat dibuka. Periksa Ulasan saya.',
          ),
          findsOneWidget,
        );
        expect(api.read, isFalse);
        api.notificationStatus = 404;
        push.opened.add(
          const ReviewPushTarget(bookingId: 42, notificationId: 50),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ReviewFormPage), findsNothing);
        expect(api.read, isFalse);
      });
    },
  );

  testWidgets(
    'a failed eligibility lookup can be retried without losing its target booking',
    (tester) async {
      final api = ReminderApi();
      final push = TestReviewPush();
      await runAppTest(tester, api, push, () async {
        await signIn(tester);
        api.failures = 1;
        push.opened.add(const ReviewPushTarget(bookingId: 42));
        await tester.pumpAndSettle();
        expect(find.text('Ulasan sementara tidak tersedia.'), findsOneWidget);
        await tester.tap(find.text('Coba lagi'));
        await tester.pumpAndSettle();
        expect(find.byType(ReviewFormPage), findsOneWidget);
        expect(find.text('Kos Dahlia'), findsOneWidget);
      });
    },
  );
}
