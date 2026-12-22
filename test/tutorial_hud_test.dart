// Hướng dẫn tương tác Màn 1-4, thẻ lời dẫn mở màn, thẻ gợi ý công cụ, HUD xây
// cầu (bảng công cụ, mục tiêu phụ, điều khiển chạy thử, bảng kết quả) trên máy
// Xiaomi ngang 904x406dp. Xuất ảnh 2712x1220 vào docs/previews/ để xem bằng mắt.
@Tags(['widget'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/data/tutorial_store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/ui/theme/western_hud_widgets.dart';
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'package:xuong_cau_flutter/ui/view_models/tutorial_controller.dart';
import 'package:xuong_cau_flutter/scene/build_camera.dart';
import 'package:xuong_cau_flutter/ui/views/build_controls.dart';
import 'package:xuong_cau_flutter/ui/views/view_angle_control.dart';
import 'support/test_env.dart';

void _mockAudioChannels() {
  const channels = [
    MethodChannel('xyz.luan/audioplayers'),
    MethodChannel('xyz.luan/audioplayers.global'),
  ];
  for (final ch in channels) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, (call) async => null);
  }
}

Future<void> _pumpFor(
  WidgetTester tester,
  int totalMs, {
  int stepMs = 50,
}) async {
  await tester.pump();
  for (var elapsed = 0; elapsed < totalMs; elapsed += stepMs) {
    await tester.pump(Duration(milliseconds: stepMs));
  }
}

Finder _chip(String label) =>
    find.byWidgetPredicate((w) => w is WesternChip && w.iconLabel == label);

class _Rig {
  _Rig(this.game, this.key);
  final GameViewModel game;
  final GlobalKey key;

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = previewDir();
      File(
        '${dir.path}/$name.png',
      ).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }
}

Future<_Rig> _enter(
  WidgetTester tester, {
  int level = 1,
  Map<String, Object> prefs = const {},
  bool dismissStory = true,
}) async {
  tester.view.physicalSize = const Size(2712, 1220);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues(prefs);
  _mockAudioChannels();
  final store = await Store.open();
  final sfx = SfxService();
  final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
  addTearDown(game.dispose);
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: XuongCauApp(game: game),
    ),
  );
  await _pumpFor(tester, 700);
  game.play(Levels.all.firstWhere((l) => l.id == level), showIntro: false);
  await _pumpFor(tester, 1800);
  expect(game.screen, AppScreen.play);
  if (dismissStory) {
    await tester.tapAt(const Offset(700, 330));
    await _pumpFor(tester, 600);
  }
  return _Rig(game, key);
}

List<Beam> _roads(GameViewModel g) => [
  for (final b in g.level.presetEvidence!.successful)
    if (b.material.isRoadSurface) b,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TutorialStore', () {
    test('chưa nạp xong: coi như đã xem; nạp xong: nhớ trạng thái', () async {
      SharedPreferences.setMockInitialValues({});
      await Store.current?.close();
      final lazy = TutorialStore();
      expect(lazy.ready, isFalse);
      expect(lazy.levelDone(1), isTrue);
      expect(lazy.tipSeen(ToolTipId.symmetry), isTrue);
      lazy.dispose();
      final store = await Store.open();
      final tutorial = TutorialStore(store: store);
      expect(tutorial.ready, isTrue);
      expect(tutorial.levelDone(1), isFalse);
      tutorial.setLevelDone(1, true);
      tutorial.markTipSeen(ToolTipId.analysis);
      tutorial.railCollapsed = true;
      expect(tutorial.levelDone(1), isTrue);
      expect(tutorial.levelDone(2), isFalse);
      expect(tutorial.tipSeen(ToolTipId.analysis), isTrue);
      expect(tutorial.tipSeen(ToolTipId.symmetry), isFalse);
      expect(tutorial.railCollapsed, isTrue);
      tutorial.setLevelDone(1, false);
      tutorial.railCollapsed = null;
      expect(tutorial.levelDone(1), isFalse);
      expect(tutorial.railCollapsed, isNull);
      tutorial.resetAll();
      expect(tutorial.tipSeen(ToolTipId.analysis), isFalse);
      tutorial.dispose();
      await store.close();
    });

    test('dùng khoá riêng, không ghi đè khoá của Store', () async {
      SharedPreferences.setMockInitialValues({'muted': true});
      final store = await Store.open();
      final t = TutorialStore(store: store);
      t.setLevelDone(3, true);
      expect(store.muted, isTrue);
      expect(store.tutorialSeen('level_3'), isTrue);
      expect(store.setting('tutorial_done_levels'), isNull);
      t.dispose();
      await store.close();
    });
  });

  group('kịch bản hướng dẫn', () {
    test('Màn 1-4 có kịch bản riêng kết thúc bằng Chạy thử', () {
      for (final id in [1, 2, 3, 4]) {
        final level = Levels.all.firstWhere((l) => l.id == id);
        final steps = tutorialStepsFor(level);
        expect(steps.length, greaterThanOrEqualTo(4), reason: 'màn $id');
        expect(steps.last.id, 'run');
        expect(steps.map((s) => s.id).toSet().length, steps.length);
        for (final s in steps) {
          expect(s.text, isNotEmpty);
          expect(s.text.length, lessThanOrEqualTo(52), reason: s.id);
        }
      }
      final l5 = Levels.all.firstWhere((l) => l.id == 5);
      expect(tutorialStepsFor(l5).last.id, 'run');
    });
  });

  testWidgets('lời dẫn mở màn hiện tên màn + story, chạm là ẩn', (
    tester,
  ) async {
    final rig = await _enter(tester, dismissStory: false);
    final g = rig.game;
    expect(find.byKey(const ValueKey('level-story')), findsOneWidget);
    expect(find.text(g.level.story!), findsOneWidget);
    expect(find.text(g.level.title), findsOneWidget);
    // Hướng dẫn chờ thẻ lời dẫn biến mất rồi mới hiện.
    expect(find.byKey(const ValueKey('tutorial-telegram')), findsNothing);
    await rig.shot(tester, 'hud_story_card');
    await tester.tapAt(const Offset(700, 330));
    await _pumpFor(tester, 600);
    expect(find.byKey(const ValueKey('level-story')), findsNothing);
    expect(find.byKey(const ValueKey('tutorial-telegram')), findsOneWidget);
  });

  testWidgets('thẻ lời dẫn tự ẩn sau vài giây', (tester) async {
    await _enter(tester, dismissStory: false);
    expect(find.byKey(const ValueKey('level-story')), findsOneWidget);
    await _pumpFor(tester, 11000, stepMs: 250);
    expect(find.byKey(const ValueKey('level-story')), findsNothing);
  });

  testWidgets('Màn 1: tự chuyển bước khi làm đúng, tới Chạy thử thì xong', (
    tester,
  ) async {
    final rig = await _enter(tester);
    final g = rig.game;
    final t = g.tutorial;
    expect(t.active, isTrue);
    expect(t.step!.id, 'deck-start');
    expect(find.textContaining('THỢ CẢ 1/5'), findsOneWidget);
    expect(t.focus!.action, TutorialAction.drag);
    await rig.shot(tester, 'tutorial_l1_step1_drag');

    // Đặt khúc mặt đường đầu: sang bước 2 sau nhịp khen.
    final roads = _roads(g);
    g.connect(g.point(roads.first.fromId)!, g.point(roads.first.toId)!);
    await _pumpFor(tester, 200);
    expect(t.celebrating, isTrue);
    await _pumpFor(tester, 900);
    expect(t.step!.id, 'deck-finish');
    expect(t.focus, isNotNull);

    // Hoàn tất mặt đường -> chọn gỗ (chỉ vào ô Gỗ ở hòm dụng cụ).
    g.loadPreset(roads, 'mặt đường');
    await _pumpFor(tester, 1000);
    expect(t.step!.id, 'pick-wood');
    expect(t.focus!.spot, 'tray-wood');
    await rig.shot(tester, 'tutorial_l1_step3_pick_wood');
    await tester.tap(find.text('Gỗ'));
    await _pumpFor(tester, 1000);
    expect(g.material, BridgeMaterial.wood);
    expect(t.step!.id, 'supports');
    await rig.shot(tester, 'tutorial_l1_step4_supports');

    g.loadPreset(g.level.presetEvidence!.successful, 'đủ');
    await _pumpFor(tester, 1000);
    expect(t.step!.id, 'run');
    expect(t.focus!.spot, 'run');
    await rig.shot(tester, 'tutorial_l1_step5_run');

    await tester.tap(find.text('Chạy thử'));
    await _pumpFor(tester, 400);
    expect(g.inOrbit, isTrue);
    expect(t.active, isFalse);
    expect(g.tutorialStore.levelDone(1), isTrue);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
  });

  testWidgets('nút Bỏ qua tắt hướng dẫn và nhớ; Xem lại hướng dẫn mở lại', (
    tester,
  ) async {
    final rig = await _enter(tester);
    final g = rig.game;
    await tester.tap(find.text('Bỏ qua'));
    await _pumpFor(tester, 300);
    expect(g.tutorial.active, isFalse);
    expect(g.tutorialStore.levelDone(1), isTrue);
    expect(find.byKey(const ValueKey('tutorial-telegram')), findsNothing);

    // Nút trong menu tạm dừng.
    g.panel = AppPanel.pause;
    await _pumpFor(tester, 400);
    expect(find.text('Xem lại hướng dẫn'), findsOneWidget);
    await rig.shot(tester, 'hud_pause_replay_tutorial');
    await tester.tap(find.text('Xem lại hướng dẫn'));
    await _pumpFor(tester, 600);
    expect(g.panel, isNull);
    expect(g.tutorial.active, isTrue);
    expect(g.tutorial.step!.id, 'deck-start');
    expect(g.tutorialStore.levelDone(1), isFalse);
  });

  testWidgets('đã xem rồi thì mở màn không hiện hướng dẫn nữa', (tester) async {
    final rig = await _enter(
      tester,
      prefs: {
        'tutorial_done_levels': ['1'],
      },
    );
    expect(rig.game.tutorial.active, isFalse);
    expect(find.byKey(const ValueKey('tutorial-telegram')), findsNothing);
  });

  testWidgets('Màn đã qua hoặc Màn 5+ không tự hiện hướng dẫn', (tester) async {
    final rig = await _enter(tester, level: 5);
    expect(rig.game.tutorial.active, isFalse);
    expect(find.byKey(const ValueKey('tutorial-telegram')), findsNothing);
    // Có lời dẫn mở màn cho mọi màn có story.
    expect(rig.game.level.story, isNotNull);
  });

  testWidgets('Màn 3: bước Đối xứng chỉ vào công cụ và buộc mở bảng', (
    tester,
  ) async {
    final rig = await _enter(tester, level: 3);
    final g = rig.game;
    g.tutorialStore.railCollapsed = true;
    await _pumpFor(tester, 200);
    g.loadPreset(_roads(g), 'mặt đường');
    await _pumpFor(tester, 1200);
    expect(g.tutorial.step!.id, 'symmetry');
    expect(g.tutorial.wantsRail, isTrue);
    expect(_chip('Đối xứng'), findsOneWidget, reason: 'bảng bị buộc mở');
    await rig.shot(tester, 'tutorial_l3_symmetry');
    await tester.tap(_chip('Đối xứng'));
    await _pumpFor(tester, 1000);
    expect(g.symmetry, isTrue);
    expect(g.tutorial.step!.id, 'pick-cable');
    // Lần đầu bật Đối xứng cũng hiện thẻ gợi ý.
    expect(find.byKey(const ValueKey('tool-tip-card')), findsOneWidget);
  });

  testWidgets('Màn 2: bước Góc nhìn rồi "kéo khớp" có nút Để sau', (
    tester,
  ) async {
    final rig = await _enter(tester, level: 2);
    final g = rig.game;
    g.loadPreset(_roads(g), 'mặt đường');
    await _pumpFor(tester, 1000);
    g.material = BridgeMaterial.wood;
    await _pumpFor(tester, 1000);
    g.loadPreset(g.level.presetEvidence!.successful, 'đủ');
    await _pumpFor(tester, 1000);
    expect(g.tutorial.step!.id, 'view-angle');
    expect(g.tutorial.focus!.spot, 'tool-view');
    expect(g.tutorial.wantsRail, isTrue);
    await rig.shot(tester, 'tutorial_l2_view_angle');
    await tester.tap(_chip('Góc nhìn'));
    await _pumpFor(tester, 1000);
    expect(g.viewPanelOpens, 1);
    expect(g.tutorial.step!.id, 'move-joint');
    expect(g.tutorial.focus!.action, TutorialAction.hold);
    await rig.shot(tester, 'tutorial_l2_move_joint');
    await tester.tap(find.text('Để sau'));
    await _pumpFor(tester, 300);
    expect(g.tutorial.step!.id, 'run');
  });

  testWidgets('cụm Góc nhìn: mở từ bảng, nút ≥48dp, không đè HUD, tự đóng', (
    tester,
  ) async {
    final rig = await _enter(tester, level: 6);
    final g = rig.game;
    expect(find.byType(ViewAngleControl), findsNothing);
    await tester.tap(_chip('Góc nhìn'));
    await _pumpFor(tester, 300);
    expect(find.byType(ViewAngleControl), findsOneWidget);
    final panel = tester.getRect(find.byType(ViewAngleControl));
    final rail = tester.getRect(find.byType(BuildToolRail));
    for (final k in [
      'view-2d',
      'view-3d',
      'view-left',
      'view-right',
      'view-orbit',
    ]) {
      final size = tester.getSize(find.byKey(ValueKey(k)));
      expect(size.width, greaterThanOrEqualTo(47.9), reason: k);
      expect(size.height, greaterThanOrEqualTo(47.9), reason: k);
    }
    expect(rail.contains(panel.topLeft), isTrue, reason: 'cụm nằm cạnh bảng');
    expect(panel.top, greaterThanOrEqualTo(rail.top - 0.1));
    expect(panel.bottom, lessThanOrEqualTo(rail.bottom + 0.1));
    for (final r in [
      tester.getRect(_chip('Tạm dừng')),
      tester.getRect(_chip('Hoàn tác')),
      tester.getRect(find.byKey(const ValueKey('objectives-chip'))),
      tester.getRect(find.byType(SteamLeverButton)),
    ]) {
      expect(panel.overlaps(r), isFalse);
    }
    await tester.tap(find.byKey(const ValueKey('view-3d')));
    await _pumpFor(tester, 600);
    expect(g.pointer.camera.currentPreset, ViewPreset.tilt3D);
    await rig.shot(tester, 'hud_view_angle_panel');
    await tester.tap(find.byKey(const ValueKey('view-2d')));
    await _pumpFor(tester, 600);
    expect(g.pointer.camera.currentPreset, ViewPreset.flat2D);
    await _pumpFor(tester, 9500, stepMs: 250);
    expect(find.byType(ViewAngleControl), findsNothing);
  });

  testWidgets(
    'điện tín luôn đúng một dòng ở mọi bước Màn 1-4 (904dp và 760dp)',
    (tester) async {
      for (final width in [904.0, 760.0]) {
        for (final id in [1, 2, 3, 4]) {
          final rig = await _enter(tester, level: id);
          if (width != 904.0) {
            tester.view.physicalSize = Size(width * 3, 1220);
            await _pumpFor(tester, 200);
          }
          final g = rig.game;
          while (g.tutorial.active) {
            final step = g.tutorial.step!;
            final tele = find.byKey(const ValueKey('tutorial-telegram'));
            expect(tele, findsOneWidget, reason: 'Màn $id ${step.id}');
            final fit = find.descendant(
              of: tele,
              matching: find.byKey(const ValueKey('tutorial-line')),
            );
            expect(fit, findsOneWidget, reason: 'Màn $id ${step.id}');
            final r = tester.getRect(fit);
            final box = tester.getRect(tele);
            expect(
              r.height,
              lessThan(24),
              reason: 'Màn $id ${step.id}: quá một dòng',
            );
            expect(
              box.contains(r.topLeft) && box.contains(r.bottomRight),
              isTrue,
            );
            expect(box.height, lessThan(80), reason: 'Màn $id ${step.id}');
            expect(step.text.length, lessThanOrEqualTo(52));
            g.tutorial.skipStep();
            await _pumpFor(tester, 300);
          }
        }
      }
    },
  );

  group('thẻ gợi ý công cụ lần đầu dùng', () {
    testWidgets('hiện một lần, "Hiểu rồi" tắt, lần sau không hiện', (
      tester,
    ) async {
      final rig = await _enter(tester, level: 6);
      final g = rig.game;
      expect(find.byKey(const ValueKey('tool-tip-card')), findsNothing);
      await tester.tap(_chip('Phân tích điểm yếu'));
      await _pumpFor(tester, 300);
      expect(g.analysis, isTrue);
      expect(find.byKey(const ValueKey('tool-tip-card')), findsOneWidget);
      await rig.shot(tester, 'hud_tool_tip_card');
      await tester.tap(find.text('Hiểu rồi'));
      await _pumpFor(tester, 300);
      expect(find.byKey(const ValueKey('tool-tip-card')), findsNothing);
      expect(g.tutorialStore.tipSeen(ToolTipId.analysis), isTrue);

      await tester.tap(_chip('Phân tích điểm yếu'));
      await _pumpFor(tester, 200);
      await tester.tap(_chip('Phân tích điểm yếu'));
      await _pumpFor(tester, 300);
      expect(find.byKey(const ValueKey('tool-tip-card')), findsNothing);
    });

    testWidgets('chọn nhiều và chống chéo cũng có thẻ; tự tắt sau 9 giây', (
      tester,
    ) async {
      final rig = await _enter(tester, level: 6);
      final g = rig.game;
      await tester.tap(_chip('Chọn nhiều'));
      await _pumpFor(tester, 200);
      expect(g.tutorial.tip, ToolTipId.multiSelect);
      await _pumpFor(tester, 9500, stepMs: 250);
      expect(g.tutorial.tip, isNull);
      g.loadPreset(g.level.presetEvidence!.successful, 'mẫu');
      await _pumpFor(tester, 300);
      g.autoBrace();
      expect(g.tutorial.tip, ToolTipId.autoBrace);
      expect(g.braceUses, 1);
      await _pumpFor(tester, 9500, stepMs: 250);
    });
  });

  group('bảng công cụ bên trái', () {
    testWidgets('nút đủ 48dp, đang bật có chấm sáng, giữ lâu hiện nhãn', (
      tester,
    ) async {
      final rig = await _enter(tester, level: 6);
      final g = rig.game;
      for (final label in [
        'Chọn nhiều',
        'Dời khớp',
        'Tháo dầm',
        'Hút điểm',
        'Thu bảng công cụ',
        'Đối xứng',
        'Phân tích điểm yếu',
        'Chống chéo',
        'Góc nhìn',
        'Về khung mặc định',
      ]) {
        final size = tester.getSize(_chip(label));
        expect(size.width, greaterThanOrEqualTo(47.9), reason: label);
        expect(size.height, greaterThanOrEqualTo(47.9), reason: label);
      }
      // Hút điểm mặc định bật: có chấm; Đối xứng tắt: chưa có.
      expect(find.byKey(const ValueKey('tool-on-snap')), findsOneWidget);
      expect(find.byKey(const ValueKey('tool-on-symmetry')), findsNothing);
      g.toggleSymmetry();
      g.tutorial.dismissTip();
      await _pumpFor(tester, 200);
      expect(find.byKey(const ValueKey('tool-on-symmetry')), findsOneWidget);

      // Giữ lâu: nhãn ngắn kèm trạng thái.
      final gesture = await tester.startGesture(
        tester.getCenter(_chip('Đối xứng')),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('tool-hint')), findsOneWidget);
      expect(find.textContaining('đang bật'), findsOneWidget);
      await rig.shot(tester, 'hud_tool_longpress_hint');
      await _pumpFor(tester, 3000, stepMs: 250);
      expect(find.byKey(const ValueKey('tool-hint')), findsNothing);
    });

    testWidgets('thu gọn / mở rộng và nhớ lựa chọn', (tester) async {
      final rig = await _enter(tester, level: 6);
      final g = rig.game;
      final open = tester.getRect(find.byType(BuildToolRail));
      expect(open.width, closeTo(kRailExpandedWidth, 1));
      expect(open.height, closeTo(kRailExpandedHeight, 1));
      await tester.tap(_chip('Thu bảng công cụ'));
      await _pumpFor(tester, 300);
      expect(g.tutorialStore.railCollapsed, isTrue);
      final closed = tester.getRect(find.byType(BuildToolRail));
      expect(closed.width, closeTo(kRailCollapsedSize, 1));
      expect(closed.height, closeTo(kRailCollapsedSize, 1));
      await rig.shot(tester, 'hud_rail_collapsed');
      await tester.tap(_chip('Mở bảng công cụ'));
      await _pumpFor(tester, 300);
      expect(g.tutorialStore.railCollapsed, isFalse);
      expect(
        tester.getRect(find.byType(BuildToolRail)).height,
        closeTo(kRailExpandedHeight, 1),
      );
    });
  });

  testWidgets(
    'mọi màn: HUD không chồng lấn nhau, không che neo/khớp, nút ≥48dp',
    (tester) async {
      final screen = const Rect.fromLTWH(0, 0, 904, 406.6666);
      for (final level in Levels.all) {
        final rig = await _enter(tester, level: level.id);
        final g = rig.game;
        void checkNotice(String when) {
          final notice = tester.getRect(
            find.byKey(const ValueKey('top-notice')),
          );
          for (final entry in {
            'bảng công cụ': tester.getRect(find.byType(BuildToolRail)),
            'tạm dừng': tester.getRect(_chip('Tạm dừng')),
            'hoàn tác': tester.getRect(_chip('Hoàn tác')),
            'xóa hết': tester.getRect(_chip('Xóa hết dầm')),
            'mục tiêu': tester.getRect(
              find.byKey(const ValueKey('objectives-chip')),
            ),
          }.entries) {
            expect(
              notice.overlaps(entry.value),
              isFalse,
              reason: 'Màn ${level.id} ($when): điện tín đè ${entry.key}',
            );
          }
        }

        checkNotice('có hướng dẫn/gợi ý');
        g.tutorial.skip();
        await _pumpFor(tester, 100);
        checkNotice('sau khi bỏ qua');

        final reason = 'Màn ${level.id}';
        final rail = tester.getRect(find.byType(BuildToolRail));
        final lever = tester.getRect(find.byType(SteamLeverButton));
        final glyphs = [
          for (final e in find.byType(MaterialGlyph).evaluate())
            tester.getRect(find.byWidget(e.widget)),
        ];
        expect(glyphs.length, level.allowedMaterials.length, reason: reason);
        final pause = tester.getRect(_chip('Tạm dừng'));
        final undo = tester.getRect(_chip('Hoàn tác'));
        final clear = tester.getRect(_chip('Xóa hết dầm'));
        final goals = tester.getRect(
          find.byKey(const ValueKey('objectives-chip')),
        );

        for (final r in [rail, lever, pause, undo, clear, goals, ...glyphs]) {
          expect(
            screen.expandToInclude(r),
            screen,
            reason: '$reason ngoài màn',
          );
        }
        final others = {
          'khay': [lever, ...glyphs],
          'tạm dừng': [pause],
          'hoàn tác': [undo, clear],
          'mục tiêu': [goals],
        };
        others.forEach((name, rects) {
          for (final r in rects) {
            expect(
              rail.overlaps(r),
              isFalse,
              reason: '$reason: bảng công cụ đè $name',
            );
          }
        });
        expect(goals.overlaps(undo), isFalse, reason: reason);
        expect(goals.overlaps(lever), isFalse, reason: reason);
        for (final a in glyphs) {
          expect(
            a.overlaps(lever),
            isFalse,
            reason: '$reason: khay đè Chạy thử',
          );
        }
        // Bảng công cụ không che neo hay điểm xây.
        for (final a in g.level.anchors) {
          final p = g.pointer.anchors[a.id];
          if (p == null) continue;
          expect(
            rail.inflate(4).contains(p),
            isFalse,
            reason: '$reason: bảng công cụ che neo ${a.id}',
          );
        }
        // Mọi nút da/gỗ đạt chuẩn chạm.
        for (final e in find.byType(SkinBox).evaluate()) {
          final size = tester.getSize(find.byWidget(e.widget));
          expect(
            size.height,
            greaterThanOrEqualTo(47.9),
            reason: '$reason SkinBox',
          );
          expect(
            size.width,
            greaterThanOrEqualTo(47.9),
            reason: '$reason SkinBox',
          );
        }
        if (level.id == 1 || level.id == 5 || level.id == 7 || level.id == 12) {
          await rig.shot(tester, 'hud_layout_level_${level.id}');
        }
      }
    },
  );

  testWidgets('mục tiêu phụ: thẻ gọn có ô tích, chạm mở danh sách', (
    tester,
  ) async {
    final rig = await _enter(
      tester,
      level: 1,
      prefs: {
        'quests_1': ['time'],
      },
    );
    final g = rig.game;
    g.tutorial.skip();
    await _pumpFor(tester, 200);
    expect(g.level.sideQuests.length, 3);
    expect(find.text('1/3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('objectives-chip')));
    await _pumpFor(tester, 200);
    expect(find.text('Qua trong 4,5 s'), findsOneWidget);
    final ticks = find.byWidgetPredicate(
      (w) => w is WesternIcon && w.icon == WesternIconId.checkBox,
    );
    expect(ticks, findsAtLeastNWidgets(1), reason: 'có mục tiêu đã đạt');
    await rig.shot(tester, 'hud_objectives_open');
  });

  testWidgets('mục tiêu "chỉ dùng vật liệu" báo vi phạm ngay khi xây', (
    tester,
  ) async {
    final rig = await _enter(tester, level: 3);
    final g = rig.game;
    g.tutorial.skip();
    g.loadPreset([
      for (final b in g.level.presetEvidence!.successful)
        if (b.material.isRoadSurface || b.material == BridgeMaterial.wood) b,
    ], 'x');
    final quest = g.level.sideQuests.firstWhere(
      (q) => q.type == QuestType.onlyMaterials,
    );
    expect(quest, isNotNull);
    await _pumpFor(tester, 200);
    await tester.tap(find.byKey(const ValueKey('objectives-chip')));
    await _pumpFor(tester, 200);
    expect(tester.takeException(), isNull);
  });

  group('chạy thử và kết quả', () {
    testWidgets('thanh điều khiển, tiến độ chuyến xe, đồng hồ áp lực', (
      tester,
    ) async {
      final rig = await _enter(tester);
      final g = rig.game;
      g.tutorial.skip();
      g.loadPreset(g.level.presetEvidence!.successful, 'mẫu');
      await _pumpFor(tester, 300);
      g.runTest();
      await _pumpFor(tester, 1600, stepMs: 100);
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }
      expect(find.byKey(const ValueKey('run-controls')), findsOneWidget);
      expect(find.byKey(const ValueKey('trip-progress')), findsOneWidget);
      expect(find.byKey(const ValueKey('stress-meter')), findsOneWidget);
      expect(g.vehicleProgress, inInclusiveRange(0.0, 1.0));
      expect(g.vehicleProgress, greaterThan(0.0));
      expect(find.text('Về xây dựng'), findsOneWidget);
      for (final e
          in find
              .descendant(
                of: find.byKey(const ValueKey('run-controls')),
                matching: find.byType(SkinBox),
              )
              .evaluate()) {
        final size = tester.getSize(find.byWidget(e.widget));
        expect(size.height, greaterThanOrEqualTo(47.9));
        expect(size.width, greaterThanOrEqualTo(47.9));
      }
      for (final v in GameViewModel.speedSteps) {
        final size = tester.getSize(find.byKey(ValueKey('speed-$v')));
        expect(size.height, greaterThanOrEqualTo(47.9));
        expect(size.width, greaterThanOrEqualTo(47.9));
      }
      await tester.tap(find.byKey(const ValueKey('speed-2.0')));
      await tester.pump();
      expect(g.speed, 2.0);
      await rig.shot(tester, 'hud_run_progress');
      final controls = tester.getRect(
        find.byKey(const ValueKey('run-controls')),
      );
      final meter = tester.getRect(find.byKey(const ValueKey('stress-meter')));
      final trip = tester.getRect(find.byKey(const ValueKey('trip-progress')));
      expect(controls.overlaps(meter), isFalse);
      expect(controls.overlaps(trip), isFalse);
      expect(trip.overlaps(meter), isFalse);

      await tester.tap(find.text('Về xây dựng'));
      await _pumpFor(tester, 400);
      expect(g.inOrbit, isFalse);
    });

    testWidgets(
      'qua màn: đóng dấu, tiền thưởng, mục tiêu có dấu tích, Màn tiếp theo',
      (tester) async {
        final rig = await _enter(tester);
        final g = rig.game;
        g.tutorial.skip();
        g.loadPreset(g.level.presetEvidence!.successful, 'mẫu');
        await _pumpFor(tester, 200);
        g.runTest();
        await _pumpFor(tester, 1500, stepMs: 100);
        for (var i = 0; i < 500 && g.outcome == null; i++) {
          await tester.pump(const Duration(milliseconds: 33));
        }
        expect(g.outcome!.passed, isTrue);
        await _pumpFor(tester, 2400);
        expect(find.text('THÀNH CÔNG'), findsOneWidget);
        expect(find.byKey(const ValueKey('result-bonus')), findsOneWidget);
        expect(find.textContaining('Tiền thưởng'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data ?? '').toLowerCase().contains('mục tiêu phụ'),
          ),
          findsOneWidget,
        );
        for (final label in ['Bản đồ', 'Xem lại', 'Sửa cầu', 'Màn tiếp theo']) {
          expect(find.text(label), findsOneWidget, reason: label);
          final chip = find.ancestor(
            of: find.text(label),
            matching: find.byType(SkinBox),
          );
          expect(tester.getSize(chip.first).height, greaterThanOrEqualTo(47.9));
        }
        expect(find.text('Thử lại'), findsNothing);
        final actions = tester.getRect(
          find.byKey(const ValueKey('result-actions')),
        );
        expect(
          const Rect.fromLTWH(0, 0, 904, 406.7).contains(actions.bottomRight),
          isTrue,
        );
        await rig.shot(tester, 'hud_result_pass');
        await tester.tap(find.text('Màn tiếp theo'));
        await _pumpFor(tester, 1500);
        expect(g.level.id, 2);
      },
    );

    testWidgets('thất bại: Thử lại là nút chính, kèm Chạy lại', (tester) async {
      final rig = await _enter(tester);
      final g = rig.game;
      g.tutorial.skip();
      g.loadPreset(g.level.presetEvidence!.structuralCollapse!, 'sập');
      await _pumpFor(tester, 200);
      g.runTest();
      await _pumpFor(tester, 1500, stepMs: 100);
      for (var i = 0; i < 600 && g.outcome == null; i++) {
        await tester.pump(const Duration(milliseconds: 33));
      }
      expect(g.outcome!.passed, isFalse);
      await _pumpFor(tester, 2600);
      expect(find.text('THẤT BẠI'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.text('Chạy lại'), findsOneWidget);
      expect(find.text('Màn tiếp theo'), findsNothing);
      await rig.shot(tester, 'hud_result_fail');
      await tester.tap(find.text('Thử lại'));
      await _pumpFor(tester, 500);
      expect(g.inOrbit, isFalse);
    });
  });
}
