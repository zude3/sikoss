import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sikos/data/repositories/booking_repository.dart';
import 'package:sikos/data/services/api_service.dart';
import 'package:sikos/ui/booking/widgets/booking_pages.dart';

const _maps = MethodChannel('plugins.flutter.io/url_launcher');
const _device = MethodChannel('id.sikos.sikos/device');
const _routeLabel = 'Rute ke kos dari lokasi saya';
const _exportLabel = 'Ekspor PDF booking';
const _savedMessage = 'PDF konfirmasi booking sudah disimpan.';

class _Location extends GeolocatorPlatform {
  _Location(this.permission);

  final LocationPermission permission;
  int positionRequests = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    positionRequests++;
    return Position(
      latitude: -0.9175,
      longitude: 100.462,
      timestamp: DateTime(2026, 12, 12),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

_Location _mockLocation(LocationPermission permission) {
  final previous = GeolocatorPlatform.instance;
  final location = _Location(permission);
  GeolocatorPlatform.instance = location;
  addTearDown(() => GeolocatorPlatform.instance = previous);
  return location;
}

void _mockMethod(
  MethodChannel channel,
  Future<Object?> Function(MethodCall) handler,
) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

Future<void> _openBooking(
  WidgetTester tester, {
  double? latitude = -0.92,
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 920));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final repository = BookingRepository(
    ApiService(
      'http://sikos.test',
      () => 'tenant',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/bookings/42');
        return http.Response(
          jsonEncode({
            'id': 42,
            'status': 'approved',
            'property_name': 'Kos Dahlia',
            'room_type': 'A-03',
            'starts_on': '2026-12-12',
            'ends_on': '2027-01-12',
            'months': 1,
            'lat': latitude,
            'lng': 100.46,
            'timeline': [],
          }),
          200,
        );
      }),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(home: BookingDetailPage(repository: repository, id: 42)),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  testWidgets(
    'booking route sends device GPS as origin and booked kos as destination',
    (tester) async {
      final location = _mockLocation(LocationPermission.whileInUse);
      final routes = <Uri>[];
      _mockMethod(_maps, (call) async {
        expect(call.method, 'launch');
        routes.add(Uri.parse(call.arguments['url'] as String));
        return true;
      });
      await _openBooking(tester);
      await _tap(tester, _routeLabel);

      expect(location.positionRequests, 1);
      expect(routes.single.host, 'www.google.com');
      expect(routes.single.path, '/maps/dir/');
      expect(routes.single.queryParameters['origin'], '-0.9175,100.462');
      expect(routes.single.queryParameters['destination'], '-0.92,100.46');
      expect(find.text(_routeLabel), findsOneWidget);
    },
  );

  testWidgets(
    'booking route shows permission guidance instead of launching Maps',
    (tester) async {
      final location = _mockLocation(LocationPermission.deniedForever);
      _mockMethod(
        _maps,
        (_) async => fail('Maps must not open without location permission'),
      );
      await _openBooking(tester);
      await _tap(tester, _routeLabel);

      expect(location.positionRequests, 0);
      expect(
        find.text('Buka pengaturan aplikasi untuk mengizinkan akses lokasi.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('booking route requires both coordinates for the destination', (
    tester,
  ) async {
    _mockLocation(LocationPermission.whileInUse);
    _mockMethod(
      _maps,
      (_) async => fail('Maps must not open without a complete destination'),
    );
    await _openBooking(tester, latitude: null);
    await _tap(tester, _routeLabel);

    expect(find.text('Lokasi kos belum tersedia.'), findsOneWidget);
  });

  testWidgets(
    'canceling the PDF file picker leaves export available without reporting success',
    (tester) async {
      final calls = <MethodCall>[];
      _mockMethod(_device, (call) async {
        calls.add(call);
        return false;
      });
      await _openBooking(tester);
      await _tap(tester, _exportLabel);
      await _tap(tester, 'Simpan PDF');

      expect(calls.single.method, 'exportBookingPdf');
      expect(calls.single.arguments['share'], isFalse);
      expect(find.text(_savedMessage), findsNothing);
      await _tap(tester, _exportLabel);
      expect(find.text('Simpan PDF'), findsOneWidget);
    },
  );

  testWidgets('a PDF save error is shown and export can be retried', (
    tester,
  ) async {
    var attempts = 0;
    const error = 'Penyimpanan PDF gagal.';
    _mockMethod(_device, (call) async {
      expect(call.method, 'exportBookingPdf');
      if (++attempts == 1) {
        throw PlatformException(code: 'SAVE_FAILED', message: error);
      }
      return true;
    });
    await _openBooking(tester);
    await _tap(tester, _exportLabel);
    await _tap(tester, 'Simpan PDF');
    expect(find.text(error), findsOneWidget);
    expect(find.text(_savedMessage), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await _tap(tester, _exportLabel);
    await _tap(tester, 'Simpan PDF');
    expect(attempts, 2);
    expect(find.text(_savedMessage), findsOneWidget);
  });
}
