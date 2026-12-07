/// Nama file PDF laporan inspeksi: nama unit (brand bus) + tanggal inspeksi,
/// mis. `GRACE-2026-12-05.pdf`.
///
/// [brand] adalah nama armada pada data unit. Bila kosong, dipakai [plateNumber]
/// supaya nama file tetap bisa dikenali. Karakter yang tidak sah pada nama file
/// dibuang, dan spasi diganti tanda hubung.
String inspectionReportFileName({
  required String? brand,
  required String plateNumber,
  required String reportDate,
}) {
  final name = (brand ?? '').trim();
  final unit = (name.isEmpty ? plateNumber : name)
      .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '')
      .replaceAll(RegExp(r'\s+'), '-')
      .trim();

  final safeUnit = unit.isEmpty ? 'Unit' : unit;
  return '$safeUnit-$reportDate.pdf';
}
