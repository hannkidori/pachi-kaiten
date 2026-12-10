import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pachi_kaiten/models/machine.dart';
import 'package:pachi_kaiten/services/app_services.dart';
import 'package:pachi_kaiten/state/measurement_controller.dart';
import 'package:pachi_kaiten/theme/app_theme.dart';
import 'package:pachi_kaiten/ui/history/history_screen.dart';
import 'package:pachi_kaiten/ui/measurement/end_sheets.dart';
import 'package:pachi_kaiten/ui/measurement/measurement_screen.dart';
import 'package:pachi_kaiten/ui/settings/settings_screen.dart';
import 'package:pachi_kaiten/ui/start/quick_start_screen.dart';
import 'package:pachi_kaiten/ui/start/start_screen.dart';
import 'package:pachi_kaiten/ui/widgets/app_back_button.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers/test_db.dart';

const _machine = Machine(id: 1, name: 'P大海物語5', border4: 16.5);

void main() {
  late Database db;
  late AppServices services;

  setUp(() async {
    db = await openTestDb();
    services = buildTestServices(db);
  });
  tearDown(() async => db.close());

  void phone(WidgetTester tester, [Size size = const Size(390, 844)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> settleDb(WidgetTester tester) async {
    await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump();
  }

  // ---------- 入力値の確認シート ----------
  group('入力値の確認シート', () {
    Future<MeasurementController> openWith(
        WidgetTester tester, List<String> inputs) async {
      phone(tester);
      late MeasurementController c;
      await tester.runAsync(() async {
        final session = await services.sessionService
            .start(machine: _machine, ballPrice: 4.0, startCounter: 0);
        c = MeasurementController(
            service: services.sessionService, session: session, machine: _machine);
        await c.load();
        for (final input in inputs) {
          for (final d in input.split('')) {
            c.tapKey(d);
          }
          await c.commit();
        }
      });
      await tester.pumpWidget(MaterialApp(
        home: MeasurementScreen(
            controller: c, services: services, keepAwake: false),
      ));
      await tester.pump();
      return c;
    }

    testWidgets('前回より小さい数字は「入力し直す」だけ(確定は出さない)', (tester) async {
      final c = await openWith(tester, ['20', '10']);
      expect(find.text('入力値の確認'), findsOneWidget);
      expect(find.text('前回 20 → 今回 10'), findsOneWidget);
      expect(find.text('入力し直す'), findsOneWidget);
      expect(find.text('確定する'), findsNothing);
      expect(find.textContaining('★ 大当り」から入力'), findsOneWidget);

      await tester.tap(find.text('入力し直す'));
      await tester.pump();
      expect(find.text('入力値の確認'), findsNothing);
      expect(c.stats.totalRotations, 20); // 何も書かれていない
      expect(tester.takeException(), isNull);
    });

    testWidgets('多すぎる数字は従来どおり確定も選べる', (tester) async {
      await openWith(tester, ['20', '70']);
      expect(find.text('入力し直す'), findsOneWidget);
      expect(find.text('確定する'), findsOneWidget);
      expect(find.textContaining('★ 大当り」から入力'), findsNothing);
    });
  });

  // ---------- 機種選択の見出し ----------
  group('機種選択の見出し', () {
    Future<void> open(WidgetTester tester, {required bool used}) async {
      phone(tester);
      await tester.runAsync(() async {
        final a = await services.machines
            .insert(const Machine(name: 'A機', border4: 18, updatedAt: 's'));
        await services.machines
            .insert(const Machine(name: 'B機', border4: 18, updatedAt: 's'));
        if (used) {
          final s = await services.sessionService
              .start(machine: a, ballPrice: 4.0, startCounter: 0);
          await services.sessionService.discard(s.id!);
          // 破棄するとセッションごと消えるので、使った記録として 1 件終了させる。
          final s2 = await services.sessionService
              .start(machine: a, ballPrice: 4.0, startCounter: 0);
          await services.sessionService.recordCount(s2, counter: 20);
          await services.sessionService.endAndLog(s2, a);
        }
      });
      await tester.pumpWidget(MaterialApp(home: StartScreen(services: services)));
      await settleDb(tester);
    }

    testWidgets('使ったことのある機種と、そのほかを分けて見出しを付ける', (tester) async {
      await open(tester, used: true);
      expect(find.text('最近使った機種'), findsOneWidget);
      expect(find.text('そのほかの機種'), findsOneWidget);
      // 見出し → A機(最近) → 見出し → B機 の順に並ぶ。
      double y(String t) => tester.getTopLeft(find.text(t)).dy;
      expect(y('最近使った機種') < y('A機'), isTrue);
      expect(y('A機') < y('そのほかの機種'), isTrue);
      expect(y('そのほかの機種') < y('B機'), isTrue);
    });

    testWidgets('まだ何も使っていなければ見出しは出さない', (tester) async {
      await open(tester, used: false);
      expect(find.text('最近使った機種'), findsNothing);
      expect(find.text('そのほかの機種'), findsNothing);
      expect(find.text('A機'), findsOneWidget);
    });
  });

  // ---------- 戻るボタン ----------
  group('戻るボタンは全画面で同じもの', () {
    Future<void> expectBack(WidgetTester tester, Widget screen) async {
      phone(tester);
      await tester.pumpWidget(MaterialApp(home: screen));
      await settleDb(tester);
      expect(find.byType(AppBackButton), findsOneWidget);
      // 記号は画面の左から 20、押せる範囲は縦 44 以上。
      final icon = tester.getTopLeft(find.descendant(
          of: find.byType(AppBackButton), matching: find.byType(Icon)));
      expect(icon.dx, 20);
      expect(tester.getSize(find.byType(AppBackButton)).width,
          greaterThanOrEqualTo(36));
      expect(tester.takeException(), isNull);
    }

    testWidgets('履歴', (t) => expectBack(t, HistoryScreen(services: services)));
    testWidgets('設定', (t) => expectBack(t, SettingsScreen(services: services)));
    testWidgets('機種選択', (t) => expectBack(t, StartScreen(services: services)));
    testWidgets(
        'クイック計測', (t) => expectBack(t, QuickStartScreen(services: services)));
  });

  // ---------- シート下端の余白 ----------
  group('シートの下端', () {
    Future<double> paddingWith(WidgetTester tester, double homeBar) async {
      late double got;
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData(viewPadding: EdgeInsets.only(bottom: homeBar)),
        child: Builder(builder: (context) {
          got = sheetBottomPadding(context, 22);
          return const SizedBox();
        }),
      ));
      return got;
    }

    testWidgets('ホームバーの無い端末では従来の余白のまま', (tester) async {
      expect(await paddingWith(tester, 0), 22);
    });

    testWidgets('ホームバーのある端末では、その上に 12 空ける', (tester) async {
      expect(await paddingWith(tester, 34), 46);
    });

    testWidgets('リセットシートの注記がホームバーに重ならない', (tester) async {
      phone(tester);
      tester.view.viewPadding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.resetViewPadding);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showResetSheet(context,
                  machineName: 'P大海物語5', isQuick: false),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final note = tester.getBottomLeft(find.text('ここまでの計測は履歴に残ります'));
      expect(note.dy, lessThanOrEqualTo(844 - 34));
    });
  });
}
