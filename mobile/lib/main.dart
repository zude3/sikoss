import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'data/models/push_target.dart';
import 'data/models/review_push_target.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/billing_repository.dart';
import 'data/repositories/booking_repository.dart';
import 'data/repositories/catalog_repository.dart';
import 'data/repositories/complaint_repository.dart';
import 'data/repositories/notification_repository.dart';
import 'data/repositories/review_repository.dart';
import 'data/services/firebase_messaging_service.dart';
import 'data/services/property_links.dart';
import 'firebase_options.dart';
import 'ui/auth/widgets/login_page.dart';
import 'ui/billing/widgets/billing_pages.dart';
import 'ui/booking/widgets/booking_pages.dart';
import 'ui/catalog/widgets/catalog_pages.dart';
import 'ui/complaints/widgets/complaint_pages.dart';
import 'ui/core/theme.dart';
import 'ui/core/widgets.dart';
import 'ui/home/widgets/sikos_shell.dart';
import 'ui/reviews/widgets/review_reminder_page.dart';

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
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  int? _pendingPropertyId;
  ReviewPushTarget? _pendingReviewPush;
  bool _openingReviewPush = false;
  StreamSubscription<ReviewPushTarget>? _reviewPushSubscription;
  PushTarget? _pendingPush;
  bool _openingPush = false;
  StreamSubscription<PushTarget>? _pushOpenedSubscription;
  StreamSubscription<({PushTarget target, String title})>?
  _catalogBannerSubscription;
  StreamSubscription<String>? _fcmRegisteredSubscription;
  StreamSubscription<String>? _fcmUnregisteredSubscription;

  @override
  void initState() {
    super.initState();
    auth.addListener(_scheduleProperty);
    auth.addListener(_schedulePendingReviewPush);
    auth.addListener(_schedulePendingPush);
    auth.addListener(_syncFcmRegistration);
    if (widget.push case final push?) {
      _pushOpenedSubscription = push.openedMessages.listen(
        _queuePush,
        onError: _reportPushError,
      );
      _catalogBannerSubscription = push.catalogBanners.listen(
        _showCatalogBanner,
        onError: _reportPushError,
      );
      _reviewPushSubscription = push.reviewOpenedMessages.listen((target) {
        _pendingReviewPush = target;
        _schedulePendingReviewPush();
      }, onError: _reportPushError);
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

  void _queuePush(PushTarget target) {
    _pendingPush = target;
    _schedulePendingPush();
  }

  void _showCatalogBanner(({PushTarget target, String title}) message) {
    _messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text(message.title),
        action: SnackBarAction(
          label: 'Lihat',
          onPressed: () => _queuePush(message.target),
        ),
      ),
    );
  }

  void _schedulePendingReviewPush() {
    if (_pendingReviewPush == null || auth.user == null || _openingReviewPush) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || auth.user == null || _openingReviewPush) return;
      _openingReviewPush = true;
      unawaited(
        _openPendingReviewPush()
            .catchError((Object error) {
              final context = _navigator.currentContext;
              if (mounted && context != null && context.mounted) {
                showMessage(
                  context,
                  'Pengingat ulasan tidak dapat dibuka. Periksa Ulasan saya.',
                );
              }
            })
            .whenComplete(() {
              _openingReviewPush = false;
              if (mounted) _schedulePendingReviewPush();
            }),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _openPendingReviewPush() async {
    final target = _pendingReviewPush;
    final navigator = _navigator.currentState;
    final userId = auth.user?.id;
    if (target == null || navigator == null || userId == null) return;
    _pendingReviewPush = null;
    final notifications = NotificationRepository(auth.service);
    var bookingId = target.bookingId;
    if (target.notificationId case final notificationId?) {
      final entry = await notifications.get(notificationId);
      final entityId = entry.number('entity_id');
      if (entry.text('module') != 'reviews' ||
          entityId < 1 ||
          (bookingId != null && bookingId != entityId)) {
        throw const FormatException(
          'Booking pada pengingat ulasan tidak cocok.',
        );
      }
      bookingId = entityId;
    }
    if (!mounted || auth.user?.id != userId || bookingId == null) return;
    navigator.push<bool>(
      MaterialPageRoute(
        builder: (_) => ReviewReminderPage(
          repository: ReviewRepository(auth.service),
          bookings: BookingRepository(auth.service),
          bookingId: bookingId!,
        ),
      ),
    );
    if (target.notificationId case final notificationId?) {
      await notifications.read(notificationId);
    }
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
      if (!mounted || auth.user == null || _openingPush) return;
      final target = _pendingPush;
      final navigator = _navigator.currentState;
      if (target == null || navigator == null) return;
      _pendingPush = null;
      _openingPush = true;
      unawaited(
        _openPush(target, navigator).catchError(_reportPushError).whenComplete(
          () {
            _openingPush = false;
            if (mounted) _schedulePendingPush();
          },
        ),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _openPush(PushTarget target, NavigatorState navigator) async {
    final user = auth.user;
    if (user == null) return;
    final notifications = NotificationRepository(auth.service);
    var entityId = target.entityId;
    if (target.notificationId case final notificationId?) {
      final entry = await notifications.get(notificationId);
      final storedId = entry.number('entity_id');
      if (entry.text('module') != target.module.name ||
          storedId < 1 ||
          (entityId != null && entityId != storedId)) {
        throw StateError('Tujuan notifikasi Firebase tidak cocok.');
      }
      entityId = storedId;
    }
    if (!mounted || !identical(auth.user, user)) return;
    final id = entityId;
    if (id == null) {
      throw const FormatException('Tujuan notifikasi tidak tersedia.');
    }

    switch (target.module) {
      case PushModule.catalog:
        _openProperty(navigator, id);
      case PushModule.booking:
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => BookingDetailPage(
              repository: BookingRepository(auth.service),
              id: id,
            ),
          ),
        );
      case PushModule.complaints:
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => ComplaintDetailPage(
              repository: ComplaintRepository(auth.service),
              bookings: BookingRepository(auth.service),
              id: id,
            ),
          ),
        );
      case PushModule.billing:
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => BillingDetailPage(
              repository: BillingRepository(auth.service),
              id: id,
              tenantName: user.text('name'),
            ),
          ),
        );
    }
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
        context: ErrorDescription('while handling a push notification'),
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
      _openProperty(navigator, id);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _openProperty(NavigatorState navigator, int id) {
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
  }

  @override
  void dispose() {
    PropertyLinks.listen(null);
    auth.removeListener(_scheduleProperty);
    auth.removeListener(_schedulePendingReviewPush);
    unawaited(_reviewPushSubscription?.cancel());
    auth.removeListener(_schedulePendingPush);
    auth.removeListener(_syncFcmRegistration);
    unawaited(_pushOpenedSubscription?.cancel());
    unawaited(_catalogBannerSubscription?.cancel());
    unawaited(_fcmRegisteredSubscription?.cancel());
    unawaited(_fcmUnregisteredSubscription?.cancel());
    if (widget.push case final push?) unawaited(push.dispose());
    auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navigator,
    scaffoldMessengerKey: _messenger,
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
