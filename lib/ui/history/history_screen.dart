import 'package:flutter/material.dart';

import '../../models/trace.dart';
import '../../services/app_services.dart';
import '../../theme/app_theme.dart';
import '../../util/format.dart';
import '../widgets/app_back_button.dart';
import 'history_detail_screen.dart';

/// 履歴。セッション終了時に自動保存された 1 行レコードの時系列リスト(新しい順)。
/// 集計・フィルタ・編集はなし。行タップで詳細(千円ごとの回転・内訳)を開く。
/// 削除は詳細から行う(行タップで即「削除しますか」にすると誤って消しやすい)。
class HistoryScreen extends StatefulWidget {
  final AppServices services;
  const HistoryScreen({super.key, required this.services});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  AppServices get s => widget.services;
  List<Trace> _traces = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final traces = await s.traces.allDesc();
    if (!mounted) return;
    setState(() {
      _traces = traces;
      _loading = false;
    });
  }

  /// 詳細を開く。詳細で削除されたら(true が返る)一覧を読み直す。
  Future<void> _openDetail(Trace t) async {
    final deleted = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => HistoryDetailScreen(services: s, trace: t),
    ));
    if (deleted == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _topBar(),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _traces.isEmpty
                      ? _empty()
                      : _list(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 20, 12),
      child: Row(
        children: [
          const AppBackButton(),
          Text('履歴', style: AppTheme.sans(size: 16, weight: FontWeight.w700)),
          const Spacer(),
          if (_traces.isNotEmpty)
            Text('${_traces.length}件',
                style: AppTheme.mono(size: 11, color: AppColors.faint)),
        ],
      ),
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Text('計測を終えると、ここに履歴が残ります',
            textAlign: TextAlign.center,
            style: AppTheme.sans(size: 13, color: AppColors.mutedDark)),
      ),
    );
  }

  /// 月ラベルを挟みつつ履歴行を並べる。
  Widget _list() {
    final items = <Widget>[];
    String? lastMonth;
    for (final t in _traces) {
      final month = t.date.length >= 7 ? t.date.substring(0, 7) : t.date;
      if (month != lastMonth) {
        lastMonth = month;
        items.add(_monthLabel(month));
      }
      items.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _traceRow(t),
      ));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: items,
    );
  }

  /// 月ラベル `2026.07`。
  Widget _monthLabel(String yyyyMm) {
    final label = yyyyMm.length >= 7
        ? '${yyyyMm.substring(0, 4)}.${yyyyMm.substring(5, 7)}'
        : yyyyMm;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Text(label,
          style: AppTheme.mono(
              size: 10, color: AppColors.mutedDark, letterSpacing: 0.2 * 10)),
    );
  }

  Widget _traceRow(Trace t) {
    final isQuick = t.machineName == null;
    final diff = t.borderDiff;
    return GestureDetector(
      onTap: () => _openDetail(t),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 12, 10, 12),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1 段目: 日付 + 機種名。
                  Row(
                    children: [
                      Text(fmtShortDate(t.date),
                          style:
                              AppTheme.mono(size: 13, color: AppColors.muted)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(t.machineName ?? '機種なし',
                            style: AppTheme.sans(
                                size: 13,
                                weight: FontWeight.w500,
                                color:
                                    isQuick ? AppColors.muted : AppColors.text),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  // 2 段目: 回転率(主役)・ボーダー差・回転・収支。
                  // 文字を大きくする設定でも 1 行に収める(折り返さない)。
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(
                            text: '${fmtRate(t.rotationRate)}回/k',
                            style: AppTheme.mono(
                                size: 14,
                                weight: FontWeight.w600,
                                color: AppColors.text)),
                        // ボーダーとの差。どの台が良かったかを一覧で見比べられる。
                        if (diff != null)
                          TextSpan(
                              text: ' ${fmtDiff(diff)}',
                              style: AppTheme.mono(
                                  size: 12,
                                  weight: FontWeight.w600,
                                  color: diff >= 0
                                      ? AppColors.up
                                      : AppColors.down)),
                        TextSpan(
                            text: '・${t.totalRotations}回転',
                            style: AppTheme.mono(
                                size: 12, color: AppColors.muted)),
                        if (t.plYen != null)
                          TextSpan(
                            text: '・${fmtSignedNum(t.plYen!)}円',
                            style: AppTheme.mono(
                                size: 12,
                                weight: FontWeight.w600,
                                color: t.plYen! >= 0
                                    ? AppColors.up
                                    : AppColors.down),
                          ),
                      ]),
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ],
              ),
            ),
            // 行をタップすると詳細が開くことを示す。
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right, size: 18, color: AppColors.faint),
          ],
        ),
      ),
    );
  }
}
