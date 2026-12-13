import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/complaint_push_target.dart';
import 'device_service.dart';

class FirebaseMessagingService {
  FirebaseMessagingService({
    FirebaseMessaging? messaging,
    DeviceService? device,
  }) : _messaging = messaging ?? FirebaseMessaging.instance,
       _device = device ?? DeviceService();

  final FirebaseMessaging _messaging;
  final DeviceService _device;
  final _openedMessages = StreamController<ComplaintPushTarget>.broadcast();
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<String>? _registeredSubscription;
  StreamSubscription<String>? _unregisteredSubscription;
  String? _currentInstallationId;
  bool _started = false;

  Stream<ComplaintPushTarget> get openedMessages => _openedMessages.stream;
  Stream<String> get registrations => _messaging.onRegistered;
  Stream<String> get unregistrations => _messaging.onUnregistered;
  String? get currentInstallationId => _currentInstallationId;

  Future<NotificationSettings> requestPermission() =>
      _messaging.requestPermission(alert: true, badge: true, sound: true);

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
    _registeredSubscription = _messaging.onRegistered.listen(
      (installationId) => _currentInstallationId = installationId,
      onError: _reportStreamError,
    );
    _unregisteredSubscription = _messaging.onUnregistered.listen((
      installationId,
    ) {
      if (_currentInstallationId == installationId) {
        _currentInstallationId = null;
      }
    }, onError: _reportStreamError);
    try {
      await _messaging.register();
    } on FirebaseException catch (error, stackTrace) {
      _reportStreamError(error, stackTrace);
    } on PlatformException catch (error, stackTrace) {
      _reportStreamError(error, stackTrace);
    }
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) _emitOpenedMessage(initialMessage);
  }

  Future<void> dispose() async {
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    await _registeredSubscription?.cancel();
    await _unregisteredSubscription?.cancel();
    await _openedMessages.close();
  }

  Future<void> _showForeground(RemoteMessage message) async {
    if (message.data['module'] != 'complaints') return;
    final target = ComplaintPushTarget.fromData(message.data);
    final notificationId = target?.notificationId;
    if (notificationId == null) {
      _reportInvalidMessage(message);
      return;
    }
    await _device.showNotification(
      notificationId,
      message.notification?.title ?? 'Pembaruan komplain',
      message.notification?.body ?? 'Ada pembaruan pada komplain Anda.',
    );
  }

  void _emitOpenedMessage(RemoteMessage message) {
    if (message.data['module'] != 'complaints') return;
    final target = ComplaintPushTarget.fromData(message.data);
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
          'Payload FCM komplain tidak memiliki module atau ID yang valid.',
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
