import 'package:flutter/material.dart';
import '../models/bus_wash.dart';
import '../theme/app_theme.dart';

/// Alur status cuci bus dalam lima titik, mengikuti status mtrans:
/// Masuk → Dicuci → Ceklis → Siap → Keluar.
///
/// Tiap titik berada di tengah kolomnya, dan label diletakkan tepat di bawah
/// titik yang bersangkutan supaya keduanya sejajar.
class WashStatusStepper extends StatelessWidget {
  const WashStatusStepper({super.key, required this.status});

  final WashStatus status;

  static const List<String> _labels = [
    'Masuk',
    'Dicuci',
    'Ceklis',
    'Siap',
    'Keluar',
  ];

  static const Color _active = Color(0xFF2D9CDB);
  static const double _dotSize = 18;

  @override
  Widget build(BuildContext context) {
    final current = status.stepIndex;
    final last = _labels.length - 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = constraints.maxWidth / _labels.length;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: _dotSize,
              child: Stack(
                children: [
                  // Garis penghubung antar titik, tiap segmen diwarnai sendiri.
                  Positioned(
                    left: cell / 2,
                    right: cell / 2,
                    top: (_dotSize - 2) / 2,
                    height: 2,
                    child: Row(
                      children: [
                        for (var i = 0; i < last; i++)
                          Expanded(
                            child: Container(
                              height: 2,
                              color: current > i ? _active : AppColors.border,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Positioned.fill(
                    child: Row(
                      children: [
                        for (var i = 0; i <= last; i++)
                          Expanded(
                            child: Center(
                              child: _StepDot(
                                done: i < current,
                                active: i == current,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i <= last; i++)
                  Expanded(
                    child: Text(
                      _labels[i],
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: i == current
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: i <= current
                            ? _active
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _StepDot extends StatelessWidget {
  const _StepDot({required this.done, required this.active});

  final bool done;
  final bool active;

  @override
  Widget build(BuildContext context) {
    if (active) {
      return Container(
        width: WashStatusStepper._dotSize,
        height: WashStatusStepper._dotSize,
        decoration: const BoxDecoration(
          color: WashStatusStepper._active,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
      );
    }

    if (done) {
      return Container(
        width: WashStatusStepper._dotSize,
        height: WashStatusStepper._dotSize,
        decoration: const BoxDecoration(
          color: WashStatusStepper._active,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.check, size: 11, color: Colors.white),
      );
    }

    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: const Color(0xFF9E9E9E), width: 1.5),
      ),
    );
  }
}
