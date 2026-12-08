import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtrans_wash/models/bus_wash.dart';
import 'package:mtrans_wash/widgets/bus_card.dart';
import 'package:mtrans_wash/widgets/operational_bus_list.dart';

BusWash _bus(int i, {WashStatus status = WashStatus.dalamPengerjaan}) =>
    BusWash(
      id: 'job-$i',
      plateNumber: 'N $i XYZ',
      brand: 'Mercedes',
      status: status,
      date: 'Hari ini',
    );

Widget _host(List<BusWash> buses) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(child: OperationalBusList(buses: buses)),
  ),
);

Future<void> _tapPager(WidgetTester tester, String tooltip) async {
  final finder = find.byTooltip(tooltip);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('hanya menampilkan satu halaman bus', (tester) async {
    final buses = List.generate(12, (i) => _bus(i));

    await tester.pumpWidget(_host(buses));
    await tester.pumpAndSettle();

    expect(find.byType(BusCard), findsNWidgets(5));
    expect(find.text('N 0 XYZ'), findsOneWidget);
    expect(find.text('N 5 XYZ'), findsNothing);
    expect(find.text('Halaman 1 dari 3'), findsOneWidget);
    expect(find.text('Bus 1–5 dari 12'), findsOneWidget);
  });

  testWidgets('tombol berikutnya dan sebelumnya berpindah halaman', (
    tester,
  ) async {
    final buses = List.generate(12, (i) => _bus(i));

    await tester.pumpWidget(_host(buses));
    await tester.pumpAndSettle();

    await _tapPager(tester, 'Halaman berikutnya');

    expect(find.text('Halaman 2 dari 3'), findsOneWidget);
    expect(find.text('Bus 6–10 dari 12'), findsOneWidget);
    expect(find.text('N 5 XYZ'), findsOneWidget);
    expect(find.text('N 0 XYZ'), findsNothing);

    await _tapPager(tester, 'Halaman berikutnya');

    // Halaman terakhir hanya berisi sisa bus.
    expect(find.text('Halaman 3 dari 3'), findsOneWidget);
    expect(find.text('Bus 11–12 dari 12'), findsOneWidget);
    expect(find.byType(BusCard), findsNWidgets(2));

    await _tapPager(tester, 'Halaman sebelumnya');

    expect(find.text('Halaman 2 dari 3'), findsOneWidget);
  });

  testWidgets('satu halaman tidak menampilkan navigasi', (tester) async {
    await tester.pumpWidget(_host(List.generate(3, (i) => _bus(i))));
    await tester.pumpAndSettle();

    // Satu halaman saja: navigasi tidak ditampilkan.
    expect(find.text('Halaman 1 dari 1'), findsNothing);
    expect(find.byType(BusCard), findsNWidgets(3));
  });

  testWidgets('data berubah mengembalikan ke halaman pertama', (tester) async {
    await tester.pumpWidget(_host(List.generate(12, (i) => _bus(i))));
    await tester.pumpAndSettle();

    await _tapPager(tester, 'Halaman berikutnya');
    expect(find.text('Halaman 2 dari 3'), findsOneWidget);

    await tester.pumpWidget(_host(List.generate(7, (i) => _bus(i))));
    await tester.pumpAndSettle();

    expect(find.text('Halaman 1 dari 2'), findsOneWidget);
    expect(find.text('N 0 XYZ'), findsOneWidget);
  });

  testWidgets('daftar kosong menampilkan pesan', (tester) async {
    await tester.pumpWidget(_host(const []));
    await tester.pumpAndSettle();

    expect(find.text('Belum ada data bus hari ini.'), findsOneWidget);
    expect(find.byType(BusCard), findsNothing);
  });
}
