import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:sikos/data/repositories/review_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/domain/models/record.dart';
import 'package:sikos/ui/reviews/widgets/review_pages.dart';

class CameraPicker extends ImagePickerPlatform {
  CameraPicker(this.image);
  final XFile image;
  final sources = <ImageSource>[];

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    sources.add(source);
    return image;
  }
}

void main() {
  testWidgets('camera photo is previewed and uploaded with the review form', (
    tester,
  ) async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
    );
    final picker = CameraPicker(XFile.fromData(bytes, path: 'ulasan.png'));
    final previousPicker = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = picker;
    addTearDown(() => ImagePickerPlatform.instance = previousPicker);

    var uploaded = false;
    final api = ApiService(
      'http://localhost',
      () => 'camera-test-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/reviews');
        expect(request.headers['Authorization'], 'Bearer camera-test-token');
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data'),
        );
        expect(
          latin1.decode(request.bodyBytes),
          contains('filename="ulasan.png"'),
        );
        final offset = request.bodyBytes.indexOf(bytes.first);
        expect(offset, greaterThanOrEqualTo(0));
        expect(request.bodyBytes.sublist(offset, offset + bytes.length), bytes);
        uploaded = true;
        return http.Response('{"id":3}', 201);
      }),
    );
    addTearDown(api.close);
    bool? saved;
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                saved = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ReviewFormPage(
                      repository: ReviewRepository(api),
                      item: const RecordData({
                        'id': 2,
                        'property_name': 'Kos Dahlia',
                      }),
                    ),
                  ),
                );
              },
              child: const Text('Tulis ulasan'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Tulis ulasan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('5 bintang'));
    await tester.enterText(
      find.byType(TextField),
      'Kamar bersih seperti foto ini.',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Kamera'));
    await tester.tap(find.text('Kamera'));
    await tester.pumpAndSettle();
    expect(picker.sources, [ImageSource.camera]);
    expect(find.text('ulasan.png'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(find.text('Kirim ulasan'));
    await tester.pumpAndSettle();
    expect(uploaded, isTrue);
    expect(saved, isTrue);
    expect(find.text('Tulis ulasan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
