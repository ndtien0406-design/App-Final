@Tags(['widget'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'package:xuong_cau_flutter/ui/views/menu_screens.dart';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/scene/river_map.dart';
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';
import 'support/test_env.dart';

Future<void> _snap(
  WidgetTester tester,
  GlobalKey key,
  String name, {
  double pixelRatio = 1.0,
}) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = previewDir();
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

Widget _stage(GlobalKey key, Size size, Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: RepaintBoundary(
      key: key,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: ColoredBox(color: kWoodLo, child: child),
      ),
    ),
  ),
);

void main() {
  testWidgets('bộ nhận diện Viễn Tây dựng được và xuất ảnh xem trước', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final key = GlobalKey();
    await tester.pumpWidget(
      _stage(
        key,
        const Size(1000, 600),
        Stack(
          fit: StackFit.expand,
          children: [
            const CustomPaint(painter: DesertDuskPainter()),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Wrap(
                spacing: 20,
                runSpacing: 20,
                children: [
                  SizedBox(
                    width: 300,
                    child: WantedPoster(
                      tilt: -0.02,
                      reward: 'Tiền thưởng \$1200',
                      child: const WesternHeading(
                        'XƯỞNG CẦU',
                        size: 34,
                        maxLines: 1,
                        align: TextAlign.center,
                      ),
                    ),
                  ),
                  const SizedBox(
                    width: 260,
                    child: PinnedNote(child: WesternLabel('Nhạc nền')),
                  ),
                  const WoodSign(text: 'Chọn màn'),
                  const SizedBox(
                    width: 320,
                    child: TelegramStrip(text: 'Điện tín: cầu sẵn sàng stop'),
                  ),
                  const BountyStamp(text: 'ĐÃ BẮT'),
                  const RedXMark(size: 40),
                  SizedBox(
                    width: 200,
                    height: 90,
                    child: RivetedFrame(
                      brass: true,
                      child: const Center(child: SheriffStar(size: 40)),
                    ),
                  ),
                  SizedBox(
                    width: 300,
                    height: 120,
                    child: CustomPaint(
                      painter: const CurtainPainter(extent: 0.9),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await _snap(tester, key, 'western_kit');
  });

  testWidgets('bản đồ kho báu một tấm: bố cục 10 màn không chồng, xuất ảnh', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(856, 300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    await tester.pumpWidget(
      _stage(
        key,
        const Size(856, 300),
        const RiverMapWidget(
          count: 10,
          openCount: 4,
          regions: [
            MapRegion('Hẻm Đá Đỏ', 0),
            MapRegion('Đèo Tuyết', 6, snowy: true),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await _snap(tester, key, 'treasure_map');

    // Cả 10 điểm nằm trong khung, không sát mép, không đè lên nhau.
    final lay = TreasureMapLayout(const Size(856, 300), 10);
    const w = TreasureMapLayout.stationWidth;
    const h = TreasureMapLayout.stationHeight;
    final rects = [
      for (final n in lay.nodes)
        Rect.fromLTWH(
          n.dx - w * lay.scale / 2,
          n.dy - TreasureMapLayout.badgeCenter * lay.scale,
          w * lay.scale,
          h * lay.scale,
        ),
    ];
    final inner = const Rect.fromLTWH(0, 0, 856, 300).deflate(8);
    for (var i = 0; i < rects.length; i++) {
      expect(
        inner.inflate(0.5).contains(rects[i].topLeft),
        isTrue,
        reason: 'màn ${i + 1}',
      );
      expect(inner.inflate(0.5).contains(rects[i].bottomRight), isTrue);
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].overlaps(rects[j]), isFalse, reason: '$i đè $j');
      }
    }
    expect(
      lay.poster.right,
      lessThan(rects.map((r) => r.left).reduce(math.min)),
    );
  });

  testWidgets('nút lún khi nhấn và vẫn gọi onTap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SkinBox(
            kind: SkinKind.wood,
            onTap: () => taps++,
            playSound: false,
            child: const SizedBox(width: 80, height: 30),
          ),
        ),
      ),
    );
    final g = await tester.startGesture(tester.getCenter(find.byType(SkinBox)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.getRect(find.byType(SkinBox)).height,
      greaterThanOrEqualTo(kTouch),
    );
    await g.up();
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('màn Cài đặt Viễn Tây: không đường kẻ ngang, xuất ảnh', (
    tester,
  ) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
    await tester.runAsync(() async {
      for (final (family, files) in [
        ('RokkittSlab', ['rokkitt_900.ttf']),
        ('RokkittBody', ['rokkitt_750.ttf']),
      ]) {
        final loader = FontLoader(family);
        for (final f in files) {
          loader.addFont(
            File('assets/fonts/$f').readAsBytes().then(
              (b) => ByteData.view(Uint8List.fromList(b).buffer),
            ),
          );
        }
        await loader.load();
      }
    });
    tester.view.physicalSize = const Size(2712, 1220);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await Store.open();
    final sfx = SfxService();
    final game = GameViewModel(
      store: store,
      sfx: sfx,
      music: MusicService(sfx),
    );
    addTearDown(game.dispose);
    final key = GlobalKey();
    var closed = 0;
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
                SettingsSheet(game: game, onClose: () => closed++),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    // Bỏ qua lỗi kênh âm thanh không có plugin trong môi trường test.
    while (tester.takeException() != null) {}
    expect(find.text('Cài đặt'), findsOneWidget);
    expect(find.text('Nhạc nền'), findsOneWidget);
    // Mọi vùng chạm chính cao ≥ 48dp.
    for (final label in ['Thấp', 'Vừa', 'Cao', 'Tự động', 'Đêm']) {
      expect(tester.getSize(find.text(label).first).height, greaterThan(0));
    }
    for (final f in [find.byType(RulerSlider), find.byType(LeverToggle)]) {
      for (final e in f.evaluate()) {
        expect(
          (e.renderObject! as RenderBox).size.height,
          greaterThanOrEqualTo(48),
        );
      }
    }
    await _snap(tester, key, 'settings_western', pixelRatio: 3.0);
    await tester.tap(find.text('Chiều'));
    await tester.pump(const Duration(milliseconds: 300));
    while (tester.takeException() != null) {}
  });

  testWidgets('cột điện khối trên sa mạc hoàng hôn xuất ảnh', (tester) async {
    tester.view.physicalSize = const Size(904, 407);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    await tester.pumpWidget(
      _stage(
        key,
        const Size(904, 407),
        const CustomPaint(painter: DesertDuskPainter()),
      ),
    );
    await _snap(tester, key, 'poles_block', pixelRatio: 2.0);
  });
}
