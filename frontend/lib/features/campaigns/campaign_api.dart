import '../../core/api.dart';

class CampaignApi {
  const CampaignApi(this.api);
  final ApiClient api;

  Future<List<Json>> list(int offset) => api.list(
    '/campaigns',
    query: {'offset': '$offset', 'limit': '$recordFetchSize'},
  );
  Future<Json> detail(String id) => api.get('/campaigns/$id');
  Future<List<Json>> tasks(
    String id, {
    String? round,
    String? sector,
    String? status,
    String? worker,
    bool removed = false,
    int offset = 0,
  }) => api.list(
    '/campaigns/$id/tasks',
    query: {
      'round_id': ?round,
      'sector_id': ?sector,
      'status': ?status,
      'worker_id': ?worker,
      'include_removed': '$removed',
      'offset': '$offset',
      'limit': '$recordFetchSize',
    },
  );
  Future<Json> candidates(String id, int offset) => api.get(
    '/campaigns/$id/candidates',
    query: {'offset': '$offset', 'limit': '200'},
  );
  Future<Json> map(String id, String round, {String? sector, int offset = 0}) =>
      api.get(
        '/campaigns/$id/map',
        query: {
          'round_id': round,
          'sector_id': ?sector,
          'offset': '$offset',
          'limit': '100',
        },
      );
  Future<Json> communityMap(
    String id, {
    String? round,
    String? sector,
    int offset = 0,
  }) => api.get(
    '/campaigns/$id/community-map',
    query: {
      'round_id': ?round,
      'sector_id': ?sector,
      'offset': '$offset',
      'limit': '100',
    },
  );
  Future<void> save(Json body, {String? id}) async => api.request(
    id == null ? 'POST' : 'PUT',
    id == null ? '/campaigns' : '/campaigns/$id',
    body: body,
  );
  Future<void> command(String id, String action, Json body) async =>
      api.request('POST', '/campaigns/$id/$action', body: body);
  Future<Json> task(String id) => api.get('/campaign-tasks/$id');
  Future<void> taskCommand(String id, String action, Json body) async =>
      api.request('POST', '/campaign-tasks/$id/$action', body: body);
  Future<List<Json>> history(String id, bool task, int offset) => api.list(
    '${task ? '/campaign-tasks' : '/campaigns'}/$id/history',
    query: {'offset': '$offset', 'limit': '$recordFetchSize'},
  );
  Future<Json> evidence(String id) => api.get('/campaign-evidence/$id');
  Future<List<Json>> workers(int offset) => api.list(
    '/admin/users',
    query: {
      'role': 'worker',
      'active': 'true',
      'offset': '$offset',
      'limit': '$recordFetchSize',
    },
  );
}
