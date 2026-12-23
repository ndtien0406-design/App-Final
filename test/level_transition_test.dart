// Chuyển màn: cửa saloon + tấm truy nã, thẻ giới thiệu, bảng kết quả.
// Test này giữ thời lượng THẬT (Motion.slowdown = 1) để kiểm số mili giây,
// đồng thời xuất filmstrip PNG vào docs/previews/transitions/ để xem bằng mắt.
@Tags(['widget'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/ui/theme/motion.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'package:xuong_cau_flutter/ui/views/result_panel.dart';

import 'support/transition_rig.dart';
import 'support/test_env.dart';

final _dir = previewDir('transitions').path;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => Motion.slowdown.value = 1.0);

  group('cửa saloon vào màn (thời lượng thật)', () {
    testWidgets('Màn 1: khép 800ms, giữ tấm truy nã ≥1500ms, mở 900ms', (
      tester,
    ) async {
      final rig = await TransitionRig.start(tester);
      final game = rig.game;
      game.play(Levels.all.first);
      await tester.pump();
      expect(game.levelEntry, isNotNull);
      expect(
        game.screen,
        isNot(AppScreen.play),
        reason: 'chưa nạp màn khi cửa đang mở',
      );

      // Cửa đang khép: ở 400ms chưa được nạp màn.
      await pumpMs(tester, 400);
      expect(game.screen, isNot(AppScreen.play));
      // Sau 800ms cửa đã khép: màn mới được nạp, tấm truy nã hiện.
      await pumpMs(tester, 500);
      expect(game.screen, AppScreen.play);
      expect(find.text('TRUY NÃ · NHIỆM VỤ'), findsOneWidget);
      expect(find.text('NHIỆM VỤ MỚI'), findsNothing, reason: 'dấu chưa đóng');
      await pumpMs(tester, 700);
      expect(find.text('NHIỆM VỤ MỚI'), findsOneWidget);

      // Vẫn còn cửa đóng sau ~1,5s kể từ khi tấm truy nã hiện.
      await pumpMs(tester, 1000);
      expect(game.levelEntry, isNotNull, reason: 'phải giữ cửa đóng ≥1500ms');
      expect(find.text('Chạm để vào'), findsOneWidget);
      // Tổng thời gian chuyển ≥ 800 + 350 + 1500 + 900 = 3550ms.
      await pumpMs(tester, 700);
      expect(game.levelEntry, isNotNull, reason: 'cửa vẫn đang mở dần');
      await pumpMs(tester, 800);
      expect(game.levelEntry, isNull);
    });

    testWidgets('chạm bất kỳ sau 600ms: mở cửa ngay; chạm sớm thì không', (
      tester,
    ) async {
      final rig = await TransitionRig.start(tester);
      final game = rig.game;
      game.play(Levels.all.first);
      await pumpMs(tester, 1300); // cửa đã khép, tấm truy nã bắt đầu hiện
      expect(find.text('TRUY NÃ · NHIỆM VỤ'), findsOneWidget);
      await tester.tapAt(const Offset(450, 200));
      await pumpMs(tester, 200);
      expect(find.text('Chạm để vào'), findsNothing);
      // vẫn đang giữ vì mới ~250ms
      await pumpMs(tester, 900);
      await tester.tapAt(const Offset(450, 200));
      await pumpMs(tester, 1000); // 900ms mở cửa + dư
      expect(game.levelEntry, isNull, reason: 'chạm đã bỏ qua phần giữ');
      expect(find.text('TRUY NÃ · NHIỆM VỤ'), findsNothing);
    });

    testWidgets('mở lại màn chưa qua: bỏ truy nã và lời dẫn', (tester) async {
      final rig = await TransitionRig.start(tester);
      final game = rig.game;
      game.play(Levels.all.first);
      await pumpMs(tester, 4000);
      expect(game.levelEntry, isNull);
      expect(game.firstVisit, isTrue);

      game.play(Levels.all.first);
      await pumpMs(tester, 440);
      expect(find.text('TRUY NÃ · NHIỆM VỤ'), findsNothing);
      await pumpMs(tester, 350);
      expect(game.levelEntry, isNull);
      expect(game.firstVisit, isFalse);
      expect(game.intro, isFalse);
      expect(find.byKey(const ValueKey('level-story')), findsNothing);
    });

    testWidgets('bấm liên tục vào màn khác không gây lỗi, không rò', (
      tester,
    ) async {
      final rig = await TransitionRig.start(tester);
      final game = rig.game;
      game.play(Levels.all[0]);
      game.play(Levels.all[1]); // bị bỏ qua vì đang chuyển
      await pumpMs(tester, 1000);
      game.play(Levels.all[2]);
      await tester.pump(const Duration(seconds: 6));
      await pumpMs(tester, 6000);
      expect(game.levelEntry, isNull);
      expect(game.level.id, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('filmstrip', () {
    testWidgets('vào Màn 1 (lần đầu): khép → truy nã → mở', (tester) async {
      final rig = await TransitionRig.start(tester);
      rig.game.play(Levels.all.firstWhere((l) => l.id == 1));
      await tester.pump();
      final shots = await rig.filmstrip(
        tester,
        '$_dir/level_1_enter.png',
        endMs: 3700,
      );
      await rig.savePng(tester, '$_dir/level_1_poster.png', shots[5]);
      await pumpMs(tester, 1500);
      expect(rig.game.levelEntry, isNull);
    });

    testWidgets('vào Màn 10', (tester) async {
      final rig = await TransitionRig.start(tester);
      rig.game.play(Levels.all.firstWhere((l) => l.id == 10));
      await tester.pump();
      await rig.filmstrip(tester, '$_dir/level_10_enter.png', endMs: 3700);
      await pumpMs(tester, 1500);
      expect(rig.game.levelEntry, isNull);
    });
  });

  group('thẻ giới thiệu + bảng kết quả', () {
    Future<TransitionRig> enter(
      WidgetTester tester,
      int id, {
      bool intro = false,
    }) async {
      // Vào màn + chạy thử bằng nhịp nhanh (không phải thứ cần đo ở đây).
      Motion.slowdown.value = 0.01;
      final rig = await TransitionRig.start(tester);
      rig.game.play(Levels.all.firstWhere((l) => l.id == id), showIntro: intro);
      await pumpMs(tester, 4800, stepMs: 50);
      expect(rig.game.levelEntry, isNull);
      expect(rig.game.screen, AppScreen.play);
      return rig;
    }

    Future<void> runUntilOutcome(
      WidgetTester tester,
      GameViewModel g,
      List<Beam> beams,
    ) async {
      g.tutorial.skip();
      g.loadPreset(beams, 'mẫu');
      await pumpMs(tester, 200, stepMs: 50);
      g.runTest();
      await pumpMs(tester, 1500, stepMs: 100);
      for (var i = 0; i < 700 && g.outcome == null; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }
      expect(g.outcome, isNotNull);
      Motion.slowdown.value = 1.0; // bảng kết quả chạy thời lượng thật
    }

    testWidgets('thẻ giới thiệu: mở cuộn khi cửa hé, cuộn lại khi Bắt đầu', (
      tester,
    ) async {
      final rig = await TransitionRig.start(tester);
      final game = rig.game;
      game.play(Levels.all.first); // showIntro mặc định = true
      await pumpMs(tester, 2640);
      expect(game.intro, isTrue);
      expect(
        find.text('Bắt đầu xây').hitTestable(),
        findsNothing,
        reason: 'cửa còn đóng, thẻ chưa hiện',
      );
      final shots = await rig.filmstrip(
        tester,
        '$_dir/intro_card_open.png',
        startMs: 0,
        endMs: 1500,
      );
      expect(shots, hasLength(10));
      expect(find.text('Bắt đầu xây'), findsOneWidget);
      await tester.tap(find.text('Bắt đầu xây'));
      await tester.pump();
      expect(game.intro, isFalse);
      // Thẻ vẫn còn (đang cuộn lại) một lúc: không biến mất đột ngột.
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('Bắt đầu xây'), findsOneWidget);
      await rig.filmstrip(
        tester,
        '$_dir/intro_card_close.png',
        startMs: 0,
        endMs: 270,
      );
      await pumpMs(tester, 300);
      expect(find.text('Bắt đầu xây'), findsNothing);
    });

    testWidgets('kết quả THÀNH CÔNG: dấu, sao lần lượt, đếm tiền, nút cuối', (
      tester,
    ) async {
      final rig = await enter(tester, 1);
      final g = rig.game;
      await runUntilOutcome(tester, g, g.level.presetEvidence!.successful);
      expect(g.outcome!.passed, isTrue);
      // ~720ms trước khi bảng hiện.
      await pumpMs(tester, 760);
      expect(find.text('THÀNH CÔNG'), findsNothing, reason: 'dấu chưa đóng');
      expect(find.text('Màn tiếp theo').hitTestable(), findsNothing);
      await pumpMs(tester, 120);
      // Nút xuất hiện SAU CÙNG: lúc ~0,5s sau khi bảng hiện chưa bấm được.
      await pumpMs(tester, 500);
      expect(find.text('THÀNH CÔNG'), findsOneWidget);
      expect(find.text('Màn tiếp theo').hitTestable(), findsNothing);
      await pumpMs(tester, 2000);
      expect(find.text('Màn tiếp theo').hitTestable(), findsOneWidget);
      expect(find.textContaining('Tiền thưởng'), findsOneWidget);
    });

    testWidgets('kết quả: chạm để bỏ qua hoạt cảnh, hiện ngay đủ', (
      tester,
    ) async {
      final rig = await enter(tester, 1);
      final g = rig.game;
      await runUntilOutcome(tester, g, g.level.presetEvidence!.successful);
      await pumpMs(tester, 1100);
      expect(find.text('Màn tiếp theo').hitTestable(), findsNothing);
      await tester.tapAt(const Offset(450, 120));
      await pumpMs(tester, 40);
      expect(find.text('Màn tiếp theo').hitTestable(), findsOneWidget);
      final bonus = g.level.budget - g.outcome!.cost;
      expect(find.text('Tiền thưởng \$$bonus'), findsOneWidget);
    });

    testWidgets('filmstrip: kết quả thành công', tags: 'preview', (tester) async {
      final rig = await enter(tester, 1);
      final g = rig.game;
      await runUntilOutcome(tester, g, g.level.presetEvidence!.successful);
      // ignore: avoid_print
      print('stars=${g.outcome!.stars}');
      await pumpMs(tester, 640);
      await rig.filmstrip(
        tester,
        '$_dir/result_success.png',
        startMs: 0,
        endMs: 2900,
      );
    });

    testWidgets('filmstrip: kết quả 3 sao (kết quả dựng sẵn)', tags: 'preview', (tester) async {
      Motion.slowdown.value = 0.01;
      final rig = await TransitionRig.start(tester);
      final g = rig.game;
      g.play(Levels.all.first, showIntro: false);
      await pumpMs(tester, 4800, stepMs: 50);
      final level = g.level;
      Motion.slowdown.value = 1.0;
      final outcome = Outcome(
        passed: true,
        stars: 3,
        peakStress: 0.74,
        broken: 0,
        top: const [],
        cost: level.budget - 240,
        record: true,
        reason: null,
        quests: [
          for (var i = 0; i < level.sideQuests.length; i++)
            QuestResult(
              quest: level.sideQuests[i],
              done: i != 1,
              measured: 2.0,
            ),
        ],
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: rig.key,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: ColoredBox(
              color: const Color(0xFF7C93A6),
              child: ResultPanel(game: g, outcome: outcome),
            ),
          ),
        ),
      );
      await rig.filmstrip(
        tester,
        '$_dir/result_success_3stars.png',
        startMs: 60,
        endMs: 2900,
      );
      expect(find.text('Tiền thưởng \$240'), findsOneWidget);
    });

    testWidgets('filmstrip: kết quả thất bại', tags: 'preview', (tester) async {
      final rig = await enter(tester, 1);
      final g = rig.game;
      await runUntilOutcome(
        tester,
        g,
        g.level.presetEvidence!.structuralCollapse!,
      );
      expect(g.outcome!.passed, isFalse);
      await pumpMs(tester, 1140);
      await rig.filmstrip(
        tester,
        '$_dir/result_fail.png',
        startMs: 0,
        endMs: 2300,
      );
      await pumpMs(tester, 600);
      await tester.tap(find.text('Thử lại'));
      await pumpMs(tester, 600);
      expect(g.inOrbit, isFalse);
    });
  });

  test('hằng số nhịp', () {
    expect(Motion.doorsClose.inMilliseconds, 800);
    expect(Motion.posterHold.inMilliseconds, 1500);
    expect(Motion.doorsOpen.inMilliseconds, 900);
    expect(Motion.doorsRevisit.inMilliseconds, 320);
  });
}
