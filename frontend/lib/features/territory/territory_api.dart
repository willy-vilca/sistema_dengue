import '../../core/api.dart';
import 'map_canvas.dart';

class TerritoryApi {
  const TerritoryApi(this.api);
  final ApiClient api;

  Future<MapSettings> settings() async =>
      MapSettings.fromJson(await api.get('/territory/map-config'));
  Future<List<Json>> sectors() => api.list('/sectors');
  Future<List<Json>> catalogs(String category) =>
      api.lookup('/catalogs', query: {'category': category});
  Future<Json> map({
    String? sector,
    required String layer,
    String? from,
    String? to,
  }) => api.get(
    '/territory/map',
    query: {
      'layer': layer,
      'sector_id': ?sector,
      'date_from': ?from,
      'date_to': ?to,
    },
  );
  Future<List<Json>> properties({
    String? sector,
    String? status,
    String search = '',
    int offset = 0,
  }) => api.list(
    '/properties',
    query: {
      'sector_id': ?sector,
      'status': ?status,
      'search': search,
      'offset': '$offset',
      'limit': '$recordFetchSize',
    },
  );
  Future<Json> sharedPrevention(String id, int offset) => api.get(
    '/territory/shared-properties/$id',
    query: {'offset': '$offset', 'limit': '$recordFetchSize'},
  );
  Future<Json> detail(String id) => api.get('/properties/$id');
  Future<List<Json>> history(String id, [int offset = 0]) => api.list(
    '/properties/$id/history',
    query: {'offset': '$offset', 'limit': '$recordFetchSize'},
  );
  Future<Json> save(Json body, {String? id}) async => Map<String, dynamic>.from(
    await api.request(
      id == null ? 'POST' : 'PUT',
      id == null ? '/properties' : '/properties/$id',
      body: body,
    ) as Map,
  );
  Future<Json> check(Json body) async => Map<String, dynamic>.from(
    await api.request('POST', '/properties/check-location', body: body) as Map,
  );
  Future<void> linkAt(Json body) async {
    await api.request('POST', '/household-links/locate', body: body);
  }
}
