import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sikos/main.dart';

void main() {
  testWidgets('sign-in loads the home catalog and supports sign-out', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requests = <String>[];

    await http.runWithClient(
      () async {
        await tester.pumpWidget(const SiKosApp());
        await tester.pumpAndSettle();
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'penyewa@example.test');
        await tester.enterText(fields.at(1), 'demo-password');
        await tester.tap(find.text('Masuk Sekarang'));
        await tester.pumpAndSettle();

        expect(find.text('Halo, Raka!'), findsOneWidget);
        expect(find.text('Kos Dahlia'), findsOneWidget);
        expect(find.text('2 kamar tersedia'), findsOneWidget);
        await tester.tap(find.byTooltip('Akun penyewa'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Keluar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Keluar'));
        await tester.pumpAndSettle();

        expect(find.text('Masuk Sekarang'), findsOneWidget);
        expect(requests, [
          'POST /api/auth/login',
          'GET /api/catalog/properties',
          'POST /api/auth/logout',
        ]);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        final path = request.url.path;
        requests.add('${request.method} $path');
        if (path == '/api/auth/login') {
          expect(jsonDecode(request.body)['email'], 'penyewa@example.test');
          return http.Response(
            '{"token":"starter-test-token","user":{"id":1,"name":"Raka"}}',
            200,
          );
        }
        expect(request.headers['Authorization'], 'Bearer starter-test-token');
        if (path == '/api/catalog/properties') {
          return http.Response(
            '[{"id":1,"name":"Kos Dahlia","price":900000,"available":2}]',
            200,
          );
        }
        if (path == '/api/auth/logout') return http.Response('', 204);
        throw StateError('Unexpected API request: $path');
      }),
    );
  });
}
