import 'package:flutter/services.dart';

class PropertyLinks {
  static const origin = String.fromEnvironment('SIKOS_LINK_ORIGIN');
  static const _channel = MethodChannel('id.sikos.sikos/links');
  static final Uri? _origin = _parseOrigin();

  static Uri? _parseOrigin() {
    final uri = Uri.tryParse(origin);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return null;
    }
    return uri;
  }

  static Uri? listing(int id) => _origin?.replace(path: '/iklan/kos/$id');

  static int? propertyId(String? link) {
    final expected = _origin;
    final uri = link == null ? null : Uri.tryParse(link);
    if (expected == null ||
        uri == null ||
        uri.scheme != expected.scheme ||
        uri.host != expected.host ||
        uri.port != expected.port ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final match = RegExp(r'^/iklan/kos/([1-9][0-9]{0,9})$')
        .firstMatch(uri.path);
    final id = match == null ? null : int.tryParse(match[1]!);
    return id != null && id <= 4294967295 ? id : null;
  }

  static Future<String?> take() => _channel.invokeMethod<String>('takeLink');

  static void listen(Future<void> Function()? onLink) {
    _channel.setMethodCallHandler(
      onLink == null
          ? null
          : (call) async {
              if (call.method == 'propertyLinkReceived') await onLink();
            },
    );
  }
}
