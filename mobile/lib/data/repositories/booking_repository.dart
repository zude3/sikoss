import '../../domain/models/record.dart';
import '../services/api_service.dart';

class BookingRepository {
  const BookingRepository(this._api);
  final ApiService _api;

  Future<List<RecordData>> list({String? status, String? lease}) =>
      _api.list('/bookings', query: {'status': ?status, 'lease': ?lease});
  Future<RecordData> get(int id) => _api.object('/bookings/$id');

  Future<RecordData> submit(
    int typeId,
    String startsOn,
    int months,
    String requestKey,
  ) async => RecordData(
    await _api.request(
      'POST',
      '/bookings',
      body: {'type_id': typeId, 'starts_on': startsOn, 'months': months},
      headers: {'Idempotency-Key': requestKey},
    ) as Json,
  );

  Future<RecordData> edit(int id, String startsOn, int version) async =>
      RecordData(
        await _api.request(
          'PATCH',
          '/bookings/$id',
          body: {'starts_on': startsOn, 'version': version},
        ) as Json,
      );

  Future<void> cancel(int id, int version) async =>
      _api.request('DELETE', '/bookings/$id', query: {'version': '$version'});
}
