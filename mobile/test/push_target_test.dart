import 'package:flutter_test/flutter_test.dart';

import 'package:sikos/data/models/push_target.dart';

void main() {
  test('parses complaint and inbox identifiers from an FCM payload', () {
    final target = PushTarget.fromData({
      'module': 'complaints',
      'complaintId': '42',
      'notificationId': '108',
    });

    expect(target?.module, PushModule.complaints);
    expect(target?.entityId, 42);
    expect(target?.notificationId, 108);
  });

  test('accepts a complaint notification without an inbox identifier', () {
    final target = PushTarget.fromData({
      'module': 'complaints',
      'complaintId': '42',
    });

    expect(target?.entityId, 42);
    expect(target?.notificationId, isNull);
  });

  test('routes catalog payloads using the property identifier', () {
    final target = PushTarget.fromData({
      'module': 'catalog',
      'propertyId': '9',
      'notificationId': '109',
    });

    expect(target?.module, PushModule.catalog);
    expect(target?.entityId, 9);
    expect(target?.notificationId, 109);
    expect(
      PushTarget.fromData({'module': 'catalog', 'complaintId': '9'}),
      isNull,
    );
    expect(
      PushTarget.fromData({'module': 'complaints', 'propertyId': '9'}),
      isNull,
    );
  });

  test('parses a billing notification composed in Firebase Console', () {
    final target = PushTarget.fromData({'module': 'billing', 'billId': '17'});
    expect(target?.module, PushModule.billing);
    expect(target?.entityId, 17);
    expect(target?.notificationId, isNull);
    expect(
      PushTarget.fromData({'module': 'billing', 'billId': '4294967296'}),
      isNull,
    );
  });

  test('rejects unrelated modules and invalid identifiers', () {
    expect(
      PushTarget.fromData({'module': 'billing', 'complaintId': '42'}),
      isNull,
    );
    expect(
      PushTarget.fromData({
        'module': 'complaints',
        'complaintId': '0',
        'notificationId': 'not-an-id',
      }),
      isNull,
    );
  });

  test('routes booking payloads using the reservation identifier', () {
    final target = PushTarget.fromData({
      'module': 'booking',
      'bookingId': '42',
      'notificationId': '108',
    });

    expect(target?.module, PushModule.booking);
    expect(target?.entityId, 42);
    expect(target?.notificationId, 108);
    expect(
      PushTarget.fromData({'module': 'booking', 'complaintId': '42'}),
      isNull,
    );
  });
}
