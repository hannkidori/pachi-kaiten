import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// 画面左上の「戻る」。全画面で同じ見た目・同じ位置にする。
///
/// 見えるのは「‹」だけだが、押せる範囲は広く取る(文字だけを的にすると片手では
/// 押しにくい)。[edgePadding] は記号の左に空ける幅で、そこも押せる範囲に含む。
/// 既定の 20 は「画面の左端にそのまま置く」前提(記号が本文の左端と揃う)。
/// すでに左余白のある場所に置くときは 0 を渡す。どちらでも記号の右に続く
/// タイトルは画面左から 56 の位置に揃う。
class AppBackButton extends StatelessWidget {
  final double edgePadding;
  const AppBackButton({super.key, this.edgePadding = 20});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '戻る',
      child: GestureDetector(
        onTap: () => Navigator.of(context).maybePop(),
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: edgePadding + 36,
          height: 44,
          padding: EdgeInsets.only(left: edgePadding),
          alignment: Alignment.centerLeft,
          child: const Icon(Icons.arrow_back_ios_new,
              size: 18, color: AppColors.muted),
        ),
      ),
    );
  }
}
