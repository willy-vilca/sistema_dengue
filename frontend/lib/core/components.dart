import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

export 'pagination.dart';

void notifyUser(BuildContext context, String message) {
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

String errorMessage(Object error) =>
    error is ApiFailure ? error.message : 'No se pudo completar la operación.';

class PageHeading extends StatelessWidget {
  const PageHeading(this.title, this.description, {super.key, this.action});
  final String title;
  final String description;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 12,
      spacing: 16,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 5),
            Text(description),
          ],
        ),
        ?action,
      ],
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: padding, child: child),
  );
}

/// A record row that keeps its text and actions usable even on narrow phones.
class RecordTile extends StatelessWidget {
  const RecordTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actions,
  });
  final IconData icon;
  final String title, subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final information = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(child: Icon(icon)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                Text(subtitle),
              ],
            ),
          ),
        ],
      );
      final controls = Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: actions,
      );
      return constraints.maxWidth >= 520
          ? Row(
              children: [
                Expanded(child: information),
                controls,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [information, const SizedBox(height: 8), controls],
            );
    },
  );
}

class StatusChip extends StatelessWidget {
  const StatusChip(
    this.active, {
    super.key,
    this.onText = 'Activo',
    this.offText = 'Inactivo',
  });
  final bool active;
  final String onText;
  final String offText;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
    decoration: BoxDecoration(
      color: active ? mint : const Color(0xffEDF0EF),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      active ? onText : offText,
      style: TextStyle(
        fontSize: 12,
        color: active ? teal : Colors.grey.shade800,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class ErrorBox extends StatelessWidget {
  const ErrorBox(this.message, {super.key, this.retry});
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.info_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(message)),
          ],
        ),
        if (retry != null)
          TextButton(onPressed: retry, child: const Text('Reintentar')),
      ],
    ),
  );
}

class EmptyBox extends StatelessWidget {
  const EmptyBox(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => Panel(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Center(
        child: Column(
          children: [
            const Icon(Icons.inbox_outlined, color: teal, size: 40),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}

class FieldSpec {
  const FieldSpec(
    this.keyName,
    this.label, {
    this.initial,
    this.options,
    this.type = 'text',
    this.required = true,
    this.minLength = 1,
    this.maxLength = 140,
  });
  final String keyName, label, type;
  final dynamic initial;
  final Map<String, String>? options;
  final bool required;
  final int minLength, maxLength;
}

Future<bool?> editDialog(
  BuildContext context,
  String title,
  List<FieldSpec> fields,
  Future<void> Function(Json) onSave, {
  String saveLabel = 'Guardar',
}) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _Editor(
    title: title,
    fields: fields,
    onSave: onSave,
    saveLabel: saveLabel,
  ),
);

class _Editor extends StatefulWidget {
  const _Editor({
    required this.title,
    required this.fields,
    required this.onSave,
    required this.saveLabel,
  });
  final String title, saveLabel;
  final List<FieldSpec> fields;
  final Future<void> Function(Json) onSave;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final form = GlobalKey<FormState>();
  final values = <String, dynamic>{};
  final controllers = <String, TextEditingController>{};
  bool saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      if (f.options != null || f.type == 'bool') {
        values[f.keyName] =
            f.initial ?? (f.type == 'bool' ? false : f.options!.keys.first);
      } else {
        controllers[f.keyName] = TextEditingController(
          text: f.initial?.toString() ?? '',
        );
      }
    }
  }

  @override
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (!(form.currentState?.validate() ?? false)) return;
    setState(() {
      saving = true;
      error = null;
    });
    final payload = <String, dynamic>{...values};
    for (final f in widget.fields.where(
      (f) => controllers.containsKey(f.keyName),
    )) {
      final raw = controllers[f.keyName]!.text;
      final value = f.type == 'secret' ? raw : raw.trim();
      payload[f.keyName] = switch (f.type) {
        'int' => int.parse(value),
        'double' => double.parse(value),
        _ => value,
      };
    }
    try {
      await widget.onSave(payload);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = errorMessage(e);
        });
      }
    }
  }

  Widget field(FieldSpec f) {
    if (f.type == 'bool') {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(f.label),
        value: values[f.keyName] as bool,
        onChanged: saving ? null : (v) => setState(() => values[f.keyName] = v),
      );
    }
    if (f.options != null) {
      return DropdownButtonFormField<String>(
        initialValue: values[f.keyName] as String?,
        isExpanded: true,
        decoration: InputDecoration(labelText: f.label),
        items: f.options!.entries
            .map(
              (e) => DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
            )
            .toList(),
        onChanged: saving ? null : (v) => setState(() => values[f.keyName] = v),
      );
    }
    return TextFormField(
      controller: controllers[f.keyName],
      enabled: !saving,
      obscureText: f.type == 'secret',
      keyboardType: f.type == 'int' || f.type == 'double'
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : f.type == 'email'
          ? TextInputType.emailAddress
          : null,
      maxLines: f.type == 'multiline' ? 3 : 1,
      decoration: InputDecoration(labelText: f.label),
      validator: (raw) {
        final v = f.type == 'secret' ? (raw ?? '') : (raw ?? '').trim();
        if (f.required && v.length < f.minLength) {
          return 'Completa este campo (mínimo ${f.minLength}).';
        }
        if (v.length > f.maxLength) return 'Máximo ${f.maxLength} caracteres.';
        if (f.type == 'email' && !v.contains('@')) {
          return 'Ingresa un correo válido.';
        }
        if (f.type == 'int' && int.tryParse(v) == null) {
          return 'Ingresa un número entero.';
        }
        if (f.type == 'double' && (double.tryParse(v)?.isFinite != true)) {
          return 'Ingresa un número válido.';
        }
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final f in widget.fields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: field(f),
                  ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: saving ? null : submit,
          child: saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(widget.saveLabel),
        ),
      ],
    ),
  );
}

class AsyncPanel<T> extends StatelessWidget {
  const AsyncPanel({
    super.key,
    required this.future,
    required this.builder,
    required this.retry,
  });
  final Future<T> future;
  final Widget Function(T data) builder;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (snapshot.hasError) {
        return ErrorBox(errorMessage(snapshot.error!), retry: retry);
      }
      return builder(snapshot.data as T);
    },
  );
}
