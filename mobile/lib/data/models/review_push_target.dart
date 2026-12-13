class ReviewPushTarget {
  const ReviewPushTarget({this.notificationId, this.bookingId});

  final int? notificationId;
  final int? bookingId;

  static ReviewPushTarget? fromData(Map<String, dynamic> data) {
    if (data['module'] != 'reviews') return null;
    final notificationId = _id(data['notificationId']);
    final bookingId = _id(data['bookingId']);
    if (data.containsKey('notificationId') && notificationId == null) {
      return null;
    }
    if (data.containsKey('bookingId') && bookingId == null) {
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
