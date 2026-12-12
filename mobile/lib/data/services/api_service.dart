import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../../domain/models/record.dart';

class ApiProblem implements Exception {
  const ApiProblem(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

class ApiService {
  ApiService(this.baseUrl, this.token, {http.Client? client})
    : _client = client ?? http.Client();

  final String baseUrl;
  final String? Function() token;
  final http.Client _client;

  Uri _uri(String path, Map<String, String>? query) {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$base/api$path').replace(queryParameters: query);
  }

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    if (token() case final value?) 'Authorization': 'Bearer $value',
  };

  Future<http.Response> _send(http.BaseRequest request) async {
    try {
      request.headers.addAll(_headers);
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 18));
      if (response.statusCode >= 400) {
        String message = 'Permintaan gagal. Silakan coba lagi.';
        try {
          final payload = jsonDecode(response.body) as Json;
          message =
              (payload['error'] as Json?)?['message'] as String? ?? message;
        } on FormatException {
          // A reverse proxy can return HTML when the API is unavailable.
        } on TypeError {
          // Use the general message for malformed server error responses.
        }
        throw ApiProblem(message, response.statusCode);
      }
      return response;
    } on ApiProblem {
      rethrow;
    } on Exception {
      throw const ApiProblem('Tidak dapat terhubung ke server SiKos.');
    }
  }

  Future<Object?> request(
    String method,
    String path, {
    Json? body,
    Map<String, String>? query,
    Map<String, String>? headers,
  }) async {
    final request = http.Request(method, _uri(path, query));
    if (headers != null) request.headers.addAll(headers);
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _send(request);
    return response.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<RecordData> object(String path) async =>
      RecordData(await request('GET', path) as Json);

  Future<List<RecordData>> list(
    String path, {
    Map<String, String>? query,
  }) async => recordsFrom(await request('GET', path, query: query));

  Future<Uint8List> bytes(String path) async =>
      (await _send(http.Request('GET', _uri(path, null)))).bodyBytes;

  Future<void> upload(
    String method,
    String path,
    Map<String, String> fields,
    XFile? file, {
    List<XFile> additionalFiles = const [],
  }) async {
    final request = http.MultipartRequest(method, _uri(path, null))
      ..fields.addAll(fields);
    for (final attachment in [?file, ...additionalFiles]) {
      if (await attachment.length() > 5 * 1024 * 1024) {
        throw const ApiProblem('Ukuran foto melebihi 5 MB.');
      }
      request.files.add(
        http.MultipartFile.fromBytes(
          'photo',
          await attachment.readAsBytes(),
          filename: attachment.name,
        ),
      );
    }
    await _send(request);
  }

  void close() => _client.close();
}
