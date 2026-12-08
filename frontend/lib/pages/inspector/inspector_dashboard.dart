import 'package:flutter/material.dart';

import '../../models/bus_wash.dart';
import '../../services/app_data.dart';
import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/wib.dart';
import '../../widgets/dashboard_scaffold.dart';
import '../../widgets/entry_card.dart';
import '../../widgets/load_notice.dart';
import '../../widgets/operational_bus_list.dart';
import '../../widgets/stat_card.dart';
import '../attendance/owner_attendance_page.dart';
import '../owner/wash_history_page.dart';

/// Beranda Inspector: melihat seluruh absensi, riwayat pencucian, dan
/// operasional hari ini dari semua cabang. Tidak ada aksi tulis apa pun.
class InspectorDashboard extends StatefulWidget {
  const InspectorDashboard({super.key});

  @override
  State<InspectorDashboard> createState() => _InspectorDashboardState();
}

class _InspectorDashboardState extends State<InspectorDashboard> {
  final AppData _appData = AppData.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadAllBranches();
    });
  }

  /// Inspector tidak punya pengaturan lokasi: selalu semua cabang.
  Future<void> _loadAllBranches() => _appData.setBranchFilter(null);

  Future<void> _refresh() async {
    // Jaga-jaga bila filter cabang tertinggal dari sesi lain.
    if (_appData.branchFilter != null) return _loadAllBranches();
    await _appData.refresh(force: true);
  }

  void _open(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  /// Nama depan dari akun yang sedang login; 'Inspector' bila nama kosong.
  String get _firstName {
    final fullName = AuthService.instance.user?.fullName.trim() ?? '';
    if (fullName.isEmpty) return 'Inspector';
    return fullName.split(RegExp(r'\s+')).first;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_appData, AuthService.instance]),
      builder: (context, _) {
        final buses = _appData.operational;

        String count(WashStatus status) =>
            '${buses.where((bus) => bus.status == status).length}';

        final enteredToday = buses.where((bus) => bus.date == kToday).length;

        return DashboardScaffold(
          greeting: 'Halo, $_firstName',
          subtitle: 'Pantau absensi, riwayat, dan operasional seluruh cabang.',
          onRefresh: _refresh,
          children: [
            StatGrid(
              items: [
                StatCard(
                  number: '$enteredToday',
                  title: 'Bus Masuk',
                  icon: Icons.directions_bus,
                  color: Colors.blue,
                ),
                StatCard(
                  number: count(WashStatus.dalamPengerjaan),
                  title: 'Dikerjakan',
                  icon: Icons.autorenew,
                  color: Colors.orange,
                ),
                StatCard(
                  number: count(WashStatus.menungguPemeriksaan),
                  title: 'Perlu Diperiksa',
                  icon: Icons.fact_check_outlined,
                  color: Colors.purple,
                ),
                StatCard(
                  number: count(WashStatus.selesai),
                  title: 'Selesai',
                  icon: Icons.check_circle_outline,
                  color: Colors.green,
                ),
                StatCard(
                  number: count(WashStatus.unitKeluar),
                  title: 'Unit Keluar',
                  icon: Icons.exit_to_app,
                  color: Colors.blue,
                ),
              ],
            ),
            const SizedBox(height: 14),
            EntryCard(
              title: 'Absensi',
              subtitle: 'Lihat absensi semua cabang per tanggal',
              icon: Icons.fact_check_outlined,
              onTap: () => _open(const OwnerAttendancePage(allBranches: true)),
            ),
            const SizedBox(height: 12),
            EntryCard(
              title: 'Riwayat Pencucian',
              subtitle: 'Seluruh pekerjaan cuci dari semua cabang',
              icon: Icons.history,
              iconColor: Colors.blue,
              onTap: () => _open(const WashHistoryPage()),
            ),
            const SizedBox(height: 28),
            const Text(
              'Operasional Hari Ini',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text(
              'Semua lokasi',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            LoadNotice(
              loading: _appData.loading,
              loaded: _appData.loaded,
              error: _appData.error,
              onRetry: _refresh,
            ),
            if (_appData.loaded || buses.isNotEmpty)
              OperationalBusList(buses: buses, showBranch: true),
          ],
        );
      },
    );
  }
}
