import '../../../data/repositories/catalog_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/async_view_model.dart';

class HomeViewModel extends AsyncViewModel<List<RecordData>> {
  HomeViewModel(this.repository);
  final CatalogRepository repository;

  Future<void> load() async {
    await run(() => repository.search());
  }
}
