import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'data/models/notification_push_target.dart';
import 'data/repositories/billing_repository.dart';
import 'data/repositories/booking_repository.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/catalog_repository.dart';
import 'data/repositories/complaint_repository.dart';
import 'data/repositories/notification_repository.dart';
import 'data/repositories/review_repository.dart';
import 'data/services/firebase_messaging_service.dart';
import 'data/services/property_links.dart';
import 'firebase_options.dart';
import 'ui/auth/widgets/login_page.dart';
import 'ui/billing/widgets/billing_pages.dart';
import 'ui/catalog/widgets/catalog_pages.dart';
import 'ui/complaints/widgets/complaint_pages.dart';
import 'ui/core/theme.dart';
import 'ui/home/widgets/sikos_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID');
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  runApp(SiKosApp(push: FirebaseMessagingService()));
}

class SiKosApp extends StatefulWidget {
  const SiKosApp({
    super.key,
    this.push,
    this.baseUrl = const String.fromEnvironment(
      'API_URL',
      defaultValue: 'http://10.0.2.2:3000',
    ),
  });
  final FirebaseMessagingService? push;
  final String baseUrl;
  @override
  State<SiKosApp> createState() => _SiKosAppState();
}

class _SiKosAppState extends State<SiKosApp> {
  late final auth = AuthRepository(widget.baseUrl);
  final _navigator = GlobalKey<NavigatorState>();
  int? _pendingPropertyId;
  NotificationPushTarget? _pendingPush;
  bool _openingPush = false;
  StreamSubscription<NotificationPushTarget>? _pushOpenedSubscription;
  StreamSubscription<String>? _fcmRegisteredSubscription;
  StreamSubscription<String>? _fcmUnregisteredSubscription;

  @override
  void initState() {
    super.initState();
    auth.addListener(_scheduleProperty);
    auth.addListener(_schedulePendingPush);
    auth.addListener(_syncFcmRegistration);
    if (widget.push case final push?) {
      _pushOpenedSubscription = push.openedMessages.listen(
        _queuePush,
        onError: _reportPushError,
      );
      _fcmRegisteredSubscription = push.registrations.listen(
        _syncFcmRegistrationId,
        onError: _reportPushError,
      );
      _fcmUnregisteredSubscription = push.unregistrations.listen(
        _syncFcmUnregistrationId,
        onError: _reportPushError,
      );
      unawaited(_requestPushPermission(push));
      unawaited(push.start().catchError(_reportPushError));
    }
    PropertyLinks.listen(_readPropertyLink);
    _readPropertyLink();
  }

  Future<void> _requestPushPermission(FirebaseMessagingService push) async {
    try {
      await push.requestPermission();
    } on Object catch (error, stackTrace) {
      _reportPushError(error, stackTrace);
    }
  }

  void _queuePush(NotificationPushTarget target) {
    _pendingPush = target;
    _schedulePendingPush();
  }

  void _syncFcmRegistration() {
    final push = widget.push;
    if (auth.user == null || push == null) return;
    unawaited(_ensureFcmRegistration(push));
  }

  Future<void> _ensureFcmRegistration(FirebaseMessagingService push) async {
    try {
      final registrationId = await push.ensureRegistrationToken();
      if (registrationId != null) {
        await _registerFcmWithBackend(registrationId);
      }
    } on Object catch (error, stackTrace) {
      _reportPushError(error, stackTrace);
    }
  }

  void _syncFcmRegistrationId(String registrationId) {
    if (auth.user == null) return;
    unawaited(_registerFcmWithBackend(registrationId));
  }

  void _syncFcmUnregistrationId(String registrationId) {
    if (auth.user == null) return;
    unawaited(_unregisterFcmWithBackend(registrationId));
  }

  Future<void> _registerFcmWithBackend(String registrationId) async {
    try {
      await auth.service.request(
        'PUT',
        '/devices/fcm-token',
        body: {'registrationId': registrationId},
      );
    } on Object catch (error, stackTrace) {
      _reportPushError(error, stackTrace);
    }
  }

  Future<void> _unregisterFcmWithBackend(String registrationId) async {
    try {
      await auth.service.request(
        'DELETE',
        '/devices/fcm-token',
        body: {'registrationId': registrationId},
      );
    } on Object catch (error, stackTrace) {
      _reportPushError(error, stackTrace);
    }
  }

  void _schedulePendingPush() {
    if (_pendingPush == null || auth.user == null || _openingPush) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _pendingPush;
      if (!mounted || target == null || auth.user == null || _openingPush) {
        return;
      }
      _pendingPush = null;
      _openingPush = true;
      unawaited(
        _openPush(target).catchError(_reportPushError).whenComplete(() {
          _openingPush = false;
          if (mounted) _schedulePendingPush();
        }),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _openPush(NotificationPushTarget target) async {
    final user = auth.user;
    final navigator = _navigator.currentState;
    if (user == null || navigator == null) return;

    final notifications = NotificationRepository(auth.service);
    var entityId = target.entityId;
    if (target.notificationId case final notificationId?) {
      final entry = await notifications.get(notificationId);
      if (entry.text('module') != target.module.name) {
        throw StateError('Modul pada notifikasi FCM tidak cocok.');
      }
      final inboxEntityId = entry.number('entity_id');
      if (inboxEntityId < 1 ||
          (entityId != null && entityId != inboxEntityId)) {
        throw StateError('ID tujuan pada notifikasi FCM tidak cocok.');
      }
      entityId = inboxEntityId;
    }
    if (entityId == null) {
      throw const FormatException('ID tujuan tidak tersedia pada notifikasi.');
    }
    if (!mounted || !identical(auth.user, user)) return;

    // Notifikasi dari Console dapat membawa ID tagihan tanpa entri inbox.
    final page = switch (target.module) {
      PushModule.billing => BillingDetailPage(
        repository: BillingRepository(auth.service),
        id: entityId,
        tenantName: user.text('name'),
      ),
      PushModule.complaints => ComplaintDetailPage(
        repository: ComplaintRepository(auth.service),
        bookings: BookingRepository(auth.service),
        id: entityId,
      ),
    };
    navigator.push(MaterialPageRoute<void>(builder: (_) => page));
    if (target.notificationId case final notificationId?) {
      await notifications.read(notificationId);
    }
  }

  void _reportPushError(Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'sikos notifications',
        context: ErrorDescription('while opening a push notification'),
      ),
    );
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
    auth.removeListener(_schedulePendingPush);
    auth.removeListener(_syncFcmRegistration);
    unawaited(_pushOpenedSubscription?.cancel());
    unawaited(_fcmRegisteredSubscription?.cancel());
    unawaited(_fcmUnregisteredSubscription?.cancel());
    if (widget.push case final push?) unawaited(push.dispose());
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
          : SiKosShell(auth, key: ValueKey(auth.user!.id), push: widget.push),
    ),
  );
}
