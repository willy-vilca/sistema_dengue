import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/components.dart';
import '../../core/theme.dart';
import 'prevention_api.dart';

class LearnPage extends StatefulWidget {
  const LearnPage({super.key, required this.api, this.onComplete});
  final ApiClient api;
  final VoidCallback? onComplete;
  @override
  State<LearnPage> createState() => _LearnPageState();
}

class _LearnPageState extends State<LearnPage> {
  late final service = PreventionApi(widget.api);
  late Future<Json> data = service.tutorial();
  int step = 0;
  bool saving = false;
  static const steps = [
    (
      Icons.water_drop_outlined,
      '1. Identifica acumulaciones',
      'Busca depósitos, baldes, macetas, objetos en desuso y lugares donde pueda permanecer agua. Un punto declarado no demuestra que existan larvas.',
    ),
    (
      Icons.home_work_outlined,
      '2. Recorre cada espacio',
      'Revisa patio, cocina, azotea, jardín y otros espacios de todos los pisos. Incluye los espacios sin puntos y no des por segura una zona sin revisarla.',
    ),
    (
      Icons.shield_outlined,
      '3. Protege o retira',
      'Mantén cerrados los depósitos que se usan. Limpia los recipientes y sus bordes; vacía y voltea los que no necesitas y retira objetos que acumulen lluvia.',
    ),
    (
      Icons.fact_check_outlined,
      '4. Registra y vuelve a revisar',
      'Declara cada punto como pendiente, en riesgo o protegido. Registra tus correcciones y confirma que revisaste todos los espacios, incluso si no encontraste puntos.',
    ),
  ];
  void reload() => setState(() {
    data = service.tutorial();
  });

  Future<void> complete() async {
    setState(() => saving = true);
    try {
      await service.completeTutorial();
      if (!mounted) return;
      reload();
      widget.onComplete?.call();
      if (mounted) {
        notifyUser(
          context,
          'Tutorial completado. Puedes consultarlo cuando quieras.',
        );
      }
    } catch (e) {
      if (mounted) notifyUser(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PageHeading(
        'Aprender y prevenir',
        'Una revisión sencilla de tu vivienda ayuda a organizar la prevención.',
      ),
      AsyncPanel(
        future: data,
        retry: reload,
        builder: (value) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Paso ${step + 1} de ${steps.length}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: (step + 1) / steps.length),
                  const SizedBox(height: 24),
                  Center(
                    child: Container(
                      width: 116,
                      height: 116,
                      decoration: BoxDecoration(
                        color: mint,
                        borderRadius: BorderRadius.circular(32),
                      ),
                      child: Icon(steps[step].$1, size: 64, color: teal),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    steps[step].$2,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 10),
                  Text(steps[step].$3),
                  const SizedBox(height: 22),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      if (step > 0)
                        OutlinedButton(
                          onPressed: saving
                              ? null
                              : () => setState(() => step--),
                          child: const Text('Anterior'),
                        ),
                      if (step < steps.length - 1)
                        FilledButton.icon(
                          onPressed: () => setState(() => step++),
                          label: const Text('Siguiente'),
                          icon: const Icon(Icons.arrow_forward),
                        )
                      else
                        FilledButton.icon(
                          onPressed: saving ? null : complete,
                          icon: const Icon(Icons.check),
                          label: Text(
                            saving ? 'Guardando…' : 'Completar tutorial',
                          ),
                        ),
                    ],
                  ),
                  if (value['completed'] == true)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text('Tutorial completado anteriormente.'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Recomendaciones de la organización',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  RecordPages<Json>(
                    items: jsonList(value['items'] ?? []),
                    builder: (context, page, start) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final entry in page)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.check_circle_outline,
                              color: teal,
                            ),
                            title: Text('${entry['label']}'),
                            subtitle: '${entry['description']}'.isEmpty
                                ? null
                                : Text('${entry['description']}'),
                          ),
                      ],
                    ),
                  ),
                  const Text(
                    'Orientación preventiva general basada en MINSA, NTS 211-MINSA/DGIESP-2024. No certifica ausencia de dengue ni reemplaza una inspección.',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
