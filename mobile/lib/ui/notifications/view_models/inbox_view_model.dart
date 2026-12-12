import 'package:flutter/services.dart';

import '../../../data/repositories/notification_repository.dart';
import '../../../data/services/device_service.dart';
import '../../../domain/models/record.dart';
import '../../core/async_view_model.dart';

class InboxViewModel extends AsyncViewModel<List<RecordData>> {
  InboxViewModel(this.repository);
  final NotificationRepository repository;
  int? _last;
  Future<bool> load() => run(() async {
    final rows = await repository.inbox();
    final previous = _last;
    if (previous != null) {
      for (final row in rows.reversed.where(
        (entry) => entry.id > previous && !entry.has('read_at'),
      )) {
        try {
          await DeviceService().showNotification(
            row.id,
            row.text('title'),
            row.text('message'),
          );
        } on PlatformException {
          // Each event remains visible in the in-app inbox.
        } on MissingPluginException {
          // The in-app inbox also works outside Android.
        }
      }
    }
    _last = rows.firstOrNull?.id ?? previous ?? 0;
    return rows;
  });

  Future<void> read(int id) async {
    await repository.read(id);
    await load();
  }

  Future<void> readAll() async {
    await repository.readAll();
    await load();
  }
}
