class ComplaintPushTarget {
  const ComplaintPushTarget({this.notificationId, this.complaintId});

  final int? notificationId;
  final int? complaintId;

  static ComplaintPushTarget? fromData(Map<String, dynamic> data) {
    if (data['module'] != 'complaints') return null;
    final notificationId = _positiveId(data['notificationId']);
    final complaintId = _positiveId(data['complaintId']);
    if (notificationId == null && complaintId == null) return null;
    return ComplaintPushTarget(
      notificationId: notificationId,
      complaintId: complaintId,
    );
  }

  static int? _positiveId(Object? value) {
    final id = switch (value) {
      int number => number,
      String text => int.tryParse(text),
      _ => null,
    };
    return id != null && id > 0 ? id : null;
  }
}
