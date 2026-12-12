import 'package:image_picker/image_picker.dart';

import '../../../data/repositories/billing_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/async_view_model.dart';

class BillingListViewModel extends AsyncViewModel<List<RecordData>> {
  BillingListViewModel(this.repository);
  final BillingRepository repository;
  Future<bool> load() => run(repository.list);
}

class BillingDetailViewModel extends AsyncViewModel<RecordData> {
  BillingDetailViewModel(this.repository, this.id);
  final BillingRepository repository;
  final int id;
  Future<bool> load() => run(() => repository.get(id));
  Future<bool> deleteProof() => run(() async {
    await repository.delete(id);
    return repository.get(id);
  });
}

class ProofUploadViewModel extends AsyncViewModel<bool> {
  ProofUploadViewModel(this.repository, this.id);
  final BillingRepository repository;
  final int id;
  Future<bool> upload(XFile file) => run(() async {
    await repository.upload(id, file);
    return true;
  });
}

class QuoteViewModel extends AsyncViewModel<RecordData> {
  QuoteViewModel(this.repository, this.id);
  final BillingRepository repository;
  final int id;

  Future<bool> load(String date) => run(() => repository.quote(id, date));
}
