import 'package:flutter/material.dart';

const campaignStates = {
  'draft': 'Borrador',
  'scheduled': 'Programada',
  'in_progress': 'En ejecución',
  'completed': 'Finalizada',
  'cancelled': 'Cancelada',
};
const interventionStates = {
  'pending': 'Pendiente',
  'performed': 'Realizada',
  'closed': 'Vivienda cerrada',
  'denied': 'Ingreso no autorizado',
  'partial': 'Visita sin completar',
  'not_performed': 'No realizada',
  'rescheduled': 'Reprogramada',
  'outside': 'Fuera de campaña',
  'removed': 'Retirada del padrón',
};
String campaignLabel(dynamic value) =>
    campaignStates[value] ?? 'Estado no reconocido';
String interventionLabel(dynamic value) =>
    interventionStates[value] ?? 'Estado no reconocido';

IconData interventionIcon(dynamic value) => switch (value) {
  'performed' => Icons.check_circle,
  'closed' => Icons.door_front_door_outlined,
  'denied' || 'not_performed' => Icons.block,
  'partial' => Icons.pending_actions,
  'rescheduled' => Icons.event_repeat,
  'outside' || 'removed' => Icons.home_outlined,
  _ => Icons.schedule,
};
Color interventionColor(dynamic value) => switch (value) {
  'performed' => const Color(0xff176849),
  'closed' || 'denied' || 'not_performed' => const Color(0xff8b3c3c),
  'partial' || 'rescheduled' => const Color(0xff916500),
  'outside' || 'removed' => const Color(0xff777777),
  _ => const Color(0xff4755a0),
};

class InterventionBadge extends StatelessWidget {
  const InterventionBadge(this.value, {super.key});
  final dynamic value;
  @override
  Widget build(BuildContext context) => Chip(
    avatar: Icon(
      interventionIcon(value),
      color: interventionColor(value),
      size: 18,
    ),
    label: Text(interventionLabel(value)),
    backgroundColor: interventionColor(value).withValues(alpha: .08),
  );
}
