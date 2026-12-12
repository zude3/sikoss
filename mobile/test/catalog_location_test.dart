import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sikos/ui/catalog/view_models/catalog_view_model.dart';

class TestLocationPlatform extends GeolocatorPlatform {
  bool enabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  int timeouts = 0;
  final requests = <LocationSettings?>[];

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    requests.add(locationSettings);
    if (requests.length <= timeouts) throw TimeoutException('Test fix');
    return Position(
      longitude: 100.462,
      latitude: -0.9175,
      timestamp: DateTime(2026, 12, 11),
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

void main() {
  late TestLocationPlatform location;
  setUp(() {
    final previous = GeolocatorPlatform.instance;
    location = TestLocationPlatform();
    GeolocatorPlatform.instance = location;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      GeolocatorPlatform.instance = previous;
      debugDefaultTargetPlatformOverride = null;
    });
  });

  test('distinguishes disabled location from a blocked permission', () async {
    location.enabled = false;
    await expectLater(
      currentPosition(),
      throwsA(CatalogLocationIssue.serviceOff),
    );
    location.enabled = true;
    location.permission = LocationPermission.deniedForever;
    await expectLater(currentPosition(), throwsA(CatalogLocationIssue.blocked));
    expect(location.requests, isEmpty);
  });

  test('tries Android GPS when the first provider cannot get a fix', () async {
    location.timeouts = 1;
    final result = await currentPosition();
    expect(result.latitude, -0.9175);
    expect(location.requests, hasLength(2));
    expect(
      (location.requests.last as AndroidSettings).forceLocationManager,
      isTrue,
    );
  });

  test('reports missing coordinates after both providers time out', () async {
    location.timeouts = 2;
    await expectLater(currentPosition(), throwsA(CatalogLocationIssue.noFix));
  });
}
