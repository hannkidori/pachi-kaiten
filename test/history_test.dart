import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pachi_kaiten/db/database.dart';
import 'package:pachi_kaiten/models/machine.dart';
import 'package:pachi_kaiten/models/session.dart';
import 'package:pachi_kaiten/models/trace.dart';
import 'package:pachi_kaiten/services/app_services.dart';
import 'package:pachi_kaiten/ui/history/history_detail_screen.dart';
import 'package:pachi_kaiten/ui/history/history_screen.dart';
import 'package:pachi_kaiten/ui/home/home_screen.dart';
import 'package:pachi_kaiten/util/format.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers/test_db.dart';

const _machine = Machine(id: 1, name: 'P大海物語5', border4: 18.0);

void main() {
  late Database db;
  late AppServices services;

  setUp(() async {
    db = await openTestDb();
    services = buildTestServices(db);
  });
  tearDown(() async => db.close());

  /// 決定を [counters] の順に打って終了し、履歴を返す。
  Future<Trace> play(
    List<int> counters, {
    Machine? machine = _machine,
    int? rebaseAfter, // この件数の決定のあとに大当り復帰(カウンタ 0)を挟む
    int? invest,
    int? recovery,
  }) async {
    final svc = services.sessionService;
    final Session s =
        await svc.start(machine: machine, ballPrice: 4.0, startCounter: 0);
    for (var i = 0; i < counters.length; i++) {
      if (rebaseAfter == i) await svc.recordRebase(s, counter: 0);
      await svc.recordCount(s, counter: counters[i]);
    }
    return (await svc.endAndLog(s, machine,
        invest: invest, recovery: recovery))!;
  }

  // ---------- 履歴 → 元の計測 ----------
  group('履歴は元の計測をたどれる', () {
    test('終了すると、履歴にセッションの id が入る', () async {
      final t = await play([20, 38]);
      expect(t.sessionId, isNotNull);
      final saved = (await services.traces.allDesc()).single;
      expect(saved.sessionId, t.sessionId);
      // 元のイベントは終了後も残っている(詳細で千円ごとの回転を出せる)。
      expect((await services.entries.bySession(t.sessionId!)).length, 3);
    });

    test('ボーダーと回収額は履歴から逆算できる', () async {
      final t = await play([20, 38], invest: 10000, recovery: 4000);
      expect(t.border, closeTo(18.0, 1e-9)); // 19.0 − (+1.0)
      expect(t.recoveryYen, 4000);
      final quick = await play([20], machine: null);
      expect(quick.border, isNull);
      expect(quick.recoveryYen, isNull);
    });
  });

  group('v8: これまでの履歴を元の計測に結び付ける', () {
    /// v7 までの状態(session_id が空)に戻す。
    Future<void> unlinkAll() => db.update('traces', {'session_id': null});

    test('閉じた直後に書かれた履歴は、そのセッションに結び付く', () async {
      final a = await play([20, 38]);
      final b = await play([15], machine: null);
      await unlinkAll();

      expect(await AppDatabase.linkTracesToSessions(db), 2);
      final rows = await services.traces.allDesc();
      expect(rows.firstWhere((t) => t.id == a.id).sessionId, a.sessionId);
      expect(rows.firstWhere((t) => t.id == b.id).sessionId, b.sessionId);
    });

    test('中身の合わないセッションには結び付けない(取り違えるより空のまま)', () async {
      final a = await play([20, 38]);
      await unlinkAll();
      // 履歴だけ別の数字に書き換える(元のイベントと一致しなくなる)。
      await db.update('traces', {'total_rotations': 999},
          where: 'id = ?', whereArgs: [a.id]);

      expect(await AppDatabase.linkTracesToSessions(db), 0);
      expect((await services.traces.allDesc()).single.sessionId, isNull);
    });

    test('時刻の離れたセッションには結び付けない', () async {
      final a = await play([20, 38]);
      await unlinkAll();
      await db.update('traces', {'created_at': '2099-01-01T00:00:00.000'},
          where: 'id = ?', whereArgs: [a.id]);
      expect(await AppDatabase.linkTracesToSessions(db), 0);
    });

    test('列を足す手順が定義されていて、既存の履歴は消えない', () async {
      expect(AppDatabase.migrations.containsKey(8), isTrue);
      // v7 の traces(session_id なし)を作り直して移行を流す。
      final a = await play([20, 38]);
      await db.execute('ALTER TABLE traces RENAME TO traces_v8');
      await db.execute('''
        CREATE TABLE traces (
          id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL,
          machine_name TEXT, rotation_rate REAL, border_diff REAL,
          total_rotations INTEGER NOT NULL, ev_yen INTEGER,
          consumed_yen INTEGER NOT NULL, bonus_count INTEGER NOT NULL,
          invest_yen INTEGER, pl_yen INTEGER, created_at TEXT NOT NULL)''');
      await db.execute('''
        INSERT INTO traces (id, date, machine_name, rotation_rate, border_diff,
          total_rotations, consumed_yen, bonus_count, created_at)
        SELECT id, date, machine_name, rotation_rate, border_diff,
          total_rotations, consumed_yen, bonus_count, created_at FROM traces_v8''');
      await db.execute('DROP TABLE traces_v8');

      await AppDatabase.migrations[8]!(db);

      final t = (await services.traces.allDesc()).single;
      expect(t.totalRotations, 38); // 履歴そのものは無傷
      expect(t.sessionId, a.sessionId); // たどれるようになった
    });
  });

  // ---------- 画面 ----------
  Future<void> setSize(WidgetTester tester, Size size, {double scale = 1.0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  /// DB(ffi)を読む画面を描く。実時間を少し進めてから 1 フレーム描く。
  Future<void> settleDb(WidgetTester tester) async {
    await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump();
  }

  group('履歴の一覧', () {
    testWidgets('行にボーダーとの差が出て、タップで詳細が開く(削除は聞かない)', (tester) async {
      await setSize(tester, const Size(390, 844));
      await tester.runAsync(() => play([20, 39])); // 19.5 回/k、ボーダー 18.0
      await tester.pumpWidget(MaterialApp(home: HistoryScreen(services: services)));
      await settleDb(tester);

      expect(find.textContaining('19.5回/k +1.5・39回転', findRichText: true),
          findsOneWidget);
      await tester.tap(find.text('P大海物語5'));
      await tester.pumpAndSettle();
      await settleDb(tester);

      // 以前は行タップでいきなり「この履歴を削除しますか」が出ていた。
      expect(find.text('この履歴を削除しますか'), findsNothing);
      expect(find.text('千円ごとの回転'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('機種を選ばない計測は「機種なし」と出る(計測画面と同じ呼び名)', (tester) async {
      await setSize(tester, const Size(390, 844));
      await tester.runAsync(() => play([20], machine: null));
      await tester.pumpWidget(MaterialApp(home: HistoryScreen(services: services)));
      await settleDb(tester);
      expect(find.text('機種なし'), findsOneWidget);
      expect(find.text('計測'), findsNothing);
    });
  });

  group('履歴の詳細', () {
    Future<Trace> open(WidgetTester tester, Future<Trace> Function() make,
        {Size size = const Size(390, 844), double scale = 1.0}) async {
      await setSize(tester, size, scale: scale);
      late Trace t;
      await tester.runAsync(() async => t = await make());
      await tester.pumpWidget(MaterialApp(
          home: HistoryDetailScreen(services: services, trace: t)));
      await settleDb(tester);
      return t;
    }

    testWidgets('千円ごとの回転がすべて並び、内訳も出る', (tester) async {
      final t = await open(
          tester,
          () => play([21, 36, 58, 77],
              rebaseAfter: 2, invest: 10000, recovery: 13000));
      // 区間: 21, 15, (大当り), 58, 19
      expect(find.text(fmtLongDate(t.date)), findsOneWidget);
      expect(find.text('P大海物語5'), findsOneWidget);
      expect(find.text('ボーダー 18.0'), findsOneWidget);
      for (final v in ['21', '15', '58', '19']) {
        expect(find.text(v), findsWidgets, reason: '区間 $v が見える');
      }
      expect(find.text('★'), findsOneWidget); // 大当りの位置
      expect(find.text('113回転'), findsOneWidget);
      expect(find.text('4,000円分'), findsOneWidget);
      expect(find.text('1回'), findsOneWidget);
      expect(find.text('10,000円'), findsOneWidget); // 投資
      expect(find.text('13,000円'), findsOneWidget); // 回収
      expect(find.text('+3,000円'), findsOneWidget); // 収支
      expect(tester.takeException(), isNull);
    });

    testWidgets('収支を入れていない記録は「記録なし」', (tester) async {
      await open(tester, () => play([20, 38]));
      expect(find.text('記録なし'), findsOneWidget);
      expect(find.text('投資'), findsNothing);
    });

    testWidgets('機種なしの記録はボーダー比を出さない', (tester) async {
      await open(tester, () => play([20, 38], machine: null));
      expect(find.text('機種なし'), findsOneWidget);
      expect(find.textContaining('ボーダー'), findsNothing);
      expect(find.text('20'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('元の計測をたどれない古い記録でも開ける', (tester) async {
      await open(tester, () async {
        await play([20, 38]);
        await db.update('traces', {'session_id': null});
        return (await services.traces.allDesc()).single;
      });
      expect(find.text('この記録には千円ごとの内訳が残っていません'), findsOneWidget);
      expect(find.text('38回転'), findsOneWidget); // 内訳以外はそのまま見える
      expect(tester.takeException(), isNull);
    });

    testWidgets('小さい画面・文字 1.3 倍・長い機種名・50 区間でも溢れない', (tester) async {
      const long = Machine(
          id: 2, name: 'Pとても長い機種名のスペシャルエディション甘デジ99バージョン', border4: 18.0);
      await open(
          tester,
          () => play([for (var i = 1; i <= 50; i++) i * 19],
              machine: long, rebaseAfter: 10, invest: 1234567, recovery: 7654321),
          size: const Size(360, 640),
          scale: 1.3);
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pump();
      expect(find.text('この履歴を削除'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('削除は確認してから。消したら一覧に戻って件数が減る', (tester) async {
      await setSize(tester, const Size(390, 844));
      await tester.runAsync(() => play([20, 39]));
      await tester.pumpWidget(MaterialApp(home: HistoryScreen(services: services)));
      await settleDb(tester);
      await tester.tap(find.text('P大海物語5'));
      await tester.pumpAndSettle();
      await settleDb(tester);

      await tester.tap(find.text('この履歴を削除'));
      await tester.pumpAndSettle();
      expect(find.text('この履歴を削除しますか'), findsOneWidget);
      // キャンセルでは消えない。
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(find.text('千円ごとの回転'), findsOneWidget);

      await tester.tap(find.text('この履歴を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      await settleDb(tester);

      expect(find.text('計測を終えると、ここに履歴が残ります'), findsOneWidget);
      late List<Trace> left;
      await tester.runAsync(() async => left = await services.traces.allDesc());
      expect(left, isEmpty);
    });
  });

  // ---------- 終了し忘れた計測 ----------
  group('前の日の計測が残っているとき', () {
    final now = DateTime(2026, 12, 11, 9, 30);
    test('今日の入力なら何も出さない', () {
      expect(staleDateLabel(DateTime(2026, 12, 11, 0, 5), now), isNull);
      expect(staleDateLabel(null, now), isNull);
    });
    test('前の日なら日付を返す', () {
      expect(staleDateLabel(DateTime(2026, 12, 10, 23, 59), now), '12/10');
      expect(staleDateLabel(DateTime(2026, 11, 22, 10, 47), now), '11/22');
    });
    test('年をまたいだら年も付ける', () {
      expect(staleDateLabel(DateTime(2025, 12, 30, 20, 0), now), '2025/12/30');
    });
  });

  test('年つきの日付には曜日が付く', () {
    expect(fmtLongDate('2026-12-11'), '2026/12/11(金)');
    expect(fmtLongDate('2026-07-22'), '2026/7/22(水)');
    expect(fmtLongDate('壊れた値'), '壊れた値');
  });
}
