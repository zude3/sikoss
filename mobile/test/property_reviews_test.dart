import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/data/repositories/review_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/domain/models/record.dart';
import 'package:sikos/ui/reviews/widgets/review_pages.dart';

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  Future<List<Uri>> renderReviews(
    WidgetTester tester,
    Json response, {
    Json Function(http.Request request)? respond,
  }) async {
    final requests = <Uri>[];
    final api = ApiService(
      'http://localhost',
      () => null,
      client: MockClient((request) async {
        expect(request.url.path, '/api/reviews/property/1');
        requests.add(request.url);
        return http.Response(
          jsonEncode(respond?.call(request) ?? response),
          200,
        );
      }),
    );
    addTearDown(api.close);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: PropertyReviewsPage(
          repository: ReviewRepository(api),
          property: const RecordData({'id': 1, 'name': 'Kos Dahlia'}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return requests;
  }

  testWidgets('empty ratings show unfilled stars', (tester) async {
    await renderReviews(tester, {
      'rating': null,
      'total': 0,
      'counts': [0, 0, 0, 0, 0],
      'reviews': [],
    });
    expect(find.text('Belum ada rating'), findsOneWidget);
    expect(find.byIcon(Icons.star_border_rounded), findsNWidgets(5));
    expect(find.byIcon(Icons.star_rounded), findsNothing);
  });

  testWidgets('stars reflect the average including a half star', (
    tester,
  ) async {
    await renderReviews(tester, {
      'rating': 3.5,
      'total': 2,
      'counts': [0, 0, 1, 1, 0],
      'reviews': [
        {
          'id': 1,
          'reviewer': 'Penyewa',
          'stars': 4,
          'comment': 'Tempat nyaman.',
          'created_at': '2026-12-10 08:00:00',
        },
      ],
    });
    expect(find.text('3,5'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(3));
    expect(find.byIcon(Icons.star_half_rounded), findsOneWidget);
    expect(find.byIcon(Icons.star_border_rounded), findsOneWidget);
  });

  testWidgets(
    'search submits keywords and preserves them across filters and sorting',
    (tester) async {
      final requests = await renderReviews(tester, {
        'rating': 4.5,
        'total': 2,
        'counts': [0, 0, 0, 1, 1],
        'reviews': [],
      });
      expect(requests.last.queryParameters.containsKey('q'), isFalse);

      await tester.enterText(find.byType(TextField), '  wifi  ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['q'], 'wifi');

      await tester.tap(find.widgetWithText(ChoiceChip, '5 ★'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['stars'], '5');
      expect(requests.last.queryParameters['q'], 'wifi');

      final sort = find.byType(DropdownButtonFormField<String>);
      await tester.ensureVisible(sort);
      await tester.tap(sort);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rating tertinggi').last);
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['sort'], 'highest');
      expect(requests.last.queryParameters['q'], 'wifi');

      await tester.ensureVisible(find.text('Hapus pencarian'));
      await tester.tap(find.text('Hapus pencarian'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters.containsKey('q'), isFalse);
      expect(requests.last.queryParameters['stars'], '5');
      expect(requests.last.queryParameters['sort'], 'highest');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    },
  );

  testWidgets('search shows returned reviews and an explicit empty result', (
    tester,
  ) async {
    final summary = <String, dynamic>{
      'rating': 4,
      'total': 1,
      'counts': [0, 0, 0, 1, 0],
      'reviews': [],
    };
    final review = {
      'id': 1,
      'reviewer': 'Penyewa',
      'stars': 4,
      'comment': 'WiFi cepat dan stabil.',
      'created_at': '2026-12-10 08:00:00',
    };
    await renderReviews(
      tester,
      summary,
      respond: (request) => {
        ...summary,
        'reviews': request.url.queryParameters['q'] == 'wifi' ? [review] : [],
      },
    );
    await tester.enterText(find.byType(TextField), 'wifi');
    await tester.tap(find.byTooltip('Cari ulasan'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('WiFi cepat dan stabil.'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('WiFi cepat dan stabil.'), findsOneWidget);

    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'berisik');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Ulasan tidak ditemukan'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Ulasan tidak ditemukan'), findsOneWidget);
    expect(find.text('Belum ada ulasan'), findsNothing);
  });

  testWidgets(
    'duplicate rejection is displayed without closing the review form',
    (tester) async {
      const message =
          'Kamu sudah pernah mengirim ulasan yang sama untuk kos ini.';
      final api = ApiService(
        'http://localhost',
        () => null,
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/reviews');
          return http.Response(
            jsonEncode({
              'error': {'message': message},
            }),
            409,
          );
        }),
      );
      addTearDown(api.close);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: ReviewFormPage(
            repository: ReviewRepository(api),
            item: const RecordData({
              'id': 2,
              'property_name': 'Kos Dahlia',
              'ends_on': '2026-12-01',
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('5 bintang'));
      await tester.enterText(
        find.byType(TextField),
        'Kos nyaman dan WiFi cepat.',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kirim ulasan'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(message),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(message), findsOneWidget);
      expect(find.byType(ReviewFormPage), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Kos nyaman dan WiFi cepat.',
      );
    },
  );
}
