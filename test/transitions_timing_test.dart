// Chuyển cảnh chạy ĐÚNG thời lượng thật trong `Motion` (không bị nén lại), thứ
// tự màn cũ -> rèm -> màn mới, chặn chạm khi chuyển, bấm liên tiếp không kẹt và
// không rò AnimationController. Toàn bộ file đặt `Motion.slowdown = 1.0`; các
// test khác chạy với 0.01 (flutter_test_config.dart).
@Tags(['widget'])
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/ui/theme/motion.dart';
import 'package:xuong_cau_flutter/ui/theme/western_extras.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'package:xuong_cau_flutter/ui/views/menu_screens.dart';
import 'package:xuong_cau_flutter/ui/views/screen_transitions.dart';

Future<GameViewModel> _boot(WidgetTester tester) async {
  tester.view.physicalSize = const Size(2712, 1220);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  WesternSplash.covering.value = true;
  final store = await Store.open();
  final sfx = SfxService()..muted = true;
  final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
  addTearDown(game.dispose);
  await tester.pumpWidget(XuongCauApp(game: game));
  return game;
}

/// Chạy nhanh để qua màn khởi động / hiệu ứng trước, rồi về thời lượng thật.
Future<void> _settle(WidgetTester tester, {int ms = 5000}) async {
  final old = Motion.slowdown.value;
  Motion.slowdown.value = 0.01;
  for (var t = 0; t < ms; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  Motion.slowdown.value = old;
}

/// Pump từng 16 ms tới khi [done]; trả về số mili giây đã trôi.
Future<int> _until(
  WidgetTester tester,
  bool Function() done, {
  int maxMs = 6000,
}) async {
  var ms = 0;
  while (!done() && ms < maxMs) {
    await tester.pump(const Duration(milliseconds: 16));
    ms += 16;
  }
  return ms;
}

final Finder _curtain = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is AnimatedCurtainPainter,
);

bool _blocked(WidgetTester tester) => tester
    .widgetList<AbsorbPointer>(
      find.descendant(
        of: find.byType(ScreenCurtainHost),
        matching: find.byType(AbsorbPointer),
      ),
    )
    .any((a) => a.absorbing);

double _phase(WidgetTester tester) =>
    tester.widget<PanelPhase>(find.byType(PanelPhase)).animation.value;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
    Motion.slowdown.value = 1.0;
  });
  tearDown(() => Motion.slowdown.value = 0.01);

  test('giá trị Motion đủ chậm để nhìn thấy', () {
    expect(
      Motion.curtainIn,
      greaterThanOrEqualTo(const Duration(milliseconds: 650)),
    );
    expect(
      Motion.curtainOut,
      greaterThanOrEqualTo(const Duration(milliseconds: 650)),
    );
    expect(
      Motion.panel,
      greaterThanOrEqualTo(const Duration(milliseconds: 380)),
    );
    expect(
      Motion.panelOut,
      greaterThanOrEqualTo(const Duration(milliseconds: 300)),
    );
    expect(
      Motion.splashMin,
      greaterThanOrEqualTo(const Duration(milliseconds: 1800)),
    );
    expect(
      Motion.splashFade,
      greaterThanOrEqualTo(const Duration(milliseconds: 600)),
    );
    expect(
      Motion.stagger,
      greaterThanOrEqualTo(const Duration(milliseconds: 60)),
    );
    expect(Motion.stagger, lessThanOrEqualTo(const Duration(milliseconds: 90)));
  });

  testWidgets(
    'rèm menu -> bản đồ: màn cũ, rèm khép, màn mới, đúng thời lượng',
    (tester) async {
      final game = await _boot(tester);
      await _settle(tester);
      expect(find.byType(MainMenuScreen), findsOneWidget);
      expect(_curtain, findsNothing);

      game.goTo(AppScreen.map);
      await tester.pump(const Duration(milliseconds: 1));
      // Rèm vừa bắt đầu hạ: vẫn là menu, chưa có bản đồ, chạm bị chặn.
      expect(_curtain, findsOneWidget);
      expect(find.byType(MainMenuScreen), findsOneWidget);
      expect(find.byType(LevelMapScreen), findsNothing);
      expect(_blocked(tester), isTrue);

      await tester.pump(Motion.curtainIn ~/ 2);
      expect(find.byType(MainMenuScreen), findsOneWidget);
      expect(find.byType(LevelMapScreen), findsNothing);

      // Qua điểm khép kín: thay màn dưới tấm rèm.
      await tester.pump(
        Motion.curtainIn ~/ 2 +
            Motion.curtainHold ~/ 2 +
            const Duration(milliseconds: 40),
      );
      expect(find.byType(LevelMapScreen), findsOneWidget);
      expect(find.byType(MainMenuScreen), findsNothing);
      expect(_curtain, findsOneWidget);
      expect(_blocked(tester), isTrue);

      // Cả lượt rèm không ngắn hơn curtainIn + hold + curtainOut.
      final rest = await _until(tester, () => _curtain.evaluate().isEmpty);
      final total =
          Motion.curtainIn.inMilliseconds +
          Motion.curtainHold.inMilliseconds ~/ 2 +
          40 +
          rest;
      final expected =
          (Motion.curtainIn + Motion.curtainHold + Motion.curtainOut)
              .inMilliseconds;
      expect(total, greaterThanOrEqualTo(expected - 40));
      expect(total, lessThan(expected + 200));
      expect(_blocked(tester), isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('thoát màn chơi về menu cũng bằng rèm (không chỉ mờ)', (
    tester,
  ) async {
    final game = await _boot(tester);
    await _settle(tester);
    game.play(game.level);
    await _settle(tester, ms: 12000);
    expect(game.screen, AppScreen.play);
    expect(_curtain, findsNothing);

    game.goTo(AppScreen.menu);
    await tester.pump(const Duration(milliseconds: 1));
    expect(_curtain, findsOneWidget);
    expect(find.byType(MainMenuScreen), findsNothing); // vẫn là màn chơi
    await tester.pump(Motion.curtainIn + Motion.curtainHold);
    expect(find.byType(MainMenuScreen), findsOneWidget);
    await _until(tester, () => _curtain.evaluate().isEmpty);
    expect(_curtain, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('bấm/đổi màn liên tiếp: không kẹt, không rò controller', (
    tester,
  ) async {
    final game = await _boot(tester);
    await _settle(tester);
    game.goTo(AppScreen.map);
    await tester.pump(const Duration(milliseconds: 100));
    game.goTo(AppScreen.menu); // đổi ý khi rèm đang hạ
    await tester.pump(const Duration(milliseconds: 100));
    game.goTo(AppScreen.map);
    await _until(
      tester,
      () => _curtain.evaluate().isEmpty && game.screen == AppScreen.map,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(LevelMapScreen), findsOneWidget);
    expect(_curtain, findsNothing);

    // Đổi đích khi rèm đang kéo lên: chạy thêm một lượt rồi về đúng màn.
    game.goTo(AppScreen.menu);
    await tester.pump(
      Motion.curtainIn + Motion.curtainHold + const Duration(milliseconds: 100),
    );
    game.goTo(AppScreen.map);
    await _until(tester, () => _curtain.evaluate().isEmpty, maxMs: 9000);
    await _until(tester, () => !tester.binding.hasScheduledFrame, maxMs: 500);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(LevelMapScreen), findsOneWidget);
    expect(find.byType(MainMenuScreen), findsNothing);
    expect(tester.takeException(), isNull);
    // Gỡ cây: Ticker/AnimationController còn sống sẽ làm test lỗi ở đây.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('bảng trượt: vào >= panel, ra >= panelOut, chặn chạm khi ra', (
    tester,
  ) async {
    final game = await _boot(tester);
    await _settle(tester);

    game.panel = AppPanel.settings;
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byType(SettingsSheet), findsOneWidget);
    expect(_phase(tester), lessThan(0.1));
    final inMs = await _until(tester, () => _phase(tester) >= 0.999);
    expect(inMs, greaterThanOrEqualTo(Motion.panel.inMilliseconds - 20));
    expect(inMs, lessThan(Motion.panel.inMilliseconds + 100));

    game.panel = null;
    await tester.pump(const Duration(milliseconds: 1));
    // Đang ra: bảng còn đó, chặn chạm.
    expect(find.byType(SettingsSheet), findsOneWidget);
    expect(
      tester
          .widgetList<AbsorbPointer>(
            find.ancestor(
              of: find.byType(SettingsSheet),
              matching: find.byType(AbsorbPointer),
            ),
          )
          .any((a) => a.absorbing),
      isTrue,
    );
    await tester.pump(Motion.panelOut ~/ 2);
    expect(find.byType(SettingsSheet), findsOneWidget);
    final outMs = await _until(
      tester,
      () => find.byType(SettingsSheet).evaluate().isEmpty,
    );
    expect(
      Motion.panelOut.inMilliseconds ~/ 2 + outMs,
      greaterThanOrEqualTo(Motion.panelOut.inMilliseconds - 20),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('bảng: mở/đóng/mở liên tiếp và đổi bảng không kẹt', (
    tester,
  ) async {
    final game = await _boot(tester);
    await _settle(tester);
    game.panel = AppPanel.settings;
    await tester.pump(const Duration(milliseconds: 80));
    game.panel = null;
    await tester.pump(const Duration(milliseconds: 60));
    game.panel = AppPanel.settings; // mở lại khi đang ra
    await _until(tester, () => _phase(tester) >= 0.999);
    expect(find.byType(SettingsSheet), findsOneWidget);

    game.panel = AppPanel.materials; // đổi bảng: cũ ra hết rồi mới vào
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byType(SettingsSheet), findsOneWidget);
    await _until(tester, () => find.byType(SettingsSheet).evaluate().isEmpty);
    await _until(tester, () => _phase(tester) >= 0.999);
    expect(find.text('Bảng kê vật tư'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('màn khởi động giữ >= splashMin rồi mờ dần splashFade', (
    tester,
  ) async {
    await _boot(tester);
    final splash = find.byType(WesternSplash);
    final opacity = find.descendant(of: splash, matching: find.byType(Opacity));
    double alpha() => tester.widget<Opacity>(opacity.first).opacity;
    final sign = find.descendant(of: splash, matching: find.byType(WoodSign));

    await tester.pump(const Duration(milliseconds: 100));
    expect(sign, findsOneWidget);
    // Suốt thời gian tối thiểu: còn nguyên độ mờ 1.0.
    await tester.pump(Motion.splashMin - const Duration(milliseconds: 300));
    expect(alpha(), 1.0);
    expect(WesternSplash.covering.value, isTrue);
    await tester.pump(const Duration(milliseconds: 150));
    expect(alpha(), 1.0);
    await tester.pump(const Duration(milliseconds: 100)); // vừa qua splashMin
    // Mờ dần: giữa chừng nằm giữa 0 và 1, hết thì gỡ hẳn (không chớp tắt).
    await tester.pump(
      Motion.splashFade ~/ 2 + const Duration(milliseconds: 50),
    );
    expect(WesternSplash.covering.value, isFalse);
    expect(alpha(), inExclusiveRange(0.0, 1.0));
    await tester.pump(Motion.splashFade);
    expect(sign, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('menu: các nút hiện lần lượt sau khi màn khởi động mờ', (
    tester,
  ) async {
    await _boot(tester);
    Finder fade(String text) => find
        .ancestor(of: find.text(text), matching: find.byType(Opacity))
        .first;
    double alpha(String text) => tester.widget<Opacity>(fade(text)).opacity;

    // Còn dưới màn khởi động: menu chưa bắt đầu hiện.
    await tester.pump(const Duration(milliseconds: 500));
    expect(alpha('Chơi tiếp'), 0.0);

    // Đúng lúc màn khởi động bắt đầu mờ, nút hiện từng cái một.
    await _until(tester, () => !WesternSplash.covering.value);
    await tester.pump(const Duration(milliseconds: 16)); // ticker khởi động
    await tester.pump(const Duration(milliseconds: 200));
    final first = alpha('Chơi tiếp'); // phần tử số 1
    expect(first, greaterThan(0.0));
    expect(first, lessThan(1.0));
    expect(alpha('Chọn màn'), lessThan(first)); // số 2 đến sau
    await tester.pump(
      Motion.staggerSpan(7) + const Duration(milliseconds: 100),
    );
    expect(alpha('Chơi tiếp'), 1.0);
    expect(alpha('Chọn màn'), 1.0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
