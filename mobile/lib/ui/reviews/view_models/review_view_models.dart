import 'package:image_picker/image_picker.dart';

import '../../../data/repositories/booking_repository.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../data/repositories/review_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/async_view_model.dart';

typedef ReviewAccount = (List<RecordData> reviews, List<RecordData> eligible);

class ReviewPropertiesViewModel extends AsyncViewModel<List<RecordData>> {
  ReviewPropertiesViewModel(this.repository);
  final CatalogRepository repository;
  Future<bool> load() => run(() => repository.search());
}

class MyReviewsViewModel extends AsyncViewModel<ReviewAccount> {
  MyReviewsViewModel(this.repository, this.bookings);
  final ReviewRepository repository;
  final BookingRepository bookings;
  Future<ReviewAccount> _read() async =>
      (await repository.mine(), await bookings.list(lease: 'ended'));
  Future<bool> load() => run(_read);
  Future<bool> delete(int id) => run(() async {
    await repository.delete(id);
    return _read();
  });
}

class PropertyReviewsViewModel extends AsyncViewModel<RecordData> {
  PropertyReviewsViewModel(this.repository, this.propertyId);
  final ReviewRepository repository;
  final int propertyId;
  int? stars;
  String sort = 'recent';
  String search = '';
  Future<bool> load() => run(
    () => repository.property(
      propertyId,
      stars: stars,
      sort: sort,
      search: search,
    ),
  );
}

class ReviewComparisonViewModel extends AsyncViewModel<RecordData> {
  ReviewComparisonViewModel(this.repository);
  final ReviewRepository repository;

  Future<bool> compare(int first, int second) =>
      run(() => repository.compare(first, second));

  void clear() {
    value = null;
    error = null;
    notifyListeners();
  }
}

class ReviewFormViewModel extends AsyncViewModel<bool> {
  ReviewFormViewModel(this.repository);
  final ReviewRepository repository;
  Future<bool> save({
    required int booking,
    required int stars,
    required String comment,
    int? id,
    XFile? file,
    bool removePhoto = false,
  }) => run(() async {
    await repository.save(
      booking: booking,
      stars: stars,
      comment: comment,
      id: id,
      file: file,
      removePhoto: removePhoto,
    );
    return true;
  });
}
