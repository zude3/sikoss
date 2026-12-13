import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../../domain/models/record.dart';
import '../services/api_service.dart';

class BillingRepository {
  const BillingRepository(this._api);
  final ApiService _api;
  Future<List<RecordData>> list() => _api.list('/bills');
  Future<RecordData> get(int id) => _api.object('/bills/$id');
  Future<RecordData> quote(int id, String date) async => RecordData(
    await _api.request('GET', '/bills/$id/quote', query: {'date': date})
        as Json,
  );
  Future<Uint8List> proof(int id) => _api.bytes('/bills/$id/proof');
  Future<List<RecordData>> extensions(int id) =>
      _api.list('/bills/$id/extensions');
  Future<RecordData> requestExtension(
    int id,
    String date,
    String reason,
  ) async => RecordData(
    await _api.request(
      'POST',
      '/bills/$id/extensions',
      body: {'requested_due_on': date, 'reason': reason},
    ) as Json,
  );
  Future<void> cancelExtension(int id, int extensionId) async =>
      _api.request('DELETE', '/bills/$id/extensions/$extensionId');
  Future<List<RecordData>> paymentCodes(int id) =>
      _api.list('/bills/$id/payment-codes');
  Future<RecordData> createPaymentCode(int id, String method) async =>
      RecordData(
        await _api.request(
          'POST',
          '/bills/$id/payment-codes',
          body: {'method': method},
        ) as Json,
      );
  Future<void> cancelPaymentCode(int id, int codeId) async =>
      _api.request('DELETE', '/bills/$id/payment-codes/$codeId');
  Future<void> upload(int id, XFile file) =>
      _api.upload('PUT', '/bills/$id/proof', const {}, file);
  Future<void> delete(int id) async =>
      _api.request('DELETE', '/bills/$id/proof');
}
