import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../../data/repositories/catalog_repository.dart';
import '../../../domain/models/record.dart';
import '../../core/async_view_model.dart';

class CatalogCriteria {
  const CatalogCriteria({
    this.keyword = '',
    this.minimum = '',
    this.maximum = '',
    this.facilities = const [],
    this.sort = 'name',
  });

  factory CatalogCriteria.fromHistory(RecordData row) {
    final criteria = RecordData(
      Map<String, dynamic>.from(row.fields['criteria'] as Map? ?? const {}),
    );
    return CatalogCriteria(
      keyword: row.text('keyword'),
      minimum: criteria.text('min'),
      maximum: criteria.text('max'),
      facilities: criteria.strings('facilities'),
      sort: criteria.has('sort') ? criteria.text('sort') : 'name',
    );
  }

  final String keyword;
  final String minimum;
  final String maximum;
  final List<String> facilities;
  final String sort;

  Json toJson() => {
    'min': minimum,
    'max': maximum,
    'facilities': facilities,
    'sort': sort,
  };
}

enum CatalogLocationIssue implements Exception {
  serviceOff('Lokasi perangkat mati. Aktifkan lokasi untuk menghitung jarak.'),
  denied('Izin lokasi belum diberikan. Pencarian manual tetap tersedia.'),
  blocked('Buka pengaturan aplikasi untuk mengizinkan akses lokasi.'),
  noFix('GPS belum mendapat koordinat. Coba lagi atau cari kos secara manual.');

  const CatalogLocationIssue(this.message);
  final String message;
}

Future<Position> currentPosition() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw CatalogLocationIssue.serviceOff;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw CatalogLocationIssue.blocked;
    }
    if (permission == LocationPermission.denied) {
      throw CatalogLocationIssue.denied;
    }
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } on TimeoutException {
      if (defaultTargetPlatform != TargetPlatform.android) rethrow;
      return await Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(
          forceLocationManager: true,
          accuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 8),
        ),
      );
    }
  } on LocationServiceDisabledException {
    throw CatalogLocationIssue.serviceOff;
  } on PermissionDeniedException {
    throw CatalogLocationIssue.denied;
  } on TimeoutException {
    throw CatalogLocationIssue.noFix;
  }
}

class CatalogViewModel extends AsyncViewModel<List<RecordData>> {
  CatalogViewModel(this.repository);
  final CatalogRepository repository;
  String query = '';
  String sort = 'name';
  String minimum = '';
  String maximum = '';
  List<String> facilities = [];
  Position? location;

  Future<void> load({bool record = false}) async => run(
    () => repository.search(
      query: query,
      sort: sort,
      min: minimum,
      max: maximum,
      facilities: facilities,
      lat: location?.latitude,
      lng: location?.longitude,
      record: record,
    ),
  );
}

class PropertyViewModel extends AsyncViewModel<RecordData> {
  PropertyViewModel(this.repository, this.propertyId);
  final CatalogRepository repository;
  final int propertyId;
  Future<bool> load() => run(() => repository.get(propertyId));
  Future<bool> toggle() => run(() async {
    if (value?.has('favorite_alerts') == true) {
      await repository.unfavorite(propertyId);
    } else {
      await repository.favorite(propertyId, true);
    }
    return repository.get(propertyId);
  });
}
