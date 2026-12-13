import '../../../data/repositories/notification_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/async_view_model.dart';

class InboxViewModel extends AsyncViewModel<List<RecordData>> {
  InboxViewModel(this.repository);
  final NotificationRepository repository;
  Future<bool> load() => run(repository.inbox);

  Future<void> read(int id) async {
    await repository.read(id);
    await load();
  }

  Future<void> readAll() async {
    await repository.readAll();
    await load();
  }
}
