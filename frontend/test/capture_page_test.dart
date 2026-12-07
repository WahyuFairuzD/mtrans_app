import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtrans_wash/pages/attendance/capture_page.dart';

/// Kamera tidak tersedia di lingkungan tes (plugin tidak terpasang), sehingga
/// halaman menampilkan pesan galat. Yang diuji di sini adalah ketersediaan
/// tombol galeri, bukan kameranya.
Future<void> pumpCapture(WidgetTester tester, {required bool allowGallery}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: CapturePage(title: 'Foto Surat Dokter', allowGallery: allowGallery),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('tombol galeri muncul saat allowGallery aktif', (tester) async {
    await pumpCapture(tester, allowGallery: true);
    expect(find.text('Pilih dari Galeri'), findsOneWidget);
  });

  testWidgets('tombol galeri tidak muncul untuk absen biasa', (tester) async {
    await pumpCapture(tester, allowGallery: false);
    expect(find.text('Pilih dari Galeri'), findsNothing);
  });
}
