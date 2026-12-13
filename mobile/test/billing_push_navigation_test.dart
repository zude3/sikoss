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
import 'package:sikos/main.dart';

class TestPush extends Fake implements FirebaseMessagingService {
  final opened = StreamController<PushTarget>.broadcast();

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
  Future<NotificationSettings> requestPermission() async => FakeSettings();
  @override
  Future<String?> ensureRegistrationToken() async => null;
  @override
  Future<void> start() async {}
  @override
  Future<void> dispose() async => opened.close();
}

class FakeSettings extends Fake implements NotificationSettings {}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  for (final tappedBeforeLogin in [true, false]) {
    testWidgets(
      'billing push opens the matching detail (before login: $tappedBeforeLogin)',
      (tester) async {
        const device = MethodChannel('id.sikos.sikos/device');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(device, (_) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(device, null));
        final push = TestPush();
        final requests = <String>[];
        final target = PushTarget.fromData({
          'module': 'billing',
          'billId': '17',
          if (!tappedBeforeLogin) 'notificationId': '108',
        })!;
        await http.runWithClient(
          () async {
            await tester.pumpWidget(SiKosApp(push: push));
            await tester.pumpAndSettle();
            if (tappedBeforeLogin) {
              push.opened.add(target);
              await tester.pumpAndSettle();
              expect(requests, isEmpty);
            }

            final fields = find.byType(TextFormField);
            await tester.enterText(fields.at(0), 'penyewa@example.test');
            await tester.enterText(fields.at(1), 'demo-password');
            await tester.tap(find.text('Masuk Sekarang'));
            await tester.pumpAndSettle();

            if (!tappedBeforeLogin) {
              push.opened.add(target);
              await tester.pumpAndSettle();
            }
            expect(find.text('Detail tagihan'), findsOneWidget);
            expect(find.text('INV-0017 · Kos Uji'), findsOneWidget);
            expect(
              requests.contains('PATCH /api/notifications/108/read'),
              !tappedBeforeLogin,
            );
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          },
          () => MockClient((request) async {
            final path = request.url.path;
            requests.add('${request.method} $path');
            if (path == '/api/notifications/108/read') {
              return http.Response('', 204);
            }
            final payload = switch (path) {
              '/api/auth/login' => {
                'token': 'test-token',
                'user': {'id': 1, 'name': 'Penyewa Uji'},
              },
              '/api/notifications' || '/api/catalog/properties' || '/api/bookings' || '/api/reviews/mine' => [],
              '/api/notifications/108' => {
                'module': 'billing',
                'entity_id': 17,
              },
              '/api/bills/17' => {
                'id': 17,
                'status': 'paid',
                'property_name': 'Kos Uji',
                'starts_on': '2026-12-10',
                'ends_on': '2027-01-10',
                'due_on': '2026-12-10',
                'amount': 1400000,
              },
              _ => throw StateError('Unexpected request: $path'),
            };
            return http.Response(jsonEncode(payload), 200);
          }),
        );
      },
    );
  }
}
