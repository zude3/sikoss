import '../../domain/models/record.dart';
import '../services/api_service.dart';

class CatalogRepository {
  const CatalogRepository(this._api);
  final ApiService _api;

  Future<List<RecordData>> search({
    String query = '',
    String sort = 'name',
    String min = '',
    String max = '',
    List<String> facilities = const [],
    double? lat,
    double? lng,
    bool record = false,
  }) => _api.list(
    '/catalog/properties',
    query: {
      if (query.isNotEmpty) 'q': query,
      'sort': sort,
      if (min.isNotEmpty) 'min': min,
      if (max.isNotEmpty) 'max': max,
      if (facilities.isNotEmpty) 'facilities': facilities.join(','),
      if (lat != null) 'lat': lat.toString(),
      if (lng != null) 'lng': lng.toString(),
      if (record) 'record': '1',
    },
  );
  Future<RecordData> get(int id) => _api.object('/catalog/properties/$id');
  Future<List<String>> facilities() async =>
      (await _api.list('/catalog/facilities'))
          .map((row) => row.text('name'))
          .toList();
  Future<List<RecordData>> favorites() => _api.list('/catalog/favorites');
  Future<void> favorite(int id, bool alerts) async =>
      _api.request('PUT', '/catalog/favorites/$id', body: {'alerts': alerts});
  Future<void> unfavorite(int id) async =>
      _api.request('DELETE', '/catalog/favorites/$id');
  Future<List<RecordData>> history() => _api.list('/catalog/history');
  Future<void> editHistory(int id, String keyword, Json criteria) async =>
      _api.request(
        'PATCH',
        '/catalog/history/$id',
        body: {'keyword': keyword, 'criteria': criteria},
      );
  Future<void> deleteHistory([int? id]) async => _api.request(
    'DELETE',
    id == null ? '/catalog/history' : '/catalog/history/$id',
  );
}
