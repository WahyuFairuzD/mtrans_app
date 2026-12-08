import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/bus_wash.dart';
import '../theme/app_theme.dart';
import 'bus_card.dart';

/// Daftar bus operasional hari ini dengan pagination.
///
/// Dipakai beranda Owner dan Inspector supaya halaman tidak perlu di-scroll
/// panjang. Pergantian halaman dianimasikan (fade + geser halus mengikuti
/// arah navigasi) dan tinggi daftar ikut beranimasi saat jumlah kartu
/// berubah.
class OperationalBusList extends StatefulWidget {
  const OperationalBusList({
    super.key,
    required this.buses,
    this.showBranch = false,
    this.pageSize = 5,
    this.emptyMessage = 'Belum ada data bus hari ini.',
  });

  final List<BusWash> buses;

  /// Tampilkan nama cabang di tiap kartu (saat melihat semua cabang).
  final bool showBranch;
  final int pageSize;
  final String emptyMessage;

  @override
  State<OperationalBusList> createState() => _OperationalBusListState();
}

class _OperationalBusListState extends State<OperationalBusList> {
  static const Duration _duration = Duration(milliseconds: 260);

  int _page = 0;

  /// Arah animasi: 1 = halaman berikutnya, -1 = halaman sebelumnya.
  int _direction = 1;

  String _signatureOf(List<BusWash> buses) =>
      buses.map((bus) => '${bus.id}:${bus.status.apiValue}').join('|');

  @override
  void didUpdateWidget(covariant OperationalBusList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Data berubah (refresh, ganti lokasi, atau status bus): mulai lagi dari
    // halaman pertama supaya nomor halaman tidak menunjuk data yang bergeser.
    if (_signatureOf(oldWidget.buses) != _signatureOf(widget.buses)) {
      _page = 0;
      _direction = 1;
    }
  }

  void _goTo(int page) {
    if (page == _page) return;
    setState(() {
      _direction = page > _page ? 1 : -1;
      _page = page;
    });
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.buses.length;
    if (total == 0) {
      return Padding(
        padding: const EdgeInsets.all(30),
        child: Center(
          child: Text(
            widget.emptyMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }

    final pageCount = (total + widget.pageSize - 1) ~/ widget.pageSize;
    final page = _page.clamp(0, pageCount - 1);
    final start = page * widget.pageSize;
    final end = math.min(start + widget.pageSize, total);
    final direction = _direction;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: _duration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: _duration,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              final offset = Tween<Offset>(
                begin: Offset(0.08 * direction, 0),
                end: Offset.zero,
              ).animate(animation);
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(position: offset, child: child),
              );
            },
            child: Column(
              key: ValueKey<String>('$page:${_signatureOf(widget.buses)}'),
              children: [
                for (final bus in widget.buses.sublist(start, end))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: BusCard(bus: bus, showBranch: widget.showBranch),
                  ),
              ],
            ),
          ),
        ),
        if (pageCount > 1) ...[
          const SizedBox(height: 4),
          _Pager(
            page: page,
            pageCount: pageCount,
            first: start + 1,
            last: end,
            total: total,
            onPageChanged: _goTo,
          ),
        ],
      ],
    );
  }
}

/// Bar navigasi halaman: tombol sebelumnya/berikutnya, nomor halaman yang
/// ikut beranimasi, dan garis kemajuan tipis.
class _Pager extends StatelessWidget {
  const _Pager({
    required this.page,
    required this.pageCount,
    required this.first,
    required this.last,
    required this.total,
    required this.onPageChanged,
  });

  final int page;
  final int pageCount;
  final int first;
  final int last;
  final int total;
  final ValueChanged<int> onPageChanged;

  static const Duration _duration = Duration(milliseconds: 260);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _PagerButton(
                icon: Icons.chevron_left,
                tooltip: 'Halaman sebelumnya',
                onTap: page > 0 ? () => onPageChanged(page - 1) : null,
              ),
              Expanded(
                child: Column(
                  children: [
                    AnimatedSwitcher(
                      duration: _duration,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.35),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: Text(
                        'Halaman ${page + 1} dari $pageCount',
                        key: ValueKey<int>(page),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    AnimatedSwitcher(
                      duration: _duration,
                      child: Text(
                        'Bus $first–$last dari $total',
                        key: ValueKey<String>('$first-$last'),
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _PagerButton(
                icon: Icons.chevron_right,
                tooltip: 'Halaman berikutnya',
                onTap: page < pageCount - 1
                    ? () => onPageChanged(page + 1)
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 4,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Container(color: const Color(0xFFEFEFEF)),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        begin: 0,
                        end: (page + 1) / pageCount,
                      ),
                      duration: _duration,
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) => FractionallySizedBox(
                        widthFactor: value,
                        child: Container(color: AppColors.brand),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PagerButton extends StatelessWidget {
  const _PagerButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;

    return Tooltip(
      message: tooltip,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: enabled ? 1 : 0.3,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: enabled ? const Color(0xFFF4F4F4) : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: IconButton(
            onPressed: onTap,
            icon: Icon(icon, size: 22),
            color: Colors.black87,
          ),
        ),
      ),
    );
  }
}
