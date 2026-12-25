import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/components.dart';

class AccessPage extends StatefulWidget {
  const AccessPage({super.key, required this.session});
  final SessionController session;
  @override
  State<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends State<AccessPage> {
  final email = TextEditingController(), password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false, hidden = true;
  String? error;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.login(email.text, password.text);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> register() async {
    final done = await editDialog(
      context,
      'Crear cuenta de ciudadano',
      const [
        FieldSpec('name', 'Nombre completo', minLength: 2, maxLength: 120),
        FieldSpec('email', 'Correo electrónico', type: 'email', maxLength: 254),
        FieldSpec(
          'phone',
          'Teléfono (opcional)',
          required: false,
          maxLength: 30,
        ),
        FieldSpec(
          'password',
          'Contraseña (10 caracteres mínimo)',
          type: 'secret',
          minLength: 10,
          maxLength: 128,
        ),
        FieldSpec(
          'consent',
          'He leído: mis datos se utilizan para gestionar mi cuenta y participación en prevención. No proporcionar datos clínicos en este formulario.',
          type: 'bool',
        ),
      ],
      (values) async {
        if (values.remove('consent') != true) {
          throw const ApiFailure(
            'Debes aceptar el aviso para crear la cuenta.',
          );
        }
        await widget.session.api.request(
          'POST',
          '/auth/register',
          body: values,
        );
        email.text = values['email'] as String;
      },
      saveLabel: 'Crear cuenta',
    );
    if (done == true && mounted) {
      notifyUser(context, 'Cuenta creada. Inicia sesión con tus credenciales.');
    }
  }

  Widget brand() => Container(
    color: const Color(0xff103F36),
    padding: const EdgeInsets.all(48),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const BrandMark(size: 64, light: true),
        const SizedBox(height: 24),
        Text(
          widget.session.institution['name'] as String,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 40,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'La prevención empieza en nuestra comunidad.',
          style: TextStyle(
            color: Color(0xffDDF6ED),
            fontSize: 24,
            height: 1.25,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 28),
        const Row(
          children: [
            Icon(Icons.location_on_outlined, color: Colors.white),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Gestión territorial y participación ciudadana',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ],
    ),
  );
  Widget loginForm() => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 450),
    child: Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (widget.session.institution['has_logo'] == true)
                SizedBox(
                  width: 44,
                  height: 44,
                  child: Image.network(
                    '${widget.session.api.logoUrl}?v=${widget.session.institutionRevision}',
                    errorBuilder: (_, _, _) => const BrandMark(),
                  ),
                )
              else
                const BrandMark(),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  widget.session.institution['name'] as String,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
          Text('Bienvenido', style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 8),
          Text(
            kIsWeb
                ? 'Accede al portal de administración.'
                : 'Accede a tu cuenta de Dengue360.',
          ),
          const SizedBox(height: 26),
          if (widget.session.startupError != null) ...[
            ErrorBox(
              widget.session.startupError!,
              retry: widget.session.restore,
            ),
            const SizedBox(height: 14),
          ],
          TextFormField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(
              labelText: 'Correo electrónico',
              prefixIcon: Icon(Icons.mail_outline),
            ),
            validator: (v) => v == null || !v.contains('@')
                ? 'Ingresa un correo válido.'
                : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: password,
            obscureText: hidden,
            autofillHints: const [AutofillHints.password],
            onFieldSubmitted: (_) {
              if (!busy) login();
            },
            decoration: InputDecoration(
              labelText: 'Contraseña',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: hidden ? 'Mostrar contraseña' : 'Ocultar contraseña',
                icon: Icon(
                  hidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() => hidden = !hidden),
              ),
            ),
            validator: (v) =>
                v == null || v.isEmpty ? 'Ingresa tu contraseña.' : null,
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 22),
          FilledButton(
            onPressed: busy ? null : login,
            child: busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Iniciar sesión'),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Recuperar acceso'),
                      content: Text(
                        'Solicita una contraseña temporal al administrador de tu institución.\n\n${(widget.session.institution['contact'] as String? ?? '').isEmpty ? 'Contacta al responsable del sistema.' : widget.session.institution['contact']}',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Entendido'),
                        ),
                      ],
                    ),
                  ),
            child: const Text('¿Olvidaste tu contraseña?'),
          ),
          if (!kIsWeb)
            OutlinedButton(
              onPressed: busy ? null : register,
              child: const Text('Crear cuenta de ciudadano'),
            ),
          const SizedBox(height: 12),
          Text(
            widget.session.institution['locality'] as String,
            style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 850;
        final body = Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: loginForm(),
          ),
        );
        return SafeArea(
          child: wide
              ? Row(
                  children: [
                    Expanded(child: brand()),
                    Expanded(child: body),
                  ],
                )
              : body,
        );
      },
    ),
  );
}

Future<void> changePassword(
  BuildContext context,
  SessionController session,
) async {
  final completed = await editDialog(
    context,
    'Cambiar contraseña',
    const [
      FieldSpec(
        'current_password',
        'Contraseña actual',
        type: 'secret',
        maxLength: 128,
      ),
      FieldSpec(
        'new_password',
        'Nueva contraseña',
        type: 'secret',
        minLength: 10,
        maxLength: 128,
      ),
      FieldSpec(
        'confirmation',
        'Confirmar nueva contraseña',
        type: 'secret',
        minLength: 10,
        maxLength: 128,
      ),
    ],
    (values) async {
      if (values.remove('confirmation') != values['new_password']) {
        throw const ApiFailure('Las contraseñas nuevas no coinciden.');
      }
      await session.api.request('POST', '/auth/password', body: values);
    },
  );
  if (completed == true) await session.refreshUser();
}

class PasswordGate extends StatelessWidget {
  const PasswordGate({super.key, required this.session});
  final SessionController session;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 450),
          child: Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const BrandMark(size: 56),
                const SizedBox(height: 18),
                Text(
                  'Protege tu cuenta',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Tu contraseña es temporal. Cámbiala antes de acceder al sistema.',
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => changePassword(context, session),
                  child: const Text('Cambiar contraseña'),
                ),
                TextButton(
                  onPressed: () async {
                    try {
                      await session.logout();
                    } catch (e) {
                      if (context.mounted) notifyUser(context, errorMessage(e));
                    }
                  },
                  child: const Text('Cerrar sesión'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
