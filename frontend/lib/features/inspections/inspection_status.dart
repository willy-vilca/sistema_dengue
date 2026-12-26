import 'package:flutter/material.dart';

const visitStates = <String, String>{
  'scheduled': 'Programada',
  'in_progress': 'En curso',
  'completed': 'Realizada',
  'partial': 'Parcial',
  'closed': 'Vivienda cerrada',
  'uninhabited': 'Deshabitada',
  'denied': 'Ingreso no autorizado',
  'rescheduled': 'Reprogramada',
};
const taskStates = <String, String>{
  'pending': 'Pendiente',
  'done': 'Realizado',
  'verified': 'Verificado',
  'reopened': 'Reabierto',
};
const openVisits = ['scheduled', 'in_progress'];
const responsibilityLabels = {
  'household': 'Hogar vinculado',
  'worker': 'Trabajador asignado',
};
String visitLabel(dynamic value) => visitStates[value] ?? '$value';
String taskLabel(dynamic value) => taskStates[value] ?? '$value';
String actionLabel(dynamic value) =>
    const {
      'assigned': 'Asignación inicial',
      'reassigned': 'Reasignación',
      'started': 'Inicio de visita',
      'point_observed': 'Resultado por punto',
      'finished': 'Resultado de visita',
      'task_created': 'Hallazgo y seguimiento',
      'task_done': 'Corrección registrada',
      'task_verified': 'Corrección verificada',
      'task_reopened': 'Seguimiento reabierto',
      'task_reassigned': 'Reasignación de seguimiento',
    }[value] ??
    '$value';
IconData visitIcon(dynamic value) => switch (value) {
  'completed' => Icons.task_alt,
  'in_progress' => Icons.play_circle_outline,
  'scheduled' => Icons.event_available,
  'partial' => Icons.pending_actions,
  'closed' => Icons.door_front_door_outlined,
  'denied' => Icons.block,
  'uninhabited' => Icons.home_outlined,
  'rescheduled' => Icons.event_repeat,
  _ => Icons.assignment_outlined,
};
Color visitColor(dynamic value) => switch (value) {
  'completed' => const Color(0xff176849),
  'in_progress' => const Color(0xff15679a),
  'scheduled' => const Color(0xff4755a0),
  'partial' || 'rescheduled' => const Color(0xff916500),
  'closed' || 'denied' || 'uninhabited' => const Color(0xff8b3c3c),
  _ => const Color(0xff425d58),
};
String verificationLabel(dynamic value) => switch (value) {
  'verified' => 'Verificación de campo vigente',
  'pending_reverification' => 'Actualización pendiente de verificar',
  _ => 'Sin verificación de campo',
};
String isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
String displayDate(dynamic value) {
  final t = DateTime.tryParse('$value');
  return t == null
      ? '—'
      : '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year}';
}

class VisitBadge extends StatelessWidget {
  const VisitBadge(this.value, {super.key});
  final dynamic value;
  @override
  Widget build(BuildContext context) => Chip(
    avatar: Icon(visitIcon(value), color: visitColor(value), size: 18),
    label: Text(visitLabel(value)),
    backgroundColor: visitColor(value).withValues(alpha: .08),
  );
}

class TaskBadge extends StatelessWidget {
  const TaskBadge(this.value, {super.key});
  final dynamic value;
  @override
  Widget build(BuildContext context) => Chip(
    label: Text(taskLabel(value)),
    avatar: Icon(
      value == 'verified'
          ? Icons.task_alt
          : value == 'reopened'
          ? Icons.refresh
          : Icons.pending_actions,
      size: 18,
    ),
  );
}
