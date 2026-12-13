import 'dart:convert';

import 'package:flutter/services.dart';

class DeviceService {
  static const _channel = MethodChannel('id.sikos.sikos/device');
  static final _shownNotificationIds = <int>{};

  Future<void> addCalendar({
    required String title,
    required String location,
    required String startDate,
  }) => _channel.invokeMethod<void>('calendar', {
    'title': title,
    'location': location,
    'start': DateTime.parse(startDate)
        .toUtc()
        .add(DateTime.parse(startDate).timeZoneOffset)
        .millisecondsSinceEpoch,
  });

  Future<void> shareText({required String title, required String text}) =>
      _channel.invokeMethod<void>('shareText', {'title': title, 'text': text});

  Future<void> enableNotifications() =>
      _channel.invokeMethod<void>('enableNotifications');

  Future<bool> exportBookingPdf({
    required bool share,
    required String code,
    required String property,
    required String room,
    required String startsOn,
    required String lastDay,
  }) async =>
      await _channel.invokeMethod<bool>('exportBookingPdf', {
        'share': share,
        'code': code,
        'property': property,
        'room': room,
        'startsOn': startsOn,
        'lastDay': lastDay,
      }) ??
      false;

  Future<int?> takeNotification() =>
      _channel.invokeMethod<int>('takeNotification');

  Future<Map<String, dynamic>?> takeNotificationData() async {
    String? raw;
    try {
      raw = await _channel.invokeMethod<String>('takeNotificationData');
    } on MissingPluginException {
      return null;
    }
    if (raw == null) return null;
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Tujuan notifikasi tidak valid.');
    }
    return data;
  }

  Future<int?> takeBillingNotification() =>
      _channel.invokeMethod<int>('takeBillingNotification');

  void onNotificationOpened(Future<void> Function()? callback) {
    _channel.setMethodCallHandler(
      callback == null
          ? null
          : (call) async {
              if (call.method == 'notificationOpened') await callback();
            },
    );
  }

  Future<void> showNotification(
    int id,
    String title,
    String body, {
    Map<String, dynamic>? data,
    int? billId,
  }) async {
    if (!_shownNotificationIds.add(id)) return;
    try {
      await _channel.invokeMethod<void>('notification', {
        'id': id,
        'title': title,
        'body': body,
        if (data != null) 'data': jsonEncode(data),
        'billId': ?billId,
      });
    } on PlatformException {
      _shownNotificationIds.remove(id);
      rethrow;
    } on MissingPluginException {
      _shownNotificationIds.remove(id);
      rethrow;
    }
  }
}
