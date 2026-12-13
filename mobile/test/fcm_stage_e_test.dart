import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sikos/data/repositories/auth_repository.dart';
import 'package:sikos/data/services/device_service.dart';

void main() {
  testWidgets('device notification channel shows the same notification once', (
    tester,
  ) async {
    const channel = MethodChannel('id.sikos.sikos/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final device = DeviceService();
    await device.showNotification(108, 'Komplain diproses', 'Pembaruan');
    await device.showNotification(108, 'Komplain diproses', 'Pembaruan');

    expect(calls, hasLength(1));
    expect(calls.single.method, 'notification');
    expect(calls.single.arguments['id'], 108);
  });

  test('logout removes the FCM registration and the authenticated session', () async {
    final methods = <String>[];
    final paths = <String>[];
    final client = MockClient((request) async {
      methods.add(request.method);
      paths.add(request.url.path);
      return http.Response('', 204);
    });
    final auth = AuthRepository(
      'http://sikos.test',
      client: client,
    );
    addTearDown(auth.dispose);

    await auth.signOut(registrationId: 'valid-fcm-registration-token');

    expect(methods, ['DELETE', 'POST']);
    expect(paths, ['/api/devices/fcm-token', '/api/auth/logout']);
  });
}
