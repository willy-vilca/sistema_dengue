import 'package:flutter/material.dart';

const pointStates = <String, String>{
  'pending': 'Pendiente de evaluar',
  'risk': 'En riesgo',
  'protected': 'Protegido',
  'eliminated': 'Eliminado',
};

String preventionLabel(dynamic status) => switch (status) {
  'risk' => 'Riesgo declarado',
  'protected' => 'Protección declarada vigente',
  'pending' => 'Revisión pendiente',
  'no_points' => 'Sin puntos identificados',
  _ => 'Sin evaluar',
};

Color preventionColor(dynamic status) => switch (status) {
  'risk' => const Color(0xffa52628),
  'protected' => const Color(0xff18714e),
  'pending' => const Color(0xff936100),
  'no_points' => const Color(0xff245ea6),
  _ => const Color(0xff626b70),
};

IconData preventionIcon(dynamic status) => switch (status) {
  'risk' => Icons.warning_amber_rounded,
  'protected' => Icons.shield_outlined,
  'pending' => Icons.schedule,
  'no_points' => Icons.water_drop_outlined,
  _ => Icons.help_outline,
};

class PreventionBadge extends StatelessWidget {
  const PreventionBadge(this.status, {super.key, this.point = false});
  final dynamic status;
  final bool point;
  @override
  Widget build(BuildContext context) {
    final color = preventionColor(status);
    return Chip(
      avatar: Icon(
        status == 'eliminated'
            ? Icons.archive_outlined
            : preventionIcon(status),
        size: 17,
        color: color,
      ),
      label: Text(
        point ? pointStates[status] ?? 'Sin evaluar' : preventionLabel(status),
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      backgroundColor: color.withValues(alpha: .08),
      side: BorderSide(color: color.withValues(alpha: .25)),
    );
  }
}

String percentLabel(dynamic value) => value == null ? 'Sin datos' : '$value %';

String preventionRecommendation(String code, String? custom) {
  if (custom != null && custom.trim().isNotEmpty) return custom;
  return switch (code) {
    'tank' || 'drum' =>
      'Comprueba que la tapa cierre bien y que el depósito esté limpio.',
    'bucket' =>
      'Si no se utiliza, vacía el recipiente, límpialo y déjalo boca abajo.',
    'pot' =>
      'Revisa el plato y el suelo cercano; evita que quede agua estancada.',
    _ => 'Revisa si puede acumular agua; mantén limpio, cubre o retira lo que no se use.',
  };
}
