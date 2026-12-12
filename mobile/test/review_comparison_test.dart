import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sikos/data/repositories/booking_repository.dart';
import 'package:sikos/data/repositories/catalog_repository.dart';
import 'package:sikos/data/repositories/review_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/domain/models/record.dart';
import 'package:sikos/ui/reviews/widgets/review_comparison_page.dart';
import 'package:sikos/ui/reviews/widgets/review_home_page.dart';

const properties = [
  RecordData({'id': 1, 'name': 'Kos Dahlia'}),
  RecordData({'id': 2, 'name': 'Kos Melati'}),
  RecordData({'id': 3, 'name': 'Kos Anggrek'}),
];

Map<String, dynamic> comparison() => {
  'properties': <Map<String, dynamic>>[
    {
      'id': 1,
      'name': 'Kos Dahlia',
      'rating': 4.5,
      'total': 2,
      'positive_count': 2,
      'positive_percentage': 100,
    },
    {
      'id': 2,
      'name': 'Kos Melati',
      'rating': 3,
      'total': 2,
      'positive_count': 1,
      'positive_percentage': 50,
    },
  ],
  'comparable': true,
  'higher_rated_property_id': 1,
  'rating_difference': 1.5,
  'positive_percentage_difference': 50,
};

http.Response json(Object payload, [int status = 200]) => http.Response(
  jsonEncode(payload),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<void> render(
  WidgetTester tester,
  Future<http.Response> Function(http.Request) handler, {
  bool fromHome = false,
  List<RecordData> choices = properties,
  Size size = const Size(390, 844),
}) async {
  final api = ApiService(
    'http://localhost',
    () => 'comparison-test-token',
    client: MockClient(handler),
  );
  addTearDown(api.close);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: fromHome
          ? ReviewHomePage(
              catalog: CatalogRepository(api),
              bookings: BookingRepository(api),
              reviews: ReviewRepository(api),
            )
          : ReviewComparisonPage(
              repository: ReviewRepository(api),
              properties: choices,
            ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'review home compares two properties with the signed-in session and opens their reviews',
    (tester) async {
      final requests = <Uri>[];
      await render(tester, (request) async {
        requests.add(request.url);
        expect(
          request.headers['Authorization'],
          'Bearer comparison-test-token',
        );
        switch (request.url.path) {
          case '/api/catalog/properties':
            return json(properties.map((property) => property.fields).toList());
          case '/api/reviews/compare':
            expect(request.method, 'GET');
            expect(request.url.queryParameters, {'first': '1', 'second': '2'});
            return json(comparison());
          case '/api/reviews/property/2':
            return json({
              'rating': 3,
              'total': 2,
              'counts': [1, 0, 0, 0, 1],
              'reviews': [],
            });
          default:
            throw StateError('Unexpected request: ${request.url}');
        }
      }, fromHome: true);
      await tester.tap(find.text('Bandingkan kos'));
      await tester.pumpAndSettle();
      expect(find.text('Perbandingan kualitas kos'), findsOneWidget);
      await tester.tap(find.text('Bandingkan sekarang'));
      await tester.pumpAndSettle();
      expect(
        find.text('Kos Dahlia memiliki rata-rata rating lebih tinggi'),
        findsOneWidget,
      );
      expect(find.text('Selisih rating: 1,50 dari 5.'), findsOneWidget);
      expect(
        find.text('Selisih ulasan positif: 50,0 poin persentase.'),
        findsOneWidget,
      );
      expect(find.text('4,50 / 5'), findsOneWidget);
      expect(find.text('50,0%'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Baca ulasan Kos Melati'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Baca ulasan Kos Melati'));
      await tester.pumpAndSettle();
      expect(find.text('Ulasan kos'), findsOneWidget);
      expect(requests.last.path, '/api/reviews/property/2');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'changing a property clears results and excludes duplicate choices',
    (tester) async {
      final requests = <Uri>[];
      await render(tester, (request) async {
        requests.add(request.url);
        return json(comparison());
      });
      final dropdowns = find.byType(DropdownButtonFormField<int>);
      final buttons = find.byType(DropdownButton<int>);
      final first = tester.widget<DropdownButton<int>>(buttons.first);
      final second = tester.widget<DropdownButton<int>>(buttons.last);
      expect(first.items!.map((item) => item.value), [1, 3]);
      expect(second.items!.map((item) => item.value), [2, 3]);
      await tester.tap(find.text('Bandingkan sekarang'));
      await tester.pumpAndSettle();
      expect(find.text('Selisih rating: 1,50 dari 5.'), findsOneWidget);
      await tester.tap(dropdowns.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kos Anggrek').last);
      await tester.pumpAndSettle();
      expect(find.text('Selisih rating: 1,50 dari 5.'), findsNothing);
      expect(requests.length, 1);
      expect(
        tester
            .widget<DropdownButtonFormField<int>>(dropdowns.last)
            .initialValue,
        3,
      );
      expect(
        tester
            .widget<DropdownButton<int>>(buttons.first)
            .items!
            .map((item) => item.value),
        [1, 2],
      );
      await tester.tap(find.text('Bandingkan sekarang'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters, {'first': '1', 'second': '3'});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'loading prevents selection changes and failed comparisons can be retried',
    (tester) async {
      final pending = Completer<http.Response>();
      var requests = 0;
      addTearDown(() {
        if (!pending.isCompleted) pending.complete(json(comparison()));
      });
      await render(tester, (request) async {
        requests++;
        if (requests == 1) return pending.future;
        return json(comparison());
      });
      await tester.tap(find.text('Bandingkan sekarang'));
      await tester.pump();
      for (final dropdown in tester.widgetList<DropdownButtonFormField<int>>(
        find.byType(DropdownButtonFormField<int>),
      )) {
        expect(dropdown.onChanged, isNull);
      }
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      pending.complete(
        json({
          'error': {'message': 'Perbandingan sementara tidak tersedia.'},
        }, 503),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Perbandingan sementara tidak tersedia.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Coba lagi'));
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(find.text('Perbandingan sementara tidak tersedia.'), findsNothing);
      expect(find.text('Selisih rating: 1,50 dari 5.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an unrated property has no zero rating or misleading winner on a narrow screen',
    (tester) async {
      final result = comparison();
      final rows = result['properties'] as List;
      rows[1] = {
        'id': 2,
        'name': 'Kos Melati dengan nama yang sangat panjang untuk perbandingan',
        'rating': null,
        'total': 0,
        'positive_count': 0,
        'positive_percentage': null,
      };
      result.addAll({
        'comparable': false,
        'higher_rated_property_id': null,
        'rating_difference': null,
        'positive_percentage_difference': null,
      });
      await render(
        tester,
        (request) async => json(result),
        size: const Size(320, 800),
      );
      await tester.tap(find.text('Bandingkan sekarang'));
      await tester.pumpAndSettle();
      expect(find.text('Belum bisa dibandingkan'), findsOneWidget);
      expect(find.text('Belum ada rating'), findsOneWidget);
      expect(find.text('Belum ada ulasan'), findsOneWidget);
      expect(find.text('0,00 / 5'), findsNothing);
      await tester.ensureVisible(find.text('Baca ulasan Kos Dahlia'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'equal ratings show a tie while preserving the other comparison metrics',
    (tester) async {
      final result = comparison();
      (result['properties'] as List)[1] = {
        'id': 2,
        'name': 'Kos Melati',
        'rating': 4.5,
        'total': 4,
        'positive_count': 3,
        'positive_percentage': 75,
      };
      result.addAll({
        'higher_rated_property_id': null,
        'rating_difference': 0,
        'positive_percentage_difference': 25,
      });
      await render(tester, (request) async => json(result));
      await tester.tap(find.text('Bandingkan sekarang'));
      await tester.pumpAndSettle();
      expect(find.text('Rata-rata rating kedua kos sama'), findsOneWidget);
      expect(find.text('Selisih rating: 0,00 dari 5.'), findsOneWidget);
      expect(find.text('75,0%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'comparison entry is disabled when fewer than two properties are available',
    (tester) async {
      await render(
        tester,
        (request) async => json([properties.first.fields]),
        fromHome: true,
      );
      expect(
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNull,
      );
      expect(
        find.text('Perbandingan membutuhkan minimal dua kos.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
