import 'package:flutter_test/flutter_test.dart';
import 'package:mtrans_wash/utils/report_file_name.dart';

void main() {
  String name({String? brand, String plate = 'DK 7134 FE'}) =>
      inspectionReportFileName(
        brand: brand,
        plateNumber: plate,
        reportDate: '2026-12-05',
      );

  test('memakai nama unit dan tanggal inspeksi', () {
    expect(name(brand: 'GRACE'), 'GRACE-2026-12-05.pdf');
  });

  test('spasi pada nama unit diganti tanda hubung', () {
    expect(name(brand: 'GRACE EXPRESS'), 'GRACE-EXPRESS-2026-12-05.pdf');
  });

  test('nama unit kosong jatuh ke nomor polisi', () {
    expect(name(brand: null), 'DK-7134-FE-2026-12-05.pdf');
    expect(name(brand: '   '), 'DK-7134-FE-2026-12-05.pdf');
  });

  test('karakter tidak sah pada nama file dibuang', () {
    expect(name(brand: 'A/B:C*D'), 'ABCD-2026-12-05.pdf');
  });

  test('tanpa brand dan plat tetap menghasilkan nama file', () {
    expect(name(brand: null, plate: ''), 'Unit-2026-12-05.pdf');
  });
}
