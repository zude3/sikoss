import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sikos/data/repositories/notification_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/ui/notifications/view_models/inbox_view_model.dart';

void main() {
  testWidgets('loading new inbox notifications does not create local alerts', (
    tester,
  ) async {
    const channel = MethodChannel('id.sikos.sikos/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final deviceCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      deviceCalls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final api = ApiService(
      'http://sikos.test',
      () => 'test-token',
      client: MockClient((request) async {
        expect(request.url.path, '/api/notifications');
        return http.Response(
          jsonEncode([
            {
              'id': 42,
              'module': 'complaints',
              'entity_id': 7,
              'title': 'Komplain diproses',
              'message': 'Ada pembaruan.',
              'read_at': null,
            },
          ]),
          200,
        );
      }),
    );
    final inbox = InboxViewModel(NotificationRepository(api));
    addTearDown(() {
      inbox.dispose();
      api.close();
    });

    expect(await inbox.load(), isTrue);
    expect(inbox.value?.single.id, 42);
    expect(deviceCalls, isEmpty);
  });
}
