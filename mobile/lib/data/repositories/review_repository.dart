import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../../domain/models/record.dart';
import '../services/api_service.dart';

class ReviewRepository {
  const ReviewRepository(this._api);
  final ApiService _api;
  Future<List<RecordData>> mine() => _api.list('/reviews/mine');
  Future<RecordData> compare(int first, int second) async => RecordData(
    await _api.request(
      'GET',
      '/reviews/compare',
      query: {'first': '$first', 'second': '$second'},
    ) as Json,
  );
  Future<RecordData> property(
    int id, {
    int? stars,
    required String sort,
    String search = '',
  }) async => RecordData(
    await _api.request(
      'GET',
      '/reviews/property/$id',
      query: {
        if (stars != null) 'stars': '$stars',
        'sort': sort,
        if (search.trim().isNotEmpty) 'q': search.trim(),
      },
    ) as Json,
  );
  Future<Uint8List> photo(int id) => _api.bytes('/reviews/$id/photo');
  Future<void> save({
    required int booking,
    required int stars,
    required String comment,
    int? id,
    XFile? file,
    bool removePhoto = false,
  }) => _api.upload(
    id == null ? 'POST' : 'PATCH',
    id == null ? '/reviews' : '/reviews/$id',
    {
      'booking_id': '$booking',
      'stars': '$stars',
      'comment': comment,
      'remove_photo': '$removePhoto',
    },
    file,
  );
  Future<void> delete(int id) async => _api.request('DELETE', '/reviews/$id');
}
