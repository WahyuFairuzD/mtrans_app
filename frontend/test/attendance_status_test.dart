import 'package:flutter_test/flutter_test.dart';
import 'package:mtrans_wash/models/app_user.dart';
import 'package:mtrans_wash/models/attendance.dart';

AttendanceRecord record(AttendanceType type, {String day = '2026-12-02'}) =>
    AttendanceRecord(
      id: '${type.apiValue}-$day',
      userId: 'u1',
      branchId: 1,
      type: type,
      attendedAt: DateTime.utc(2026, 12, 2, 1),
      workDate: day,
      latitude: -7.9,
      longitude: 112.6,
      fullName: 'Soleh',
      role: 'pegawai',
      branchName: 'Suhat',
    );

void main() {
  group('attendanceDayStatusOf', () {
    test('tanpa catatan berarti tidak ada absen', () {
      expect(attendanceDayStatusOf(null), AttendanceDayStatus.none);
      expect(attendanceDayStatusOf(const []), AttendanceDayStatus.none);
    });

    test('hanya masuk berarti belum lengkap', () {
      expect(
        attendanceDayStatusOf([record(AttendanceType.masuk)]),
        AttendanceDayStatus.partial,
      );
    });

    test('masuk dan pulang berarti lengkap', () {
      expect(
        attendanceDayStatusOf([
          record(AttendanceType.masuk),
          record(AttendanceType.pulang),
        ]),
        AttendanceDayStatus.complete,
      );
    });

    test('izin sakit menang walau sudah absen masuk', () {
      expect(
        attendanceDayStatusOf([
          record(AttendanceType.masuk),
          record(AttendanceType.sakit),
        ]),
        AttendanceDayStatus.sick,
      );
    });

    test('sakit tanpa masuk tetap dihitung sakit', () {
      expect(
        attendanceDayStatusOf([record(AttendanceType.sakit)]),
        AttendanceDayStatus.sick,
      );
    });
  });

  test('sakit dikenali dari API dan punya label', () {
    expect(AttendanceType.sakit.apiValue, 'sakit');
    expect(AttendanceType.sakit.shortLabel, 'Sakit');
    final parsed = AttendanceRecord.fromJson({
      'id': 'x',
      'user_id': 'u1',
      'branch_id': 1,
      'type': 'sakit',
      'attended_at': '2026-12-02T01:00:00Z',
      'work_date': '2026-12-02',
      'latitude': -7.9,
      'longitude': 112.6,
      'full_name': 'Soleh',
      'role': 'pegawai',
      'branch_name': 'Suhat',
    });
    expect(parsed.type, AttendanceType.sakit);
  });

  test('peran inspector dikenali dari API', () {
    expect(UserRole.fromString('inspector'), UserRole.inspector);
    expect(UserRole.inspector.apiValue, 'inspector');
    expect(UserRole.inspector.label, 'Inspector');
  });
}
