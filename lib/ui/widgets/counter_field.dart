import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// 打ち始め入力・計測画面で共有するカウンタ入力欄(再設計版)。
///
/// 左2:右8。左は「前回値=参照専用」(枠なし・一段暗い・タップ不能)、右が入力欄(主役)。
/// 「カウンタ」ラベルは持たない。3 状態:
/// - 初回(打ち始め): [prevCounter] が null → 前回「—」。
/// - 通常: [prevCounter] を「前回」として左に表示。
/// - 大当り復帰([rebase] true): 前回値を消しアンバーの文脈表示に切替、入力欄もアンバー。
class CounterField extends StatelessWidget {
  final String typed;
  final int? prevCounter; // null=初回(前回「—」)
  final bool rebase;
  final bool error; // 異常値: 枠を赤に
  final String placeholder;
  final double height;

  /// 点滅カーソルを出すか。同じ画面にシステムキーボードを使う入力欄があり、
  /// そちらにフォーカスがあるときは false(カーソルが 2 つ光らないように)。
  final bool showCursor;

  const CounterField({
    super.key,
    required this.typed,
    this.prevCounter,
    this.rebase = false,
    this.error = false,
    this.placeholder = '台の数字',
    this.height = 58,
    this.showCursor = true,
  });

  @override
  Widget build(BuildContext context) {
    final Color boxBorder = error
        ? const Color(0xCCF06A5D)
        : rebase
            ? const Color(0x8CD9A85C)
            : AppColors.accentBorderSoft;

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 左: 参照専用(枠なし・タップ不能)。
          Expanded(flex: 2, child: _reference()),
          const SizedBox(width: 12),
          // 右: 入力欄(主役)。
          Expanded(
            flex: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.centerRight,
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                border: Border.all(color: boxBorder),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: typed.isEmpty
                          ? Text(placeholder,
                              style: AppTheme.sans(
                                  size: 14, color: AppColors.faint))
                          : Text(displayCounter(typed),
                              style: AppTheme.mono(
                                  size: 30, weight: FontWeight.w700)),
                    ),
                  ),
                  if (showCursor)
                    _Cursor(
                        key: kCounterCursorKey,
                        color: rebase ? AppColors.hit : AppColors.accent),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reference() {
    if (rebase) {
      // 前回値との連続性が切れるため数値は出さず、アンバーの文脈表示に切替。
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('大当り',
              style: AppTheme.sans(
                  size: 9,
                  weight: FontWeight.w600,
                  color: AppColors.hit,
                  letterSpacing: 0.1 * 9)),
          const SizedBox(height: 3),
          Text('復帰後の\n値を入力',
              style: AppTheme.sans(
                  size: 11, color: AppColors.hitText, height: 1.25)),
        ],
      );
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('前回',
            style: AppTheme.sans(
                size: 9, color: AppColors.mutedDark, letterSpacing: 0.16 * 9)),
        const SizedBox(height: 5),
        // 数字は 26px(デザイン準拠)。大きな文字設定でも枠を超えないよう高さを
        // 上限で固定し FittedBox で縮小(通常は縮まない)。
        SizedBox(
          height: 30,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(prevCounter?.toString() ?? '—',
                style: AppTheme.mono(
                    size: 26,
                    weight: FontWeight.w600,
                    height: 1.0,
                    color: prevCounter == null
                        ? AppColors.faint
                        : const Color(0xFFA2ABB4))),
          ),
        ),
      ],
    );
  }
}

/// 入力中の文字列の見せ方。先頭の余分な 0 だけ落とす(「05」→「5」)。
///
/// 入力文字列そのものは変えない(桁数の上限や int への変換結果に影響させない)。
/// 「0」単体は 0 として正当な入力なのでそのまま残す。
String displayCounter(String typed) {
  final trimmed = typed.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  return trimmed.isEmpty ? typed : trimmed;
}

/// カーソルを指す Key(テストから存在を確認するため)。
const Key kCounterCursorKey = ValueKey('counter-cursor');

/// 点滅カーソル(1.1s)。色は状態で切替(通常=ミント / 復帰=アンバー)。
class _Cursor extends StatefulWidget {
  final Color color;
  const _Cursor({super.key, required this.color});

  @override
  State<_Cursor> createState() => _CursorState();
}

class _CursorState extends State<_Cursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) => Opacity(
        opacity: _ctrl.value < 0.5 ? 1 : 0,
        child: Container(
          width: 2,
          height: 26,
          margin: const EdgeInsets.only(left: 3),
          color: widget.color,
        ),
      ),
    );
  }
}
