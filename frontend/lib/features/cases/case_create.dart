import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../inspections/inspection_status.dart' show isoDate;
import '../territory/property_editor.dart' show newRequestId;
import '../territory/territory_api.dart';
import 'case_api.dart';

Future<Json?> chooseCaseHome(BuildContext context, ApiClient api) =>
    Navigator.push<Json>(
      context,
      MaterialPageRoute(builder: (_) => _HomeChooser(api: api)),
    );

class _HomeChooser extends StatefulWidget {
  const _HomeChooser({required this.api});
  final ApiClient api;
  @override
  State<_HomeChooser> createState() => _HomeChooserState();
}

class _HomeChooserState extends State<_HomeChooser> {
  final search = TextEditingController();
  int offset = 0;
  late Future<List<Json>> homes = load();
  Future<List<Json>> load() =>
      TerritoryApi(widget.api)
          .properties(search: search.text, status: 'active', offset: offset);
  void refresh({bool reset = false}) => setState(() {
    if (reset) offset = 0;
    homes = load();
  });
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Seleccionar inmueble')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: search,
          onSubmitted: (_) => refresh(reset: true),
          decoration: InputDecoration(
            labelText: 'Dirección o código',
            suffixIcon: IconButton(
              icon: const Icon(Icons.search),
              tooltip: 'Buscar',
              onPressed: () => refresh(reset: true),
            ),
          ),
        ),
        const SizedBox(height: 12),
        AsyncPanel(
          future: homes,
          retry: refresh,
          builder: (items) => Column(
            children: [
              if (items.isEmpty)
                const EmptyBox(
                  'No hay inmuebles activos disponibles. Registra o vincula uno primero.',
                ),
              for (final h in items.take(recordPageSize))
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.home_outlined),
                    title: Text('${h['code']}'),
                    subtitle: Text('${h['address']}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(context, h),
                  ),
                ),
              Wrap(
                spacing: 12,
                children: [
                  OutlinedButton(
                    onPressed: offset == 0
                        ? null
                        : () {
                            offset -= recordPageSize;
                            refresh();
                          },
                    child: const Text('Anterior'),
                  ),
                  OutlinedButton(
                    onPressed: items.length <= recordPageSize
                        ? null
                        : () {
                            offset += recordPageSize;
                            refresh();
                          },
                    child: const Text('Siguiente'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class CaseCreatePage extends StatefulWidget {
  const CaseCreatePage({
    super.key,
    required this.service,
    required this.home,
    required this.citizen,
  });
  final CaseApi service;
  final Json home;
  final bool citizen;
  @override
  State<CaseCreatePage> createState() => _CaseCreatePageState();
}

class _CaseCreatePageState extends State<CaseCreatePage> {
  final form = GlobalKey<FormState>();
  final date = TextEditingController(text: isoDate(DateTime.now()));
  final quantity = TextEditingController(text: '1');
  final note = TextEditingController();
  final requestId = newRequestId();
  bool declared = false,
      consent = false,
      busy = false,
      duplicate = false,
      duplicateAck = false;
  String source = 'household';
  String? error;
  @override
  void dispose() {
    date.dispose();
    quantity.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> pickDate() async {
    final today = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(date.text) ?? today,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (selected != null && mounted) {
      setState(() => date.text = isoDate(selected));
    }
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    if (!declared || !consent || (duplicate && !duplicateAck)) {
      setState(
        () => error = 'Confirma las declaraciones y, si corresponde, la revisión de duplicados.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.service.create({
        'request_id': requestId,
        'property_id': widget.home['id'],
        'diagnosis_date': date.text,
        'quantity': int.parse(quantity.text),
        'source': source,
        'diagnosis_declared': declared,
        'privacy_ack': consent,
        'note': note.text.trim(),
        'duplicate_ack': duplicateAck,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          if (e is ApiFailure && e.code == 'possible_case_duplicate') {
            duplicate = true;
          }
          error = errorMessage(e);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Registrar reporte')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Inmueble ${widget.home['code']}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text('${widget.home['address']}'),
                      const SizedBox(height: 8),
                      const Text(caseNotice),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Panel(
                  child: Form(
                    key: form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: date,
                          enabled: !busy,
                          readOnly: true,
                          onTap: pickDate,
                          decoration: const InputDecoration(
                            labelText: 'Fecha del diagnóstico comunicado',
                            suffixIcon: Icon(Icons.calendar_today),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: quantity,
                          enabled: !busy,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Cantidad de personas diagnosticadas',
                          ),
                          validator: (value) {
                            final n = int.tryParse(value ?? '');
                            return n == null || n < 1 || n > 1000
                                ? 'Ingresa una cantidad de 1 a 1000.'
                                : null;
                          },
                        ),
                        if (!widget.citizen) ...[
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: source,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Fuente del reporte',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'household',
                                child: Text('Declaración del hogar'),
                              ),
                              DropdownMenuItem(
                                value: 'health_professional',
                                child: Text('Profesional de salud'),
                              ),
                              DropdownMenuItem(
                                value: 'authorized_record',
                                child: Text('Registro autorizado'),
                              ),
                            ],
                            onChanged: busy
                                ? null
                                : (v) => setState(() => source = v!),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: note,
                          enabled: !busy,
                          maxLength: 240,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Observación mínima (opcional)',
                            helperText: 'No incluyas nombres, DNI, documentos ni resultados clínicos.',
                            helperMaxLines: 3,
                          ),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: declared,
                          title: const Text(
                            'Declaro que el diagnóstico fue comunicado por un establecimiento o profesional de salud.',
                          ),
                          onChanged: busy
                              ? null
                              : (v) => setState(() => declared = v!),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: consent,
                          title: const Text(
                            'He leído el aviso y estoy autorizado para registrar esta información. Solo el hogar vinculado y personal autorizado podrán ver el reporte; el resto verá agregados.',
                          ),
                          onChanged: busy
                              ? null
                              : (v) => setState(() => consent = v!),
                        ),
                        if (duplicate) ...[
                          const Text(
                            'Posible duplicado. Consulta los reportes de la vivienda y esta fecha antes de continuar.',
                          ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: duplicateAck,
                            title: const Text(
                              'Confirmo que se trata de personas distintas y no de un reporte repetido.',
                            ),
                            onChanged: busy
                                ? null
                                : (v) => setState(() => duplicateAck = v!),
                          ),
                        ],
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        FilledButton.icon(
                          onPressed: busy ? null : save,
                          icon: const Icon(Icons.save_outlined),
                          label: Text(busy ? 'Guardando…' : 'Guardar reporte'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
