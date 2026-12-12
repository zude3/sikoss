import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'data/repositories/auth_repository.dart';
import 'ui/auth/widgets/login_page.dart';
import 'ui/core/theme.dart';
import 'ui/home/widgets/sikos_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID');
  runApp(const SiKosApp());
}

class SiKosApp extends StatefulWidget {
  const SiKosApp({
    super.key,
    this.baseUrl = const String.fromEnvironment(
      'API_URL',
      defaultValue: 'http://10.0.2.2:3000',
    ),
  });
  final String baseUrl;
  @override
  State<SiKosApp> createState() => _SiKosAppState();
}

class _SiKosAppState extends State<SiKosApp> {
  late final auth = AuthRepository(widget.baseUrl);
  @override
  void dispose() {
    auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SiKos',
    theme: sikosTheme(),
    debugShowCheckedModeBanner: false,
    home: ListenableBuilder(
      listenable: auth,
      builder: (context, _) => auth.user == null
          ? LoginPage(auth)
          : SiKosShell(auth, key: ValueKey(auth.user!.id)),
    ),
  );
}
