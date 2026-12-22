// Giao diện lớp tiến trình: menu chính, bản đồ có thẻ kỷ lục, Sổ thành tích,
// Hồ sơ, giấy thăng cấp và điện tín. Dựng ảnh PNG 2712x1220 vào docs/previews/.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/achievements.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'package:xuong_cau_flutter/ui/views/menu_screens.dart';
import 'package:xuong_cau_flutter/ui/views/progress_screens.dart';

String _progress(int stars, {int? low}) => jsonEncode({
  'done': true,
  'stars': stars,
  if (low != null) 'low': low,
  'beams': [],
});

Map<String, Object> _prefs(
  Map<int, (int, int)> done,
  int last, {
  Map<String, Object> extra = const {},
}) => {
  for (final e in done.entries)
    ((e.key >= 1 && e.key <= 6) ? 'p2_${e.key}' : 'progress_${e.key}'):
        _progress(e.value.$1, low: e.value.$2),
  'last_level': last,
  ...extra,
};

Future<void> _loadFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final (family, file) in [
      ('RokkittSlab', 'rokkitt_900.ttf'),
      ('RokkittBody', 'rokkitt_750.ttf'),
    ]) {
      final loader = FontLoader(family);
      loader.addFont(
        File('assets/fonts/$file').readAsBytes().then(
          (b) => ByteData.view(Uint8List.fromList(b).buffer),
        ),
      );
      await loader.load();
    }
  });
}

Future<GameViewModel> _pump(
  WidgetTester tester,
  GlobalKey key,
  Map<String, Object> prefs,
  Widget Function(GameViewModel game) build,
) async {
  SharedPreferences.setMockInitialValues(prefs);
  tester.view.physicalSize = const Size(2712, 1220);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = await Store.open();
  final sfx = SfxService()..muted = true;
  final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
  addTearDown(game.dispose);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(904, 406.67)),
        child: RepaintBoundary(
          key: key,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const CustomPaint(painter: DesertDuskPainter()),
              build(game),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 800));
  while (tester.takeException() != null) {}
  return game;
}

Future<void> _snap(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3.0);
    expect(image.width, 2712);
    expect(image.height, 1220);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('docs/previews')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

Rect _rect(WidgetTester tester, Finder f) =>
    Rect.fromPoints(tester.getTopLeft(f.first), tester.getBottomRight(f.first));

/// Tiến độ giả đủ phong phú để sổ và hồ sơ có dữ liệu.
Map<String, Object> _rich() {
  final now = DateTime(2026, 12, 20).millisecondsSinceEpoch;
  return _prefs(
    {
      1: (3, 940),
      2: (3, 1310),
      3: (2, 1750),
      4: (3, 1490),
      5: (1, 2210),
      6: (2, 1980),
    },
    7,
    extra: {
      'quests_1': ['time', 'stress', 'height'],
      'quests_2': ['time', 'stress'],
      'quests_4': ['time'],
      'stat_bridges': 31,
      'stat_beams': 612,
      'stat_spent': 48250,
      'stat_play': 5400,
      'stat_runs': 44,
      'stat_fails': 13,
      'low_stress_1': 0.62,
      'low_stress_2': 0.48,
      'low_stress_3': 0.97,
      'low_stress_4': 0.71,
      'low_stress_5': 0.88,
      'low_stress_6': 0.81,
      'mats_used': ['ROAD', 'WOOD', 'STEEL', 'CABLE'],
      'ach_unlocked': jsonEncode({
        'first_bridge': now,
        'thrifty': now + 1,
        'fragile': now + 2,
        'no_steel': now + 3,
        'stars_third': now + 4,
        'levels_half': now + 5,
        'rain': now + 6,
        'bridges_25': now + 7,
        'beams_500': now + 8,
      }),
      'ach_unseen': ['bridges_25', 'beams_500'],
      'rank_seen': 2,
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
  });

  testWidgets('menu chính: huy hiệu cấp, nút Thành tích và Hồ sơ', (
    tester,
  ) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    await _pump(tester, key, _rich(), (g) => MainMenuScreen(game: g));
    expect(find.text('Quản đốc'), findsOneWidget);
    for (final label in ['Sổ thành tích', 'Hồ sơ']) {
      final btn = find.byWidgetPredicate(
        (w) => w is SquareButton && w.label == label,
      );
      expect(btn, findsOneWidget, reason: label);
      expect(_rect(tester, btn).size, const Size(48, 48));
    }
    final map = find.ancestor(
      of: find.text('Chọn màn'),
      matching: find.byType(SecondaryButton),
    );
    expect(_rect(tester, map).height, greaterThanOrEqualTo(48));
    // Toàn bộ cột nút nằm gọn trong màn hình (không bị cắt ở mép dưới).
    expect(_rect(tester, map).bottom, lessThanOrEqualTo(406.67 - 12));
    // Chấm đỏ: 2 huy hiệu mới chưa xem.
    expect(find.text('2'), findsOneWidget);
    await _snap(tester, key, 'progress_menu');
  });

  testWidgets('bản đồ: thẻ truy nã hiện kỷ lục và mục tiêu phụ', (
    tester,
  ) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    final game = await _pump(
      tester,
      key,
      _rich(),
      (g) => LevelMapScreen(game: g),
    );
    final svc = AchievementService.forStore(game.store);
    expect(game.level.id, 7);
    // Màn 7 chưa chơi: chưa có kỷ lục.
    expect(find.text('Chưa có kỷ lục. Hãy bắt đầu!'), findsOneWidget);
    expect(svc.rank.name, 'Quản đốc');
    // Huy hiệu cấp trên đầu bản đồ là nút ≥ 48dp.
    final chip = find.ancestor(
      of: find.text(svc.rank.name),
      matching: find.byType(RankChip),
    );
    expect(chip, findsOneWidget);
    expect(_rect(tester, chip).height, greaterThanOrEqualTo(48));
    await _snap(tester, key, 'progress_map_new_level');
  });

  testWidgets('bản đồ: màn đã qua hiện kỷ lục và mục tiêu đã đạt', (
    tester,
  ) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    final prefs = _rich()..['last_level'] = 2;
    await _pump(tester, key, prefs, (g) => LevelMapScreen(game: g));
    expect(find.text('Chi phí thấp nhất'), findsOneWidget);
    expect(find.text('\$1.310'), findsOneWidget);
    expect(find.text('48%'), findsOneWidget);
    await _snap(tester, key, 'progress_map_record');
  });

  testWidgets('Sổ thành tích: danh sách đủ thông tin, lọc, đóng', (
    tester,
  ) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    final game = await _pump(
      tester,
      key,
      _rich(),
      (g) => MainMenuScreen(game: g),
    );
    final svc = AchievementService.forStore(game.store);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is SquareButton && w.label == 'Sổ thành tích',
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Sổ thành tích'), findsOneWidget);
    expect(find.text('Mẻ cầu đầu tiên'), findsOneWidget);
    expect(find.text('ĐÃ MỞ'), findsWidgets);
    for (final t in ['Tất cả', 'Đã mở', 'Chưa mở']) {
      final chip = find.ancestor(
        of: find.text(t),
        matching: find.byType(WesternChip),
      );
      expect(_rect(tester, chip).height, greaterThanOrEqualTo(48));
    }
    final close = find.byWidgetPredicate(
      (w) => w is SquareButton && w.label == 'Đóng',
    );
    expect(_rect(tester, close).size, const Size(48, 48));
    await _snap(tester, key, 'progress_ledger');

    await tester.tap(find.text('Chưa mở'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Mẻ cầu đầu tiên'), findsNothing);
    expect(find.text('Cây cầu mong manh'), findsNothing);
    await _snap(tester, key, 'progress_ledger_locked');

    await tester.tap(close);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Sổ thành tích'), findsNothing);
    expect(svc.unseenCount, 0, reason: 'mở sổ xong thì hết nhãn MỚI');
  });

  testWidgets('Hồ sơ: thống kê và kỷ lục từng màn', (tester) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    await _pump(tester, key, _rich(), (g) => LevelMapScreen(game: g));
    await tester.tap(find.byType(RankChip));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Hồ sơ cảnh sát trưởng'), findsOneWidget);
    expect(find.text('31'), findsOneWidget); // cầu đã xây
    expect(find.text('612'), findsOneWidget);
    expect(find.text('\$48.250'), findsOneWidget);
    expect(find.text('1 giờ 30 phút'), findsOneWidget);
    expect(find.text('\$940'), findsOneWidget);
    expect(find.text('62%'), findsOneWidget);
    await _snap(tester, key, 'progress_profile');
  });

  testWidgets('lên cấp: giấy bổ nhiệm có dấu, nhận xong thì biến mất', (
    tester,
  ) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    final prefs = _rich()..['rank_seen'] = 1;
    final game = await _pump(
      tester,
      key,
      prefs,
      (g) => AchievementHost(
        game: g,
        child: MainMenuScreen(game: g),
      ),
    );
    final svc = AchievementService.forStore(game.store);
    expect(svc.pendingPromotion?.name, 'Quản đốc');
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('THĂNG CẤP!'), findsOneWidget);
    expect(find.text('ĐÃ PHÊ DUYỆT'), findsOneWidget);
    await _snap(tester, key, 'progress_promotion');
    await tester.tap(find.text('Nhận huy hiệu'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('THĂNG CẤP!'), findsNothing);
    expect(svc.pendingPromotion, isNull);
  });

  testWidgets(
    'điện tín mở huy hiệu hiện rồi tự tắt, huy hiệu tiếp theo xếp hàng',
    (tester) async {
      await _loadFonts(tester);
      final key = GlobalKey();
      final game = await _pump(
        tester,
        key,
        _rich(),
        (g) => AchievementHost(
          game: g,
          child: LevelMapScreen(game: g),
        ),
      );
      final svc = AchievementService.forStore(game.store);
      svc.recordRun(
        RunRecord(
          level: Levels.all[3],
          passed: true,
          cost: 900,
          stars: 3,
          peakStress: 0.45,
          beams: const [],
          firstClear: true,
          newRecord: true,
        ),
      );
      await tester.pump(const Duration(milliseconds: 450));
      final first = find.textContaining('STOP');
      expect(first, findsOneWidget);
      expect(find.text('HUY HIỆU MỚI'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_rect(tester, find.text('HUY HIỆU MỚI')).top, greaterThan(0));
      await _snap(tester, key, 'progress_toast');
      // Ba huy hiệu mở cùng lúc (Êm như ru, Phát đầu trúng đích, Phá kỷ lục):
      // lần lượt từng điện tín, mỗi cái ~3,6 giây.
      final seen = <String>{};
      for (var i = 0; i < 4; i++) {
        for (final w in tester.widgetList<Text>(first)) {
          seen.add(w.data!);
        }
        await tester.pump(const Duration(milliseconds: 4000));
      }
      expect(seen.length, 3);
      expect(find.text('HUY HIỆU MỚI'), findsNothing);
      while (tester.takeException() != null) {}
    },
  );
}
