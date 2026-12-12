import 'package:image_picker/image_picker.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/complaint_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/async_view_model.dart';

class ComplaintListViewModel extends AsyncViewModel<List<RecordData>> {
  ComplaintListViewModel(this.repository);
  final ComplaintRepository repository;
  Future<bool> load() => run(repository.list);
}

class ComplaintDetailViewModel extends AsyncViewModel<RecordData> {
  ComplaintDetailViewModel(this.repository, this.id);
  final ComplaintRepository repository;
  final int id;
  Future<bool> load() => run(() => repository.get(id));
  Future<bool> confirm() => run(() async {
    await repository.confirm(id);
    return repository.get(id);
  });

  Future<bool> reportNotResolved(String reason) => run(() async {
    await repository.reportNotResolved(id, reason);
    return repository.get(id);
  });

  Future<bool> rate(int stars, String comment) => run(() async {
    await repository.rate(id, stars, comment);
    return repository.get(id);
  });
}

class ComplaintFormViewModel extends AsyncViewModel<bool> {
  ComplaintFormViewModel(this.repository, this.bookings);
  final ComplaintRepository repository;
  final BookingRepository bookings;
  Future<List<RecordData>> activeLeases() => bookings.list(lease: 'active');
  Future<bool> save({
    required int booking,
    required String category,
    required String description,
    int? id,
    required List<XFile> files,
    List<int>? keepPhotoIds,
  }) => run(() async {
    await repository.save(
      booking: booking,
      category: category,
      description: description,
      id: id,
      files: files,
      keepPhotoIds: keepPhotoIds,
    );
    return true;
  });
  Future<bool> delete(int id) => run(() async {
    await repository.delete(id);
    return true;
  });
}
