import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/api.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'features/access.dart';
import 'features/shell.dart';

void main() => runApp(DengueApp(session: SessionController(ApiClient())));

class DengueApp extends StatefulWidget {
  const DengueApp({super.key, required this.session});
  final SessionController session;
  @override
  State<DengueApp> createState() => _DengueAppState();
}

class _DengueAppState extends State<DengueApp> {
  @override
  void initState() {
    super.initState();
    widget.session.restore();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Dengue360',
    locale: const Locale('es', 'PE'),
    supportedLocales: const [Locale('es', 'PE'), Locale('es')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: dengueTheme(),
    home: ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final session = widget.session;
        if (session.loading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (session.user == null) return AccessPage(session: session);
        if (session.user!['must_change_password'] == true) {
          return PasswordGate(session: session);
        }
        return Workspace(session: session, key: ValueKey(session.user!['id']));
      },
    ),
  );
}
