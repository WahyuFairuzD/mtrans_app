import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtrans_wash/utils/wib.dart';

void main() {
  group('wibIsoOf', () {
    test('jam dinding WIB dikonversi ke UTC (kurangi 7 jam)', () {
      expect(
        wibIsoOf(DateTime(2026, 12, 5, 8, 30)),
        '2026-12-05T01:30:00.000Z',
      );
    });

    test('jam dini hari tetap jatuh di tanggal sebelumnya', () {
      expect(wibIsoOf(DateTime(2026, 12, 5, 6, 0)), '2026-12-04T23:00:00.000Z');
    });

    test('tidak bergantung zona waktu perangkat', () {
      final iso = wibIsoOf(DateTime(2026, 12, 5, 17, 0));
      expect(DateTime.parse(iso).toUtc().hour, 10);
      expect(iso.endsWith('Z'), isTrue);
    });
  });

  group('wibClock', () {
    test('dua digit jam dan menit', () {
      expect(wibClock(const TimeOfDay(hour: 8, minute: 5)), '08:05');
      expect(wibClock(const TimeOfDay(hour: 17, minute: 0)), '17:00');
    });
  });

  test('wibDateLong memakai nama bulan Indonesia', () {
    expect(wibDateLong(DateTime(2026, 8, 9)), '9 Agu 2026');
  });
}
