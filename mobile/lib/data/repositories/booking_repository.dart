import 'dart:typed_data';

import '../../domain/models/record.dart';
import '../services/api_service.dart';

class BookingRepository {
  const BookingRepository(this._api);
  final ApiService _api;

  Future<List<RecordData>> list({String? status, String? lease}) =>
      _api.list('/bookings', query: {'status': ?status, 'lease': ?lease});
  Future<RecordData> get(int id) => _api.object('/bookings/$id');

  Future<RecordData> availability(
    int roomId,
    String startsOn,
    int months,
  ) async => RecordData(
    await _api.request(
      'GET',
      '/bookings/availability',
      query: {'room_id': '$roomId', 'starts_on': startsOn, 'months': '$months'},
    ) as Json,
  );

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

  Future<RecordData> extend(int id, int months, String requestKey) async =>
      RecordData(
        await _api.request(
          'POST',
          '/bookings/$id/extensions',
          body: {'months': months},
          headers: {'Idempotency-Key': requestKey},
        ) as Json,
      );

  Future<void> finish(int id, int version) async =>
      _api.request('POST', '/bookings/$id/finish', body: {'version': version});

  Future<void> cancel(int id, int version) async =>
      _api.request('DELETE', '/bookings/$id', query: {'version': '$version'});

  Future<Uint8List> complaintPhoto(int complaintId, int photoId) =>
      _api.bytes('/complaints/$complaintId/photos/$photoId');
}
