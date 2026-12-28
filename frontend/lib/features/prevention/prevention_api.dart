import '../../core/api.dart';

class PreventionApi {
  const PreventionApi(this.api);
  final ApiClient api;
  String home(String id) => '/properties/$id';
  Future<Json> tutorial() => api.get('/prevention/tutorial');
  Future<void> completeTutorial() async {
    await api.request('POST', '/prevention/tutorial/complete');
  }

  Future<List<Json>> alerts(int offset) => api.list(
    '/prevention/alerts',
    query: {'offset': '$offset', 'limit': '$recordFetchSize'},
  );
  Future<Json> detail(String id) => api.get(home(id));
  Future<Json> summary(String id) => api.get('${home(id)}/prevention');
  Future<List<Json>> categories() => api.lookup(
    '/catalogs', query: {'category': 'water_point_type'},
  );
  Future<List<Json>> pointOptions(String id) => api.lookup(
    '${home(id)}/points', query: {'include_eliminated': 'false'},
  );
  Future<List<Json>> points(String id, int offset, bool historical) => api.list(
    '${home(id)}/points',
    query: {
      'offset': '$offset',
      'limit': '$recordFetchSize',
      'include_eliminated': '$historical',
    },
  );
  Future<List<Json>> reviews(String id, int offset) => api.list(
    '${home(id)}/reviews',
    query: {'offset': '$offset', 'limit': '$recordFetchSize'},
  );
  Future<void> savePoint(String id, Json body, {String? pointId}) async {
    await api.request(
      pointId == null ? 'POST' : 'PUT',
      '${home(id)}/points${pointId == null ? '' : '/$pointId'}',
      body: body,
    );
  }

  Future<void> review(String id, Json body) async {
    await api.request('POST', '${home(id)}/reviews', body: body);
  }

  Future<List<Json>> history(String id, String pointId, int offset) => api.list(
    '${home(id)}/points/$pointId/history',
    query: {'offset': '$offset', 'limit': '$recordFetchSize'},
  );
  Future<Json> photo(String id, String pointId, String revisionId) =>
      api.get('${home(id)}/points/$pointId/history/$revisionId/photo');
}
