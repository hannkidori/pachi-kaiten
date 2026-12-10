import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../util/format.dart';

/// ボーダー比のピル。「▲ +1.5  ボーダー 18.0」。
///
/// 差分と基準値を 1 本に収める(面は光らせず、枠と文字だけ色を付ける)。
/// 計測画面と履歴の詳細で同じものを使う。
class BorderDiffPill extends StatelessWidget {
  /// 回転率 − ボーダー。まだ回転率が出ていなければ null。
  final double? diff;
  final double border;

  const BorderDiffPill({super.key, required this.diff, required this.border});

  @override
  Widget build(BuildContext context) {
    final d = diff;
    final Color color;
    final Color frame;
    final String arrow;
    if (d == null) {
      color = AppColors.mutedDark;
      frame = AppColors.border;
      arrow = '';
    } else if (d >= 0) {
      color = AppColors.up;
      frame = AppColors.upBorder;
      arrow = '▲ ';
    } else {
      color = AppColors.down;
      frame = AppColors.downBorder;
      arrow = '▼ ';
    }
    // alignment を持たせると Container が親いっぱいに伸びるため付けない。
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        border: Border.all(color: frame),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(d == null ? '--' : '$arrow${fmtDiff(d)}',
              style:
                  AppTheme.mono(size: 13, weight: FontWeight.w700, color: color)),
          const SizedBox(width: 8),
          Text('ボーダー ${border.toStringAsFixed(1)}',
              style: AppTheme.mono(size: 13, color: AppColors.muted)),
        ],
      ),
    );
  }
}
