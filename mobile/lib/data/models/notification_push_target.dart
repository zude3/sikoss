enum PushModule {
  complaints('complaintId'),
  billing('billId');

  const PushModule(this.entityKey);
  final String entityKey;
}

class NotificationPushTarget {
  const NotificationPushTarget({
    required this.module,
    this.notificationId,
    this.entityId,
  });

  final PushModule module;
  final int? notificationId;
  final int? entityId;

  static NotificationPushTarget? fromData(Map<String, dynamic> data) {
    final module = PushModule.values
        .where((item) => item.name == data['module'])
        .firstOrNull;
    if (module == null) return null;
    final notificationId = _positiveId(data['notificationId']);
    final entityId = _positiveId(data[module.entityKey]);
    if (notificationId == null && entityId == null) return null;
    return NotificationPushTarget(
      module: module,
      notificationId: notificationId,
      entityId: entityId,
    );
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
