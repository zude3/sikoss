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

  Future<void> renderReviews(WidgetTester tester, Json response) async {
    final api = ApiService(
      'http://localhost',
      () => null,
      client: MockClient((request) async {
        expect(request.url.path, '/api/reviews/property/1');
        return http.Response(jsonEncode(response), 200);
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
}
