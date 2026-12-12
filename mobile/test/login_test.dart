import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sikos/main.dart';

void main() {
  testWidgets('login renders the design and exposes tenant registration', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() async => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const SiKosApp());
    await tester.pumpAndSettle();
    expect(find.text('Selamat datang'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Masuk Sekarang'), findsOneWidget);
    await tester.tap(find.text('Belum punya akun? Daftar'));
    await tester.pumpAndSettle();
    expect(find.text('Nama lengkap'), findsOneWidget);
    expect(find.text('Buat Akun'), findsOneWidget);
    await tester.tap(find.text('Buat Akun'));
    await tester.pumpAndSettle();
    expect(find.text('Masukkan nama lengkap.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
