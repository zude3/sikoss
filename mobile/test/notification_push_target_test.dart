import 'package:flutter_test/flutter_test.dart';

import 'package:sikos/data/models/notification_push_target.dart';

void main() {
  test('parses complaint and inbox identifiers from an FCM payload', () {
    final target = NotificationPushTarget.fromData({
      'module': 'complaints',
      'complaintId': '42',
      'notificationId': '108',
    });

    expect(target?.module, PushModule.complaints);
    expect(target?.entityId, 42);
    expect(target?.notificationId, 108);
  });

  test('accepts a complaint notification without an inbox identifier', () {
    final target = NotificationPushTarget.fromData({
      'module': 'complaints',
      'complaintId': '42',
    });

    expect(target?.entityId, 42);
    expect(target?.notificationId, isNull);
  });

  test('rejects unrelated modules and invalid identifiers', () {
    expect(
      NotificationPushTarget.fromData({'module': 'catalog', 'billId': '42'}),
      isNull,
    );
    expect(
      NotificationPushTarget.fromData({
        'module': 'complaints',
        'complaintId': '0',
        'notificationId': 'not-an-id',
      }),
      isNull,
    );
  });

  test('parses a billing notification composed in Firebase Console', () {
    final target = NotificationPushTarget.fromData({
      'module': 'billing',
      'billId': '17',
    });
    expect(target?.module, PushModule.billing);
    expect(target?.entityId, 17);
    expect(target?.notificationId, isNull);
    expect(
      NotificationPushTarget.fromData({'module': 'billing', 'billId': '0'}),
      isNull,
    );
    expect(
      NotificationPushTarget.fromData({
        'module': 'billing',
        'complaintId': '17',
      }),
      isNull,
    );
  });
}
