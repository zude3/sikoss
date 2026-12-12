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

class ExtensionViewModel
    extends AsyncViewModel<(RecordData, List<RecordData>)> {
  ExtensionViewModel(this.repository, this.id);
  final BillingRepository repository;
  final int id;

  Future<(RecordData, List<RecordData>)> _fetch() async {
    final history = await repository.extensions(id);
    return (await repository.get(id), history);
  }

  Future<bool> load() => run(_fetch);
  Future<bool> request(String date, String reason) => run(() async {
    await repository.requestExtension(id, date, reason);
    return _fetch();
  });
  Future<bool> cancel(int extensionId) => run(() async {
    await repository.cancelExtension(id, extensionId);
    return _fetch();
  });
}

class PaymentMethodViewModel
    extends AsyncViewModel<(RecordData, List<RecordData>)> {
  PaymentMethodViewModel(this.repository, this.id);
  final BillingRepository repository;
  final int id;

  Future<(RecordData, List<RecordData>)> _fetch() async {
    final codes = await repository.paymentCodes(id);
    return (await repository.get(id), codes);
  }

  Future<bool> load() => run(_fetch);
  Future<bool> create(String method) => run(() async {
    await repository.createPaymentCode(id, method);
    return _fetch();
  });
  Future<bool> cancel(int codeId) => run(() async {
    await repository.cancelPaymentCode(id, codeId);
    return _fetch();
  });
}
