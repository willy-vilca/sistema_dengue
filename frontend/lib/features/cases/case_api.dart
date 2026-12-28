import '../../core/api.dart';
import '../../core/record_labels.dart';

class CaseApi {
  const CaseApi(this.api);
  final ApiClient api;
  Future<Json> summary({String? sector, String? from, String? to}) => api.get(
    '/cases/summary',
    query: {'sector_id': ?sector, 'date_from': ?from, 'date_to': ?to},
  );
  Future<List<Json>> reports({
    String? property,
    String? sector,
    String? status,
    String? from,
    String? to,
    int offset = 0,
  }) => api.list(
    '/cases',
    query: {
      'property_id': ?property,
      'sector_id': ?sector,
      'status': ?status,
      'date_from': ?from,
      'date_to': ?to,
      'offset': '$offset',
      'limit': '$recordFetchSize',
    },
  );
  Future<Json> create(Json payload) async => Map<String, dynamic>.from(
    await api.request('POST', '/cases', body: payload) as Map,
  );
  Future<Json> detail(String id) => api.get('/cases/$id');
  Future<List<Json>> history(String id, int offset) => api.list(
    '/cases/$id/history',
    query: {'offset': '$offset', 'limit': '$recordFetchSize'},
  );
  Future<void> change(String id, Json payload) async =>
      api.request('POST', '/cases/$id/change', body: payload);
  Future<List<Json>> workers(String id) =>
      api.list('/cases/workers', query: {'property_id': id});
  Future<String> export({String? sector, String? from, String? to}) async =>
      (await api.get(
            '/cases/export',
            query: {'sector_id': ?sector, 'date_from': ?from, 'date_to': ?to},
          ))['csv']
          as String;
}

const caseStates = {
  'reported': 'Reportado · pendiente de revisión',
  'reviewing': 'En revisión',
  'partial': 'Verificado parcialmente',
  'verified': 'Verificado totalmente',
  'discarded': 'Descartado',
};

String caseLabel(dynamic status) => caseStates[status] ?? 'Estado desconocido';
String caseActionLabel(dynamic action) => caseEventLabel(action);
String caseCommandLabel(dynamic action) =>
    const {
      'review': 'Iniciar revisión',
      'correct': 'Corregir cantidad',
      'verify': 'Validar cantidad',
      'discard': 'Descartar reporte',
      'followup': 'Asignar seguimiento',
      'close': 'Cerrar seguimiento',
      'reopen': 'Reabrir seguimiento',
    }[action] ??
    'Actualizar reporte';
const caseNotice =
    'Los reportes son declaraciones de diagnósticos comunicados. '
    'No constituyen diagnóstico, notificación oficial ni certificación clínica.';
String caseSummaryText(Json row) => row['suppressed'] == true
    ? 'Información insuficiente para publicar cifras. Se protege la privacidad de los hogares.'
    : row['reported_band'] != null
    ? '${row['reported_band']} personas reportadas en el período (intervalo agregado). Consulta las orientaciones de prevención de tu comunidad.'
    : '${row['reported']} reportados · ${row['verified']} verificados · ${row['pending']} pendientes\n'
          '${row['homes']} viviendas con reportes.';
