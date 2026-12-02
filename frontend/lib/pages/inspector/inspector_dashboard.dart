import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../widgets/dashboard_scaffold.dart';
import '../../widgets/entry_card.dart';
import '../attendance/owner_attendance_page.dart';
import '../owner/wash_history_page.dart';

/// Beranda Inspector: hanya melihat seluruh absensi dan riwayat pencucian
/// dari semua cabang. Tidak ada aksi tulis apa pun.
class InspectorDashboard extends StatefulWidget {
  const InspectorDashboard({super.key});

  @override
  State<InspectorDashboard> createState() => _InspectorDashboardState();
}

class _InspectorDashboardState extends State<InspectorDashboard> {
  /// Nama depan dari akun yang sedang login; 'Inspector' bila nama kosong.
  String get _firstName {
    final fullName = AuthService.instance.user?.fullName.trim() ?? '';
    if (fullName.isEmpty) return 'Inspector';
    return fullName.split(RegExp(r'\s+')).first;
  }

  Future<void> _refresh() async {
    if (mounted) setState(() {});
  }

  void _open(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return DashboardScaffold(
      greeting: 'Halo, $_firstName',
      subtitle: 'Pantau absensi dan riwayat pencucian seluruh cabang.',
      onRefresh: _refresh,
      children: [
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
      ],
    );
  }
}
