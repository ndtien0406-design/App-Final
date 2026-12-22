// Màn chọn màn: một tấm bản đồ kho báu chứa cả 10 màn. Dựng ra PNG 2712x1220
// (docs/previews/) cho ba kịch bản: mới chơi, đã qua 3 màn, đã qua hết.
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
import 'package:xuong_cau_flutter/scene/river_map.dart';
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'package:xuong_cau_flutter/ui/views/menu_screens.dart';

/// Số màn trong bộ màn chính (6 màn Hẻm Đá Đỏ + các màn Đèo Tuyết).
final int _n = Levels.all.length;

String _progress(int stars) => '{"done":true,"stars":$stars,"beams":[]}';

/// Tiến độ giả: id -> số sao (đã qua). `last` là màn đang chọn.
Map<String, Object> _prefs(Map<int, int> done, int last) => {
  for (final e in done.entries)
    ((e.key >= 1 && e.key <= 6) ? 'p2_${e.key}' : 'progress_${e.key}'):
        _progress(e.value),
  'last_level': last,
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

Future<GameViewModel> _pumpMap(
  WidgetTester tester,
  GlobalKey key,
  Map<String, Object> prefs,
) async {
  SharedPreferences.setMockInitialValues(prefs);
  tester.view.physicalSize = const Size(2712, 1220);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = await Store.open();
  final sfx = SfxService()..muted = true; // không cần plugin âm thanh
  final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
  addTearDown(game.dispose);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(904, 406.67)),
        child: RepaintBoundary(
          key: key,
          child: LevelMapScreen(game: game),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 700));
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

/// Khung (đã tính cả co giãn) của một widget trên màn hình, đơn vị dp.
Rect _rect(WidgetTester tester, Finder f) =>
    Rect.fromPoints(tester.getTopLeft(f.first), tester.getBottomRight(f.first));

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

  testWidgets('mới chơi: mọi màn một bản đồ, chỉ màn 1 mở', (tester) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    final game = await _pumpMap(tester, key, _prefs({}, 0));

    expect(
      find.text('Hẻm Đá Đỏ'),
      findsNothing,
    ); // nhãn vẽ trên giấy, không phải tab
    expect(find.text('Màn tự tạo'), findsOneWidget);
    expect(find.text('0/$_n màn đã qua'), findsOneWidget);
    expect(find.text('0/${_n * 3}'), findsOneWidget);
    for (var i = 1; i <= _n; i++) {
      expect(find.text('$i'), findsOneWidget);
    }

    // Lề an toàn ≥ 24dp ở mọi mép, vùng chạm ≥ 48dp, không chồng nhau.
    const screen = Rect.fromLTWH(0, 0, 904, 406.67);
    final safe = screen.deflate(24);
    final stations = <Rect>[];
    for (final l in Levels.all) {
      // Thẻ truy nã (màn đang chọn) có thể lặp lại tên: điểm màn là cái sau cùng.
      final tag = find.text(l.title).last;
      expect(find.text(l.title), findsWidgets, reason: 'tên màn ${l.id}');
      final gesture = find
          .ancestor(of: tag, matching: find.byType(GestureDetector))
          .first;
      final r = _rect(tester, gesture);
      stations.add(r);
      expect(r.width, greaterThanOrEqualTo(48));
      expect(r.height, greaterThanOrEqualTo(48));
      expect(safe.contains(r.topLeft), isTrue, reason: 'màn ${l.id} sát mép');
      expect(
        safe.contains(r.bottomRight),
        isTrue,
        reason: 'màn ${l.id} sát mép',
      );
    }
    for (var i = 0; i < stations.length; i++) {
      for (var j = i + 1; j < stations.length; j++) {
        expect(stations[i].overlaps(stations[j]), isFalse, reason: '$i đè $j');
      }
    }
    for (final f in [
      find.byWidgetPredicate((w) => w is SquareButton),
      find.byType(SecondaryButton),
    ]) {
      final r = _rect(tester, f);
      expect(safe.contains(r.topLeft) && safe.contains(r.bottomRight), isTrue);
      expect(r.height, greaterThanOrEqualTo(48));
    }

    // Màn khóa: bấm hiện thông báo, không vào chơi; màn 1 mở thì vào chơi.
    await tester.tap(find.text('5'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Qua màn 4 để mở'), findsOneWidget);
    expect(game.levelEntry, isNull);
    await tester.pump(const Duration(milliseconds: 2400));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('1'));
    await tester.pump(const Duration(milliseconds: 100));
    while (tester.takeException() != null) {}
    expect(game.levelEntry?.level.id, 1);
    game.endLevelEntry(game.levelEntry!);
    await tester.pump(const Duration(milliseconds: 300));
    while (tester.takeException() != null) {}

    await _snap(tester, key, 'level_map_new');
    await tester.pump(const Duration(milliseconds: 100));
    while (tester.takeException() != null) {}
  });

  testWidgets('đã qua 3 màn: màn 4 đang chọn, mở tới màn 4', (tester) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    final game = await _pumpMap(tester, key, _prefs({1: 3, 2: 2, 3: 3}, 4));

    expect(game.level.id, 4);
    expect(find.text('3/$_n màn đã qua'), findsOneWidget);
    expect(find.text('8/${_n * 3}'), findsOneWidget);
    expect(find.text('ĐÃ BẮT'), findsNWidgets(3));
    // Thẻ truy nã chi tiết của màn đang chọn.
    expect(find.text('TRUY NÃ'), findsOneWidget);
    expect(find.text('Thưởng \$${game.level.budget}'), findsOneWidget);
    expect(find.text('MÀN 4'), findsOneWidget);
    await _snap(tester, key, 'level_map_3done');
  });

  testWidgets('đã qua hết, mọi màn có tem ĐÃ BẮT', (tester) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    final game = await _pumpMap(tester, key, {
      ..._prefs({for (var i = 1; i <= _n; i++) i: 1 + i % 3}, _n),
    });

    expect(game.level.id, _n);
    expect(find.text('$_n/$_n màn đã qua'), findsOneWidget);
    // Mỗi màn một tem, cộng tem trên thẻ truy nã của màn đang chọn.
    expect(find.text('ĐÃ BẮT'), findsNWidgets(_n + 1));
    await _snap(tester, key, 'level_map_all');
  });

  testWidgets('Màn tự tạo mở thành danh sách riêng và đóng lại được', (
    tester,
  ) async {
    await _loadFonts(tester);
    final key = GlobalKey();
    await _pumpMap(tester, key, _prefs({}, 0));
    await tester.tap(find.text('Màn tự tạo'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Màn của bạn'), findsOneWidget);
    expect(find.text('Tạo màn mới'), findsOneWidget);
    await _snap(tester, key, 'level_map_custom');
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is SquareButton && w.label == 'Đóng danh sách',
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Màn của bạn'), findsNothing);
    while (tester.takeException() != null) {}
  });

  testWidgets(
    'bố cục theo số màn bất kỳ (8–14 màn, giả lập 12 màn): không chồng, không sát mép',
    (tester) async {
      for (final size in const [Size(856, 302), Size(760, 250)]) {
        for (var n = 8; n <= 14; n++) {
          final lay = TreasureMapLayout(size, n);
          expect(lay.nodes.length, n);
          const w = TreasureMapLayout.stationWidth;
          const h = TreasureMapLayout.stationHeight;
          final inner = (Offset.zero & size).deflate(6).inflate(0.5);
          final rects = [
            for (final p in lay.nodes)
              Rect.fromLTWH(
                p.dx - w * lay.scale / 2,
                p.dy - TreasureMapLayout.badgeCenter * lay.scale,
                w * lay.scale,
                h * lay.scale,
              ),
          ];
          for (var i = 0; i < n; i++) {
            final tag = 'n=$n $size màn ${i + 1}';
            expect(inner.contains(rects[i].topLeft), isTrue, reason: tag);
            expect(inner.contains(rects[i].bottomRight), isTrue, reason: tag);
            expect(rects[i].left, greaterThan(lay.poster.right), reason: tag);
            for (var j = i + 1; j < n; j++) {
              expect(
                rects[i].overlaps(rects[j]),
                isFalse,
                reason: '$tag đè ${j + 1}',
              );
            }
          }
        }
      }
    },
  );

  testWidgets('bản đồ vẽ được với 12 màn giả lập (không cần Levels.all)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(856, 302);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: RiverMapWidget(
          count: 12,
          openCount: 12,
          regions: [
            MapRegion('Hẻm Đá Đỏ', 0),
            MapRegion('Đèo Tuyết', 6, snowy: true),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
