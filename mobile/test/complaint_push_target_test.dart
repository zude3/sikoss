import 'package:flutter_test/flutter_test.dart';

import 'package:sikos/data/models/complaint_push_target.dart';

void main() {
  test('parses complaint and inbox identifiers from an FCM payload', () {
    final target = ComplaintPushTarget.fromData({
      'module': 'complaints',
      'complaintId': '42',
      'notificationId': '108',
    });

    expect(target?.complaintId, 42);
    expect(target?.notificationId, 108);
  });

  test('accepts a complaint notification without an inbox identifier', () {
    final target = ComplaintPushTarget.fromData({
      'module': 'complaints',
      'complaintId': '42',
    });

    expect(target?.complaintId, 42);
    expect(target?.notificationId, isNull);
  });

  test('rejects unrelated modules and invalid identifiers', () {
    expect(
      ComplaintPushTarget.fromData({'module': 'billing', 'complaintId': '42'}),
      isNull,
    );
    expect(
      ComplaintPushTarget.fromData({
        'module': 'complaints',
        'complaintId': '0',
        'notificationId': 'not-an-id',
      }),
      isNull,
    );
  });
}
