class ReviewPushTarget {
  const ReviewPushTarget({this.notificationId, this.bookingId});

  final int? notificationId;
  final int? bookingId;

  static ReviewPushTarget? fromData(Map<String, dynamic> data) {
    if (data['module'] != 'reviews') return null;
    final notificationId = _idFromAliases(data, const [
      'notificationId',
      'notification_id',
    ]);
    final bookingId = _idFromAliases(data, const ['bookingId', 'booking_id']);
    if (notificationId == null &&
        data.keys.any(
          (key) => key == 'notificationId' || key == 'notification_id',
        )) {
      return null;
    }
    if (bookingId == null &&
        data.keys.any((key) => key == 'bookingId' || key == 'booking_id')) {
      return null;
    }
    if (notificationId == null && bookingId == null) {
      return null;
    }
    return ReviewPushTarget(
      notificationId: notificationId,
      bookingId: bookingId,
    );
  }

  static int? _idFromAliases(Map<String, dynamic> data, List<String> aliases) {
    int? result;
    var found = false;
    for (final alias in aliases) {
      if (!data.containsKey(alias)) continue;
      found = true;
      final id = _id(data[alias]);
      if (id == null) return null;
      if (result != null && result != id) return null;
      result = id;
    }
    return found ? result : null;
  }

  static int? _id(Object? value) {
    final id = switch (value) {
      int number => number,
      String text =>
        RegExp(r'^[1-9][0-9]*$').hasMatch(text) ? int.tryParse(text) : null,
      _ => null,
    };
    return id != null && id > 0 && id <= 4294967295 ? id : null;
  }
}
