// Nhịp chuyển cảnh (Chậm / Vừa / Nhanh): lưu qua SQLite, khôi phục khi mở lại,
// nối vào Motion.slowdown, và hiện đúng trong Cài đặt.
@Tags(['widget'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/db/schema.dart';
import 'package:xuong_cau_flutter/data/db/sqlite_backend.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/ui/theme/motion.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  tearDown(() => Motion.slowdown.value = 0.01);

  test('hệ số 1.3 / 1.0 / 0.6 và mặc định Vừa', () {
    expect(MotionPace.slow.factor, 1.3);
    expect(MotionPace.normal.factor, 1.0);
    expect(MotionPace.fast.factor, 0.6);
    expect(
      [for (final p in MotionPace.values) p.label],
      ['Chậm', 'Vừa', 'Nhanh'],
    );
    expect(MotionPace.parse(null), MotionPace.normal);
    expect(MotionPace.parse('rác'), MotionPace.normal);
    expect(MotionPace.nearest(1.25), MotionPace.slow);
    expect(MotionPace.nearest(0.01), MotionPace.fast);
  });

  test('apply() nhân mọi thời lượng ở Motion', () {
    MotionPace.slow.apply();
    expect(Motion.slowdown.value, 1.3);
    expect(
      Motion.scaled(Motion.curtainIn).inMilliseconds,
      (Motion.curtainIn.inMilliseconds * 1.3).round(),
    );
    MotionPace.fast.apply();
    expect(
      Motion.scaled(Motion.panel).inMilliseconds,
      (Motion.panel.inMilliseconds * 0.6).round(),
    );
    MotionPace.normal.apply();
    expect(Motion.scaled(Motion.panel), Motion.panel);
  });

  test('Store lưu và khôi phục motionSpeed qua SQLite thật', () async {
    final temp = await Directory.systemTemp.createTemp('xc-motion-');
    addTearDown(() => temp.delete(recursive: true));
    final path = p.join(temp.path, kDatabaseFile);
    Future<Store> open() async => Store.open(
      backend: await SqliteStoreBackend.open(
        factory: databaseFactoryFfi,
        path: path,
      ),
      migrateLegacy: false,
    );

    var store = await open();
    expect(store.motionSpeed, MotionPace.normal); // mặc định
    store.motionSpeed = MotionPace.slow;
    expect(store.motionSpeed, MotionPace.slow);
    await store.flush();
    await store.close();

    store = await open();
    expect(store.motionSpeed, MotionPace.slow);
    store.motionSpeed = MotionPace.fast;
    await store.flush();
    await store.close();

    store = await open();
    expect(store.motionSpeed, MotionPace.fast);
    store.motionSpeed.apply();
    expect(Motion.slowdown.value, 0.6);
    await store.close();
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Cài đặt có hàng "Nhịp chuyển cảnh" và đổi được', (tester) async {
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
    tester.view.physicalSize = const Size(2712, 1220);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await Store.open();
    final sfx = SfxService()..muted = true;
    final game = GameViewModel(
      store: store,
      sfx: sfx,
      music: MusicService(sfx),
    );
    addTearDown(game.dispose);
    Motion.slowdown.value = 1.0;
    await tester.pumpWidget(XuongCauApp(game: game));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    game.panel = AppPanel.settings;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('NHỊP CHUYỂN CẢNH'), findsOneWidget);
    expect(store.motionSpeed, MotionPace.normal);

    final slowBtn = find.text('Chậm');
    await tester.ensureVisible(slowBtn);
    await tester.pump();
    await tester.tap(slowBtn);
    await tester.pump(const Duration(milliseconds: 100));
    expect(store.motionSpeed, MotionPace.slow);
    expect(Motion.slowdown.value, 1.3);

    final fastBtn = find.text('Nhanh');
    await tester.tap(fastBtn);
    await tester.pump(const Duration(milliseconds: 100));
    expect(store.motionSpeed, MotionPace.fast);
    expect(Motion.slowdown.value, 0.6);
    await tester.pumpWidget(const SizedBox());
  });
}
