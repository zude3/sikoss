import 'dart:math';

import '../../../data/repositories/booking_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/async_view_model.dart';

class BookingListViewModel extends AsyncViewModel<List<RecordData>> {
  BookingListViewModel(this.repository);
  final BookingRepository repository;
  String? status;
  Future<void> load() async => run(() => repository.list(status: status));
  Future<void> filter(String? next) async {
    status = next;
    await load();
  }
}

class BookingDetailViewModel extends AsyncViewModel<RecordData> {
  BookingDetailViewModel(this.repository, this.id);
  final BookingRepository repository;
  final int id;
  Future<bool> load() => run(() => repository.get(id));
  Future<bool> finish(int version) => run(() async {
    await repository.finish(id, version);
    return repository.get(id);
  });
  Future<bool> cancel(int version) => run(() async {
    await repository.cancel(id, version);
    return repository.get(id);
  });
}

class BookingFormViewModel extends AsyncViewModel<RecordData> {
  BookingFormViewModel(this.repository);
  final BookingRepository repository;
  (String, int, String, int)? _submission;
  String? _requestKey;

  String _keyFor((String, int, String, int) submission) {
    if (_submission != submission) {
      _submission = submission;
      final random = Random.secure();
      _requestKey = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
    }
    return _requestKey!;
  }

  Future<bool> submit(int typeId, String startsOn, int months) => run(
    () => repository.submit(
      typeId,
      startsOn,
      months,
      _keyFor(('booking', typeId, startsOn, months)),
    ),
  );

  Future<bool> extend(int id, int months) => run(
    () => repository.extend(id, months, _keyFor(('extension', id, '', months))),
  );
  Future<bool> reschedule(int id, String startsOn, int version) =>
      run(() => repository.edit(id, startsOn, version));
}
