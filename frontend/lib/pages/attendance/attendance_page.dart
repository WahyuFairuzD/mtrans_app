import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/app_user.dart';
import '../../models/attendance.dart';
import '../../models/branch.dart';
import '../../services/api_exception.dart';
import '../../services/attendance_service.dart';
import '../../services/auth_service.dart';
import '../../services/device_location.dart';
import '../../services/master_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/dialogs.dart';
import '../../utils/wib.dart';
import '../../widgets/attendance_widgets.dart';
import '../../widgets/branch_badge.dart';
import '../../widgets/branch_selection_sheet.dart';
import 'capture_page.dart';

class AttendancePage extends StatefulWidget {
  const AttendancePage({super.key});
  @override
  State<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends State<AttendancePage> {
  final _service = AttendanceService.instance;
  List<AttendanceRecord> _records = [];
  List<Branch> _branches = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  AppUser? get _user => AuthService.instance.user;

  /// Cabang absensi terakhir yang dipakai akun ini (jatuh ke cabang akun bila
  /// belum pernah memilih). Petugas maupun Pengawas boleh berpindah cabang.
  int? get _branchId => AuthService.instance.attendanceBranchId;
  Branch? get _branch {
    final id = _branchId;
    for (final branch in _branches) {
      if (branch.id == id) return branch;
    }
    return null;
  }

  AttendanceRecord? _find(AttendanceType type) {
    for (final record in _records) {
      if (record.type == type) return record;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (branches, records) = await (
        MasterService.instance.fetchBranches(),
        _service.fetchMyToday(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _branches = branches;
        _records = records;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat absensi. Coba lagi.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Cek jarak ke kantor sebelum kamera dibuka supaya user langsung tahu
  /// tanpa menunggu upload. Mengembalikan pesan bila di luar batas.
  /// Bila daftar kantor gagal dimuat, dilewati: backend tetap memvalidasi.
  Future<String?> _outOfRangeMessage(
    int branchId,
    double latitude,
    double longitude,
  ) async {
    try {
      final config = await _service.fetchOffices();
      final office = config.officeOf(branchId);
      if (office == null) return null;
      final distance = distanceBetweenMeters(
        latitude,
        longitude,
        office.latitude,
        office.longitude,
      );
      if (distance <= config.maxDistanceM) return null;
      return outOfRangeMessage(
        officeName: office.name,
        distanceM: distance,
        maxM: config.maxDistanceM,
      );
    } on ApiException {
      return null;
    }
  }

  /// Setiap absen diawali popup pilih cabang: petugas sering berpindah cabang.
  /// Cabang terakhir dipakai sebagai pilihan awal.
  Future<int?> _pickBranchFor(AttendanceType type) async {
    try {
      final id = await selectAttendanceBranch(
        context,
        selectedId: _branchId,
        title: 'Absen di cabang mana?',
        subtitle: type == AttendanceType.sakit
            ? 'Pilih cabang tempat izin sakit dicatat.'
            : 'Absen ${type.shortLabel.toLowerCase()} akan dicatat di cabang ini.',
      );
      if (id == null || !mounted) return null;
      await AuthService.instance.setAttendanceBranchId(id);
      return id;
    } on AuthException catch (error) {
      if (mounted) showSnack(context, error.message);
      return null;
    }
  }

  Future<void> _submit(AttendanceType type) async {
    if (_busy) return;

    final branchId = await _pickBranchFor(type);
    if (branchId == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final position = await DeviceLocation.instance.currentPosition();
      if (!mounted) return;

      // Izin sakit dilaporkan dari mana saja (mis. rumah), jadi tidak dicek
      // terhadap radius kantor. Backend juga melewati validasi ini.
      if (type != AttendanceType.sakit) {
        final rangeMessage = await _outOfRangeMessage(
          branchId,
          position.latitude,
          position.longitude,
        );
        if (!mounted) return;
        if (rangeMessage != null) {
          await showAttendanceOutOfRangeDialog(context, message: rangeMessage);
          return;
        }
      }

      final photo = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(
          builder: (_) => CapturePage(
            title: type == AttendanceType.sakit
                ? 'Foto Surat Dokter'
                : 'Foto Absensi',
            // Surat dokter biasanya sudah tersimpan sebagai gambar, jadi izin
            // sakit boleh memilih dari galeri. Absen masuk/pulang tetap wajib
            // kamera supaya foto diambil di lokasi.
            allowGallery: type == AttendanceType.sakit,
          ),
        ),
      );
      if (photo == null || !mounted) return;
      final record = await _service.submit(
        type: type,
        branchId: branchId,
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyM: position.accuracy,
        photo: photo,
      );
      if (!mounted) return;
      setState(() {
        _records = [..._records, record]
          ..sort((a, b) => a.attendedAt.compareTo(b.attendedAt));
      });
      showSnack(
        context,
        type == AttendanceType.sakit
            ? 'Izin sakit berhasil dicatat.'
            : 'Absen ${type.apiValue} berhasil dicatat.',
      );
    } on DeviceLocationException catch (error) {
      if (mounted) showSnack(context, error.message);
    } on ApiException catch (error) {
      if (mounted) {
        if (error.code == 'OUT_OF_RANGE') {
          await showAttendanceOutOfRangeDialog(context, message: error.message);
        } else {
          showSnack(context, error.message);
          if (error.statusCode == 409) _load();
        }
      }
    } catch (_) {
      if (mounted) showSnack(context, 'Absensi gagal disimpan. Coba lagi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final branch = _branch;
    final checkIn = _find(AttendanceType.masuk);
    final checkOut = _find(AttendanceType.pulang);
    final sick = _find(AttendanceType.sakit);
    return Scaffold(
      appBar: AppBar(title: const Text('Absensi')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error != null)
                    _ErrorBox(message: _error!, onRetry: _load),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _user?.fullName ?? 'Pengguna',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (branch != null) BranchBadge(name: branch.name),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (branch != null)
                    _RangeInfoBanner(branchName: branch.name),
                  _AttendanceStatusCard(
                    type: AttendanceType.masuk,
                    record: checkIn,
                    enabled: checkIn == null && !_busy,
                    busy: _busy && checkIn == null,
                    onTap: () => _submit(AttendanceType.masuk),
                  ),
                  const SizedBox(height: 12),
                  _AttendanceStatusCard(
                    type: AttendanceType.pulang,
                    record: checkOut,
                    enabled: checkIn != null && checkOut == null && !_busy,
                    busy: _busy && checkIn != null && checkOut == null,
                    onTap: () => _submit(AttendanceType.pulang),
                    waitingForCheckIn: checkIn == null,
                  ),
                  if (checkIn != null && checkOut == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(
                        'Kamu sudah absen masuk dan belum absen pulang.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  const SizedBox(height: 12),
                  _SickCard(
                    record: sick,
                    enabled: sick == null && !_busy,
                    busy: _busy && sick == null,
                    onTap: () => _submit(AttendanceType.sakit),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Catatan Hari Ini',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  if (_records.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 22),
                      child: Text(
                        'Belum ada absensi hari ini.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    )
                  else
                    ..._records.map(
                      (record) => AttendanceRecordTile(record: record),
                    ),
                ],
              ),
            ),
    );
  }
}

class _RangeInfoBanner extends StatelessWidget {
  const _RangeInfoBanner({required this.branchName});
  final String branchName;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.brand.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 18, color: AppColors.brand),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Absen dan foto harus dilakukan di kantor $branchName, '
            'maksimal ${kAttendanceMaxDistanceM.round()} m dari titik kantor.',
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
      ],
    ),
  );
}

class _AttendanceStatusCard extends StatelessWidget {
  const _AttendanceStatusCard({
    required this.type,
    required this.record,
    required this.enabled,
    required this.busy,
    required this.onTap,
    this.waitingForCheckIn = false,
  });
  final AttendanceType type;
  final AttendanceRecord? record;
  final bool enabled;
  final bool busy;
  final VoidCallback onTap;
  final bool waitingForCheckIn;

  @override
  Widget build(BuildContext context) {
    final recorded = record;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  type == AttendanceType.masuk ? Icons.login : Icons.logout,
                  color: recorded != null ? Colors.green : AppColors.brand,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    type.label,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (recorded != null)
                  Text(
                    wibTime(recorded.attendedAt),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                    ),
                  ),
              ],
            ),
            if (recorded != null)
              AttendanceRecordTile(record: recorded)
            else ...[
              const SizedBox(height: 8),
              Text(
                waitingForCheckIn ? 'Absen masuk dulu.' : 'Belum absen.',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: enabled ? onTap : null,
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.camera_alt_outlined),
                  label: Text(busy ? 'Memproses...' : type.label),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.brand,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SickCard extends StatelessWidget {
  const _SickCard({
    required this.record,
    required this.enabled,
    required this.busy,
    required this.onTap,
  });

  final AttendanceRecord? record;
  final bool enabled;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final recorded = record;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.sick_outlined,
                  color: recorded != null ? Colors.red.shade700 : Colors.red,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Izin Sakit',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (recorded != null)
                  Text(
                    wibTime(recorded.attendedAt),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.red.shade700,
                    ),
                  ),
              ],
            ),
            if (recorded != null)
              AttendanceRecordTile(record: recorded)
            else ...[
              const SizedBox(height: 8),
              const Text(
                'Wajib melampirkan foto surat dokter. Tidak perlu absen pulang.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: enabled ? onTap : null,
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.medical_information_outlined),
                  label: Text(busy ? 'Memproses...' : 'Catat Izin Sakit'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red.shade700,
                    side: BorderSide(color: Colors.red.shade200),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Card(
    color: Colors.red.shade50,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: TextStyle(color: Colors.red.shade800)),
          if (onRetry != null)
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Coba lagi'),
            ),
        ],
      ),
    ),
  );
}
