import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/push_target.dart';
import '../models/review_push_target.dart';
import 'device_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

class FirebaseMessagingService {
  FirebaseMessagingService({
    FirebaseMessaging? messaging,
    DeviceService? device,
  }) : _messaging = messaging ?? FirebaseMessaging.instance,
       _device = device ?? DeviceService();

  final FirebaseMessaging _messaging;
  final DeviceService _device;
  final _openedMessages = StreamController<PushTarget>.broadcast();
  final _openedReviews = StreamController<ReviewPushTarget>.broadcast();
  final _catalogBanners =
      StreamController<({PushTarget target, String title})>.broadcast();
  final _registrationMessages = StreamController<String>.broadcast();
  final _unregistrationMessages = StreamController<String>.broadcast();
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<String>? _unregisteredSubscription;
  String? _currentRegistrationToken;
  bool _started = false;

  Stream<PushTarget> get openedMessages => _openedMessages.stream;
  Stream<ReviewPushTarget> get reviewOpenedMessages => _openedReviews.stream;
  Stream<({PushTarget target, String title})> get catalogBanners =>
      _catalogBanners.stream;
  Stream<String> get registrations => _registrationMessages.stream;
  Stream<String> get unregistrations => _unregistrationMessages.stream;
  String? get currentRegistrationToken => _currentRegistrationToken;

  Future<NotificationSettings> requestPermission() =>
      _messaging.requestPermission(alert: true, badge: true, sound: true);

  Future<String?> ensureRegistrationToken() async {
    try {
      // ignore: deprecated_member_use
      final token = await _messaging.getToken();
      if (token == null) return null;
      _currentRegistrationToken = token;
      _registrationMessages.add(token);
      return token;
    } on FirebaseException catch (error, stackTrace) {
      _reportStreamError(error, stackTrace);
      rethrow;
    } on PlatformException catch (error, stackTrace) {
      _reportStreamError(error, stackTrace);
      rethrow;
    }
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _foregroundSubscription = FirebaseMessaging.onMessage.listen(
      (message) => unawaited(_showForeground(message)),
      onError: _reportStreamError,
    );
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      _emitOpenedMessage,
      onError: _reportStreamError,
    );
    // Compatibility: Firebase Messaging 17 exposes the FCM registration
    // token through getToken/onTokenRefresh for Firebase Admin targeting.
    // ignore: deprecated_member_use
    _tokenRefreshSubscription = _messaging.onTokenRefresh.listen((token) {
      _currentRegistrationToken = token;
      _registrationMessages.add(token);
    }, onError: _reportStreamError);
    _unregisteredSubscription = _messaging.onUnregistered.listen((
      installationId,
    ) {
      final token = _currentRegistrationToken;
      if (token != null) _unregistrationMessages.add(token);
      _currentRegistrationToken = null;
    }, onError: _reportStreamError);
    // Proses ketukan yang membuka aplikasi sebelum menunggu registrasi perangkat.
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) _emitOpenedMessage(initialMessage);
    try {
      await ensureRegistrationToken();
    } on FirebaseException {
      // Reported by ensureRegistrationToken.
    } on PlatformException {
      // Reported by ensureRegistrationToken.
    }
  }

  Future<void> dispose() async {
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    await _tokenRefreshSubscription?.cancel();
    await _unregisteredSubscription?.cancel();
    await _openedMessages.close();
    await _openedReviews.close();
    await _catalogBanners.close();
    await _registrationMessages.close();
    await _unregistrationMessages.close();
  }

  Future<void> _showForeground(RemoteMessage message) async {
    final target = PushTarget.fromData(message.data);
    final review = ReviewPushTarget.fromData(message.data);
    if (message.data['module'] == 'reviews' && review == null) {
      _reportInvalidMessage(message);
      return;
    }
    final title = message.notification?.title;
    if (PushTarget.moduleFromData(message.data) == PushModule.catalog) {
      if (target == null) {
        _reportInvalidMessage(message);
        return;
      }
      _catalogBanners.add((
        target: target,
        title: title ?? 'Kamar favorit tersedia',
      ));
      return;
    }
    final notificationId = review?.notificationId ?? target?.notificationId;
    final body = message.notification?.body;
    if (notificationId == null && (title == null || body == null)) {
      _reportInvalidMessage(message);
      return;
    }
    final displayId =
        notificationId ??
        (message.messageId?.hashCode.abs() ??
            DateTime.now().millisecondsSinceEpoch & 0x7fffffff);
    await _device.showNotification(
      displayId,
      title ?? 'Pembaruan SiKos',
      body ?? 'Ada pembaruan pada akun Anda.',
      data: review != null ? message.data : null,
      billId: notificationId == null && target?.module == PushModule.billing
          ? target?.entityId
          : null,
    );
  }

  void _emitOpenedMessage(RemoteMessage message) {
    if (message.data['module'] == 'reviews') {
      final target = ReviewPushTarget.fromData(message.data);
      if (target == null) {
        _reportInvalidMessage(message);
        return;
      }
      _openedReviews.add(target);
      return;
    }
    if (PushTarget.moduleFromData(message.data) == null) return;
    final target = PushTarget.fromData(message.data);
    if (target == null) {
      _reportInvalidMessage(message);
      return;
    }
    _openedMessages.add(target);
  }

  void _reportInvalidMessage(RemoteMessage message) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: const FormatException(
          'Payload FCM tidak memiliki modul atau ID yang valid.',
        ),
        library: 'sikos notifications',
        context: ErrorDescription(
          'while processing an FCM message (${message.messageId ?? 'no-id'})',
        ),
      ),
    );
  }

  void _reportStreamError(Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'sikos notifications',
        context: ErrorDescription('while receiving an FCM message'),
      ),
    );
  }
}
