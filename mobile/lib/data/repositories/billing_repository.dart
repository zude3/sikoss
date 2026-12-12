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
  Future<void> upload(int id, XFile file) =>
      _api.upload('PUT', '/bills/$id/proof', const {}, file);
  Future<void> delete(int id) async =>
      _api.request('DELETE', '/bills/$id/proof');
}
