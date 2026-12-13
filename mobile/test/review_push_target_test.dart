import 'package:flutter_test/flutter_test.dart';
import 'package:sikos/data/models/review_push_target.dart';

void main() {
  test('review push parses its booking and notification identifiers', () {
    final target = ReviewPushTarget.fromData({
      'module': 'reviews',
      'bookingId': '42',
      'notificationId': '50',
    });
    expect(target?.bookingId, 42);
    expect(target?.notificationId, 50);
  });

  test('review pushes support inbox lookup and a booking-only Firebase console test', () {
    final inbox = ReviewPushTarget.fromData({
      'module': 'reviews',
      'notificationId': 50,
    });
    final booking = ReviewPushTarget.fromData({
      'module': 'reviews',
      'bookingId': '42',
    });
    expect(inbox?.notificationId, 50);
    expect(inbox?.bookingId, isNull);
    expect(booking?.bookingId, 42);
    expect(booking?.notificationId, isNull);
  });

  test('review pushes accept legacy snake-case identifiers', () {
    final target = ReviewPushTarget.fromData({
      'module': 'reviews',
      'booking_id': '42',
      'notification_id': '50',
    });
    expect(target?.bookingId, 42);
    expect(target?.notificationId, 50);

    expect(
      ReviewPushTarget.fromData({
        'module': 'reviews',
        'bookingId': '42',
        'booking_id': '43',
      }),
      isNull,
    );
  });

  test('review pushes reject unrelated modules and malformed identifiers', () {
    expect(
      ReviewPushTarget.fromData({'module': 'complaints', 'bookingId': '42'}),
      isNull,
    );
    expect(ReviewPushTarget.fromData({'module': 'reviews'}), isNull);
    for (final invalid in [
      null,
      '',
      '0',
      '-1',
      '1.5',
      '1e2',
      '4294967296',
      1.5,
      -1,
    ]) {
      expect(
        ReviewPushTarget.fromData({'module': 'reviews', 'bookingId': invalid}),
        isNull,
      );
      expect(
        ReviewPushTarget.fromData({
          'module': 'reviews',
          'bookingId': '42',
          'notificationId': invalid,
        }),
        isNull,
      );
    }
  });
}
