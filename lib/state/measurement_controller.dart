import 'dart:async';

import 'package:flutter/foundation.dart';

import '../logic/anomaly.dart';
import '../logic/rotation_calc.dart';
import '../logic/session_service.dart';
import '../models/entry.dart';
import '../models/machine.dart';
import '../models/session.dart';
import '../repositories/settings_repository.dart' show normalizeAddUnit;

/// 異常確認シートの内容。
class ConfirmPrompt {
  final int prev;
  final int next;
  final int delta;
  final AnomalyKind kind;
  const ConfirmPrompt(this.prev, this.next, this.delta, this.kind);

  /// 「このまま確定」を選べるか。
  ///
  /// 前回以下の数字(差分 0 以下)は確定させない。台のカウンタは減らないので、
  /// 通すと負の回転が 1 単位ぶんの消化として記録され、総回転と回転率が壊れる。
  /// カウンタが戻るのは大当りのときだけで、その入力は「★ 大当り」から行う。
  bool get canForce => kind != AnomalyKind.negative;
}

/// 直前のコミットで起きたこと(画面のフィードバック演出用)。
enum CommitFeedback { none, commit, rebase }

/// 計測画面の状態。DB(SessionService)を唯一の真実とし、[entries] はその
/// 読み出しキャッシュ。決定・大当り・戻すは即時に DB へ反映してから再読込する。
///
/// 現金/持ち玉の区別は持たない。決定は常に「1 単位(1000/500円分)消化」の申告。
class MeasurementController extends ChangeNotifier {
  final SessionService service;
  Session session;
  final Machine? machine; // null=クイック計測(機種を選ばず計測)

  List<Entry> _entries = const [];
  String _typed = '';
  int _unit; // 加算単位(円): 1000 / 500
  bool _hit = false; // 大当り復帰値の入力中
  bool _error = false; // 入力枠の赤シェイク
  ConfirmPrompt? _confirm;

  // ---- フィードバック用の一過性状態 ----
  int _feedbackTick = 0; // コミットのたびに増える(画面が変化を検知する)
  CommitFeedback _lastFeedback = CommitFeedback.none;

  /// DB 書き込み中フラグ。決定の二度押しで同じ入力が 2 回書き込まれ、回転は
  /// 増えないのに消化額だけ倍になる(= 回転率が半減する)のを防ぐ。
  bool _busy = false;

  /// 入力エラー表示を戻すタイマー。dispose 後に発火して破棄済みの
  /// notifyListeners を呼ばないよう、必ず cancel する。
  Timer? _errorTimer;
  bool _disposed = false;

  MeasurementController({
    required this.service,
    required this.session,
    required this.machine,
  })  // 2000 で始めた計測の続きも 1000 から(記録済みの決定はそのまま残る)。
      : _unit = normalizeAddUnit(session.addUnit);

  @override
  void dispose() {
    _disposed = true;
    _errorTimer?.cancel();
    super.dispose();
  }

  /// 破棄後は通知しない(非同期処理の完了が dispose を追い越しても安全)。
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ---- 公開状態 ----
  List<Entry> get entries => _entries;
  String get typed => _typed;
  int get unit => _unit;

  /// 単位チップの表示。「+1000」/「+500」。
  String get unitChipLabel => '$_unit';

  /// 決定ボタンのサブ表示。「+1000円」など。
  String get commitSubLabel => '+$_unit円';

  bool get isHit => _hit;
  bool get isError => _error;
  ConfirmPrompt? get confirm => _confirm;

  /// ボーダーがあるか(クイック計測・未登録スロットは false)。
  bool get hasBorder => (machine?.borderFor(session.ballPrice) ?? 0) > 0;

  /// クイック計測(機種を選ばず計測)か。
  bool get isQuick => machine == null;

  /// コミットのたびに増えるシーケンス。画面はこの変化でハプティクス/演出を発火する。
  int get feedbackTick => _feedbackTick;
  CommitFeedback get lastFeedback => _lastFeedback;

  Entry? get _lastEntry => _entries.isEmpty ? null : _entries.last;

  /// 差分計算の起点カウンタ(最後のイベントの counter)。
  int get lastCounter => _lastEntry?.counter ?? 0;

  RotationStats get stats => computeStats(
        entries: _entries,
        border: machine?.borderFor(session.ballPrice) ?? 0,
      );

  /// DB からイベントを読み込む。
  /// 一度でも [load] を通したか(画面側の重複呼び出しを避ける)。
  bool _loaded = false;
  bool get loaded => _loaded;

  Future<void> load() async {
    _loaded = true;
    _entries = await service.entriesOf(session.id!);
    _notify();
  }

  // ---- テンキー ----
  void tapKey(String d) {
    if (d == 'C') {
      _typed = '';
    } else if (d == '⌫') {
      if (_typed.isNotEmpty) _typed = _typed.substring(0, _typed.length - 1);
    } else {
      final next = (_typed + d);
      _typed = next.length > 6 ? next.substring(0, 6) : next;
    }
    _notify();
  }

  void _flagError() {
    _error = true;
    _notify();
    _errorTimer?.cancel();
    _errorTimer = Timer(const Duration(milliseconds: 420), () {
      _error = false;
      _notify();
    });
  }

  // ---- 単位 ----
  void cycleUnit() {
    if (_hit) return;
    _unit = _unit == 500 ? 1000 : 500;
    _notify();
  }

  // ---- 大当り ----
  void startHit() {
    if (_hit) return;
    _hit = true;
    _typed = '';
    _notify();
  }

  void cancelHit() {
    _hit = false;
    _typed = '';
    _notify();
  }

  // ---- 決定 ----
  Future<void> commit() async {
    if (_busy) return; // 二度押しで同じ入力が 2 回書き込まれるのを防ぐ
    if (_typed.isEmpty) {
      _flagError();
      return;
    }
    final n = int.tryParse(_typed);
    if (n == null) {
      _flagError();
      return;
    }

    if (_hit) {
      // 大当りでカウンタが 0 に戻る台があるため 0 は正当な復帰値。負のみ弾く。
      if (n < 0) {
        _flagError();
        return;
      }
      _busy = true;
      try {
        await service.recordRebase(session, counter: n);
        _hit = false;
        _typed = '';
        _lastFeedback = CommitFeedback.rebase;
        _feedbackTick++;
        await load();
      } finally {
        _busy = false;
      }
      return;
    }

    final prev = lastCounter;
    final delta = n - prev;
    final kind = detectAnomaly(diff: delta, addUnit: _unit);
    if (kind != AnomalyKind.none) {
      _confirm = ConfirmPrompt(prev, n, delta, kind);
      _flagError();
      return;
    }
    await _doCommit(n);
  }

  Future<void> _doCommit(int n) async {
    if (_busy) return;
    _busy = true;
    try {
      // 常に 1 単位(_unit 円分)消化として確定する。
      await service.recordCount(session, counter: n, yen: _unit);
      _typed = '';
      _confirm = null;
      _lastFeedback = CommitFeedback.commit;
      _feedbackTick++;
      await load();
    } finally {
      _busy = false;
    }
  }

  /// 異常確認シート: 入力し直す。
  void confirmRetry() {
    _confirm = null;
    _typed = '';
    _notify();
  }

  /// 異常確認シート: このまま確定する(入力値をそのまま追記)。
  /// 多すぎる値(tooHigh)だけが対象。前回以下の値は確定できない。
  Future<void> confirmForce() async {
    final c = _confirm;
    if (c == null || !c.canForce) return;
    await _doCommit(c.next);
  }

  // ---- 1つ戻す ----
  /// 直前の 1 件(決定 or 大当り復帰)を取り消す。
  ///
  /// 大当り復帰を取り消したときは、復帰後の数字の入力に戻す。取り消す理由は
  /// ほぼ「数字の打ち間違い」なので、そのまま打ち直せるようにする(大当り自体を
  /// 無かったことにしたいときは「大当り ×」で抜ければよい)。
  Future<void> undo() async {
    if (_hit || _busy) return; // 戻せるものが無ければ undoLast は no-op
    _busy = true;
    try {
      final removed = await service.undoLast(session.id!);
      if (removed != null) {
        _typed = '';
        _confirm = null;
        if (removed == EntryType.rebase) _hit = true;
        await load();
      }
    } finally {
      _busy = false;
    }
  }
}
