// Giàn test cho hoạt cảnh chuyển màn: dựng app thật 904x406dp, chụp "filmstrip"
// (10 khung đều theo thời gian) rồi ghép thành một ảnh PNG để xem bằng mắt.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

void mockAudioChannels() {
  const channels = [
    MethodChannel('xyz.luan/audioplayers'),
    MethodChannel('xyz.luan/audioplayers.global'),
  ];
  for (final ch in channels) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, (call) async => null);
  }
}

Future<void> loadWesternFonts(WidgetTester tester) async {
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

/// Bơm khung hình theo bước [stepMs] cho đủ [totalMs] mili giây giả lập.
Future<void> pumpMs(WidgetTester tester, int totalMs, {int stepMs = 20}) async {
  await tester.pump();
  for (var elapsed = 0; elapsed < totalMs; elapsed += stepMs) {
    await tester.pump(Duration(milliseconds: stepMs));
  }
}

class TransitionRig {
  TransitionRig(this.game, this.key);
  final GameViewModel game;
  final GlobalKey key;

  static Future<TransitionRig> start(
    WidgetTester tester, {
    Map<String, Object> prefs = const {},
  }) async {
    tester.view.physicalSize = const Size(2712, 1220);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(prefs);
    mockAudioChannels();
    await loadWesternFonts(tester);
    final store = await Store.open();
    final sfx = SfxService();
    final game = GameViewModel(
      store: store,
      sfx: sfx,
      music: MusicService(sfx),
    );
    addTearDown(game.dispose);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: XuongCauApp(game: game),
      ),
    );
    await pumpMs(tester, 3000, stepMs: 50);
    return TransitionRig(game, key);
  }

  Future<ui.Image> capture(WidgetTester tester, {double pixelRatio = 1.0}) {
    return tester
        .runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          return boundary.toImage(pixelRatio: pixelRatio);
        })
        .then((i) => i!);
  }

  Future<void> savePng(WidgetTester tester, String path, ui.Image image) async {
    await tester.runAsync(() async {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final f = File(path)..createSync(recursive: true);
      f.writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  /// Chụp [frames] khung, khung k ở mili giây `startMs + k * (endMs-startMs)/(frames-1)`
  /// tính từ lúc gọi, rồi ghép thành ảnh [path] (5 cột). Mỗi khung có nhãn thời gian.
  /// Trả về các khung (đã tách) để test dùng thêm.
  Future<List<ui.Image>> filmstrip(
    WidgetTester tester,
    String path, {
    required int endMs,
    int startMs = 100,
    int frames = 10,
    int stepMs = 20,
    int cols = 5,
    double cellWidth = 640,
    double shotRatio = 1.0,
  }) async {
    final times = [
      for (var k = 0; k < frames; k++)
        startMs + ((endMs - startMs) * k / (frames - 1)).round(),
    ];
    final shots = <ui.Image>[];
    var clock = 0;
    for (final t in times) {
      while (clock + stepMs <= t) {
        await tester.pump(const Duration(milliseconds: 20));
        clock += stepMs;
      }
      if (clock < t) {
        await tester.pump(Duration(milliseconds: t - clock));
        clock = t;
      }
      shots.add(await capture(tester, pixelRatio: shotRatio));
    }
    await savePng(
      tester,
      path,
      await _sheet(tester, shots, times, cols: cols, cellWidth: cellWidth),
    );
    return shots;
  }

  Future<ui.Image> _sheet(
    WidgetTester tester,
    List<ui.Image> shots,
    List<int> times, {
    required int cols,
    required double cellWidth,
  }) async {
    final aspect = shots.first.height / shots.first.width;
    final cellH = cellWidth * aspect;
    const gap = 8.0;
    const labelH = 22.0;
    final rows = (shots.length / cols).ceil();
    final w = cols * cellWidth + (cols + 1) * gap;
    final h = rows * (cellH + labelH) + (rows + 1) * gap;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()..color = const Color(0xFF202020),
    );
    for (var i = 0; i < shots.length; i++) {
      final cx = gap + (i % cols) * (cellWidth + gap);
      final cy = gap + (i ~/ cols) * (cellH + labelH + gap);
      final src = Rect.fromLTWH(
        0,
        0,
        shots[i].width.toDouble(),
        shots[i].height.toDouble(),
      );
      canvas.drawImageRect(
        shots[i],
        src,
        Rect.fromLTWH(cx, cy + labelH, cellWidth, cellH),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final pb = ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: 15))
        ..pushStyle(
          ui.TextStyle(
            color: const Color(0xFFFFFFFF),
            fontFamily: 'RokkittBody',
          ),
        )
        ..addText('#${i + 1}  t = ${(times[i] / 1000).toStringAsFixed(2)} s');
      final para = pb.build()
        ..layout(const ui.ParagraphConstraints(width: 300));
      canvas.drawParagraph(para, Offset(cx + 4, cy + 2));
    }
    return recorder.endRecording().toImage(w.round(), h.round());
  }
}
