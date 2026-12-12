import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'data/repositories/auth_repository.dart';
import 'data/repositories/booking_repository.dart';
import 'data/repositories/catalog_repository.dart';
import 'data/repositories/review_repository.dart';
import 'data/services/property_links.dart';
import 'ui/auth/widgets/login_page.dart';
import 'ui/catalog/widgets/catalog_pages.dart';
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
  final _navigator = GlobalKey<NavigatorState>();
  int? _pendingPropertyId;

  @override
  void initState() {
    super.initState();
    auth.addListener(_scheduleProperty);
    PropertyLinks.listen(_readPropertyLink);
    _readPropertyLink();
  }

  Future<void> _readPropertyLink() async {
    try {
      final id = PropertyLinks.propertyId(await PropertyLinks.take());
      if (!mounted || id == null) return;
      _pendingPropertyId = id;
      _scheduleProperty();
    } on MissingPluginException {
      // The public listing URL is handled by the browser on other platforms.
    } on PlatformException {
      // The app can still be opened from its launcher.
    }
  }

  void _scheduleProperty() {
    if (_pendingPropertyId == null || auth.user == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || auth.user == null) return;
      final id = _pendingPropertyId;
      final navigator = _navigator.currentState;
      if (id == null || navigator == null) return;
      _pendingPropertyId = null;
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => PropertyPage(
            repository: CatalogRepository(auth.service),
            bookings: BookingRepository(auth.service),
            reviews: ReviewRepository(auth.service),
            id: id,
          ),
        ),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    PropertyLinks.listen(null);
    auth.removeListener(_scheduleProperty);
    auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navigator,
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
