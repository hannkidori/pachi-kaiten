import 'package:flutter/material.dart';

import '../../logic/rotation_calc.dart';
import '../../models/trace.dart';
import '../../services/app_services.dart';
import '../../theme/app_theme.dart';
import '../../util/format.dart';
import '../measurement/rotation_chart.dart';
import '../widgets/app_back_button.dart';
import '../widgets/border_diff_pill.dart';

/// 履歴の詳細。1 回の計測を振り返る画面。
///
/// 一覧の行に収まらない内訳(消化額・大当り回数・投資と回収)と、
/// 「千円ごとの回転」をすべて見せる。グラフは横に流れるので、下に全区間の
/// 数字を並べて、スクロールしなくても一目で追えるようにする。
/// 編集はできない。削除だけここから行う(一覧の行タップで即削除にはしない)。
///
/// 削除したら true を返す(一覧が読み直す)。
class HistoryDetailScreen extends StatefulWidget {
  final AppServices services;
  final Trace trace;
  const HistoryDetailScreen(
      {super.key, required this.services, required this.trace});

  @override
  State<HistoryDetailScreen> createState() => _HistoryDetailScreenState();
}

class _HistoryDetailScreenState extends State<HistoryDetailScreen> {
  AppServices get s => widget.services;
  Trace get t => widget.trace;

  /// 元の計測から組み立てた統計。元をたどれない履歴は null のまま。
  RotationStats? _stats;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    RotationStats? stats;
    final sid = t.sessionId;
    if (sid != null) {
      final entries = await s.entries.bySession(sid);
      final st = computeStats(entries: entries, border: t.border ?? 0);
      if (st.segments.isNotEmpty) stats = st;
    }
    if (!mounted) return;
    setState(() {
      _stats = stats;
      _loading = false;
    });
  }

  Future<void> _delete() async {
    final ok = await showDeleteTraceSheet(context);
    if (ok != true || t.id == null) return;
    await s.traces.delete(t.id!);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 20, 4),
              child: Row(
                children: [
                  const AppBackButton(),
                  Text('履歴',
                      style: AppTheme.sans(size: 16, weight: FontWeight.w700)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                children: [
                  _heading(),
                  const SizedBox(height: 22),
                  _rate(),
                  const SizedBox(height: 26),
                  _facts(),
                  const SizedBox(height: 28),
                  _sectionLabel('千円ごとの回転'),
                  const SizedBox(height: 12),
                  _breakdown(),
                  const SizedBox(height: 36),
                  _deleteButton(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 見出し(日付 + 機種名) ----------
  Widget _heading() {
    final quick = t.machineName == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(fmtLongDate(t.date),
            style: AppTheme.mono(size: 12, color: AppColors.muted)),
        const SizedBox(height: 4),
        Text(t.machineName ?? '機種なし',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.sans(
                size: 17,
                weight: FontWeight.w700,
                color: quick ? AppColors.muted : AppColors.text)),
      ],
    );
  }

  // ---------- 回転率(主役) + ボーダー比 ----------
  Widget _rate() {
    final border = t.border;
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(t.rotationRate == null ? '--' : fmtRate(t.rotationRate),
                  style: AppTheme.mono(
                      size: 64,
                      weight: FontWeight.w700,
                      height: 1,
                      letterSpacing: -0.03 * 64)),
              const SizedBox(width: 8),
              Text('回/k',
                  style: AppTheme.mono(size: 14, color: AppColors.muted)),
            ],
          ),
        ),
        if (border != null) ...[
          const SizedBox(height: 12),
          BorderDiffPill(diff: t.borderDiff, border: border),
        ],
      ],
    );
  }

  // ---------- 内訳 ----------
  Widget _facts() {
    final pl = t.plYen;
    return Column(
      children: [
        _fact('総回転', '${t.totalRotations}回転'),
        _fact('消化', '${fmtYen(t.consumedYen)}分'),
        _fact('大当り', '${t.bonusCount}回'),
        if (pl == null)
          _fact('収支', '記録なし', dim: true)
        else ...[
          _fact('投資', fmtYen(t.investYen!)),
          _fact('回収', fmtYen(t.recoveryYen!)),
          _fact('収支', fmtYenSigned(pl),
              color: pl >= 0 ? AppColors.up : AppColors.down),
        ],
      ],
    );
  }

  Widget _fact(String label, String value, {Color? color, bool dim = false}) {
    return Container(
      height: 44,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.hairFaint)),
      ),
      child: Row(
        children: [
          Text(label, style: AppTheme.sans(size: 13, color: AppColors.muted)),
          const Spacer(),
          Text(value,
              style: dim
                  ? AppTheme.sans(size: 13, color: AppColors.mutedDark)
                  : AppTheme.mono(
                      size: 15,
                      weight: FontWeight.w600,
                      color: color ?? AppColors.textStrong)),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Text(text,
        style: AppTheme.sans(
            size: 11, color: AppColors.mutedDark, letterSpacing: 0.15 * 11));
  }

  // ---------- 千円ごとの回転(グラフ + 全区間の数字) ----------
  Widget _breakdown() {
    if (_loading) return const SizedBox(height: 40);
    final st = _stats;
    if (st == null) {
      // v1.3 以前の履歴のうち、元の計測と結び付けられなかったもの。
      return Text('この記録には千円ごとの内訳が残っていません',
          style: AppTheme.sans(size: 12.5, color: AppColors.mutedDark));
    }
    final data = st.chartData;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: RotationChart.maxTotal,
          child: RotationChart(stats: st, highlightLatest: false),
        ),
        const SizedBox(height: 18),
        _grid(data, st),
        const SizedBox(height: 10),
        Text(_legend(data, st),
            style: AppTheme.sans(
                size: 10.5, color: AppColors.mutedDark, height: 1.6)),
      ],
    );
  }

  String _legend(ChartData data, RotationStats st) {
    final parts = <String>[
      if (st.hasBorder) '緑はボーダー以上、赤は未満',
      if (data.markers.isNotEmpty) '★ は大当り',
      if (data.bars.any((b) => !b.complete)) '薄い数字は500円分',
    ];
    return parts.join(' ・ ');
  }

  /// 全区間の数字を、打った順に左上から並べる。大当りは ★ のマスとして挟む。
  Widget _grid(ChartData data, RotationStats st) {
    const cols = 6;
    const gap = 6.0;
    return LayoutBuilder(builder: (context, constraints) {
      final w = (constraints.maxWidth - gap * (cols - 1)) / cols;
      final cells = <Widget>[];
      for (var p = 0; p <= data.bars.length; p++) {
        for (final m in data.markers) {
          if (m == p) cells.add(_hitCell(w));
        }
        if (p < data.bars.length) {
          cells.add(_barCell(w, p + 1, data.bars[p], st));
        }
      }
      return Wrap(spacing: gap, runSpacing: gap, children: cells);
    });
  }

  Widget _barCell(double w, int no, ChartBar b, RotationStats st) {
    final Color color;
    if (!b.complete) {
      color = AppColors.mutedDark;
    } else if (!st.hasBorder) {
      color = AppColors.textStrong;
    } else {
      color = b.rotations < st.border ? AppColors.down : AppColors.up;
    }
    return Container(
      width: w,
      height: 46,
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.hair),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 5,
            top: 3,
            child: Text('$no',
                style: AppTheme.mono(size: 8.5, color: AppColors.faint)),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 7),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('${b.rotations}',
                    style: AppTheme.mono(
                        size: 15, weight: FontWeight.w600, color: color)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hitCell(double w) {
    return Container(
      width: w,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.hitBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text('★', style: AppTheme.sans(size: 13, color: AppColors.hit)),
    );
  }

  // ---------- 削除 ----------
  Widget _deleteButton() {
    return Center(
      child: GestureDetector(
        onTap: _delete,
        behavior: HitTestBehavior.opaque,
        // alignment を持たせると Container が横いっぱいに伸びるため付けない
        // (うっかり触れる面積を広げない。文字の幅 + 余白だけの小さなボタンにする)。
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.downBorder),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Center(
            widthFactor: 1,
            child: Text('この履歴を削除',
                style: AppTheme.sans(size: 13, color: AppColors.down)),
          ),
        ),
      ),
    );
  }
}

/// 削除の確認シート。削除するなら true。
Future<bool?> showDeleteTraceSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0xC2060810),
    builder: (context) => Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: Color(0x1FFFFFFF))),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      padding: EdgeInsets.fromLTRB(20, 20, 20, sheetBottomPadding(context, 24)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('この履歴を削除しますか',
              style: AppTheme.sans(size: 14, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('削除した履歴は元に戻せません',
              style: AppTheme.sans(size: 12, color: AppColors.muted)),
          const SizedBox(height: 18),
          GestureDetector(
            onTap: () => Navigator.pop(context, true),
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.graphDown,
                border: Border.all(color: AppColors.downBorder),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text('削除する',
                  style: AppTheme.sans(
                      size: 15, weight: FontWeight.w700, color: AppColors.down)),
            ),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => Navigator.pop(context, false),
            child: Container(
              height: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text('キャンセル',
                  style:
                      AppTheme.sans(size: 13.5, color: AppColors.textStrong)),
            ),
          ),
        ],
      ),
    ),
  );
}
