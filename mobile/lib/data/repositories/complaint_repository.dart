import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../../domain/models/record.dart';
import '../services/api_service.dart';

class ComplaintRepository {
  const ComplaintRepository(this._api);
  final ApiService _api;
  Future<List<RecordData>> list() => _api.list('/complaints');
  Future<RecordData> get(int id) => _api.object('/complaints/$id');
  Future<Uint8List> photo(int id, {int? photoId}) => _api.bytes(
    photoId == null
        ? '/complaints/$id/photo'
        : '/complaints/$id/photos/$photoId',
  );
  Future<void> save({
    required int booking,
    required String category,
    required String description,
    int? id,
    required List<XFile> files,
    List<int>? keepPhotoIds,
  }) => _api.upload(
    id == null ? 'POST' : 'PATCH',
    id == null ? '/complaints' : '/complaints/$id',
    {
      'booking_id': '$booking',
      'category': category,
      'description': description,
      if (keepPhotoIds != null) 'keep_photo_ids': keepPhotoIds.join(','),
    },
    null,
    additionalFiles: files,
  );
  Future<void> delete(int id) async =>
      _api.request('DELETE', '/complaints/$id');
  Future<void> confirm(int id) async =>
      _api.request('POST', '/complaints/$id/confirm');

  Future<void> reportNotResolved(int id, String reason) async => _api.request(
    'POST',
    '/complaints/$id/not-resolved',
    body: {'reason': reason},
  );

  Future<void> rate(int id, int stars, String comment) async => _api.request(
    'POST',
    '/complaints/$id/rating',
    body: {'stars': stars, 'comment': comment},
  );
}
