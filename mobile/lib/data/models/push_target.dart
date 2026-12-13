enum PushModule { catalog, complaints, booking, billing }

class PushTarget {
  const PushTarget._(this.module, this.notificationId, this.entityId);

  final PushModule module;
  final int? notificationId;
  final int? entityId;

  static PushModule? moduleFromData(Map<String, dynamic> data) =>
      switch (data['module']) {
        'catalog' => PushModule.catalog,
        'complaints' => PushModule.complaints,
        'booking' => PushModule.booking,
        'billing' => PushModule.billing,
        _ => null,
      };

  static PushTarget? fromData(Map<String, dynamic> data) {
    final module = moduleFromData(data);
    if (module == null) return null;
    final notificationId = _positiveId(data['notificationId']);
    final entityId = _positiveId(switch (module) {
      PushModule.catalog => data['propertyId'],
      PushModule.complaints => data['complaintId'],
      PushModule.booking => data['bookingId'],
      PushModule.billing => data['billId'],
    });
    if (notificationId == null && entityId == null) return null;
    return PushTarget._(module, notificationId, entityId);
  }

  static int? _positiveId(Object? value) {
    final id = switch (value) {
      int number => number,
      String text => int.tryParse(text),
      _ => null,
    };
    return id != null && id > 0 && id <= 4294967295 ? id : null;
  }
}
