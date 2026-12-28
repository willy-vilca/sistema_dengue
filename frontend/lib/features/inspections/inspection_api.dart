import '../../core/api.dart';

class InspectionApi {
  const InspectionApi(this.api);
  final ApiClient api;

  Future<Json> panel() => api.get('/inspections/panel');
  Future<List<Json>> visits({
    String? property,
    String? sector,
    String? worker,
    String? status,
    String? from,
    String? to,
    String? search,
    int offset = 0,
  }) => api.list(
    '/inspections',
    query: {
      'property_id': ?property,
      if (sector != null && sector.isNotEmpty) 'sector_id': sector,
      if (worker != null && worker.isNotEmpty) 'worker_id': worker,
      if (status != null && status.isNotEmpty) 'status': status,
      if (from != null && from.isNotEmpty) 'date_from': from,
      if (to != null && to.isNotEmpty) 'date_to': to,
      if (search != null && search.isNotEmpty) 'search': search,
      'offset': '$offset',
      'limit': '$recordFetchSize',
    },
  );
  Future<List<Json>> tasks({
    String? property,
    String? status,
    int offset = 0,
  }) => api.list(
    '/followups',
    query: {
      'property_id': ?property,
      if (status != null && status.isNotEmpty) 'status': status,
      'offset': '$offset',
      'limit': '$recordFetchSize',
    },
  );
  Future<List<Json>> visitOptions(String property) => api.lookup(
    '/inspections', query: {'property_id': property},
  );
  Future<List<Json>> taskOptions(String property) => api.lookup(
    '/followups', query: {'property_id': property},
  );
  Future<Json> visit(String id) => api.get('/inspections/$id');
  Future<Json> task(String id) => api.get('/followups/$id');
  Future<List<Json>> workers(String property) =>
      api.list('/inspections/workers', query: {'property_id': property});
  Future<List<Json>> allWorkers() =>
      api.lookup('/admin/users', query: {'role': 'worker'});
  Future<List<Json>> sectors() => api.list('/sectors');
  Future<void> create(Json body) async =>
      api.request('POST', '/inspections', body: body);
  Future<void> visitCommand(
    String id,
    String action,
    Json body, {
    String method = 'POST',
  }) async => api.request(method, '/inspections/$id/$action', body: body);
  Future<void> taskCommand(
    String id,
    String action,
    Json body, {
    String method = 'POST',
  }) async => api.request(method, '/followups/$id/$action', body: body);
  Future<List<Json>> history(String id, bool task, int offset) => api.list(
    '${task ? '/followups' : '/inspections'}/$id/history',
    query: {'offset': '$offset', 'limit': '$recordFetchSize'},
  );
  Future<Json> evidence(String id) => api.get('/inspection-evidence/$id');
}
