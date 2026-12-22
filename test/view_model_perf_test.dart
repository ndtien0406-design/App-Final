// Hiệu năng & bộ nhớ ở tầng GameViewModel: lịch sử hoàn tác gọn có giới hạn,
// lưu nháp gộp nhịp (không mất dữ liệu), bộ nhớ đệm theo cầu, giải phóng khi
// rời màn, phân tích điểm yếu chạy nền (isolate) có hủy/dùng tạm kết quả cũ.
@Tags(['slow'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/ui/view_models/analysis_job.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';

import 'support/core_probe.dart';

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

Future<(GameViewModel, Store)> _newGame([int levelId = 1]) async {
  SharedPreferences.setMockInitialValues({'last_level': levelId});
  _mockAudioChannels();
  final store = await Store.open();
  final sfx = SfxService();
  final game = GameViewModel(store: store, sfx: sfx, music: MusicService(sfx));
  return (game, store);
}

Future<void> _until(bool Function() ok, {int ms = 8000}) async {
  final sw = Stopwatch()..start();
  while (!ok() && sw.elapsedMilliseconds < ms) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('lịch sử hoàn tác', () {
    test('giới hạn $kUndoDepth bước, bỏ bước cũ nhất, undo/redo vẫn đúng', () async {
      final (game, _) = await _newGame(12);
      addTearDown(game.dispose);
      final level = game.level;
      final a = level.presetEvidence!.successful;
      final b = denseDesign(level, target: a.length + 6);
      // 260 thao tác nạp xen kẽ hai thiết kế.
      for (var i = 0; i < 260; i++) {
        game.loadPreset(i.isEven ? a : b, 'x$i');
      }
      var undone = 0;
      while (game.canUndo) {
        game.undo();
        undone++;
        if (undone > 1000) break;
      }
      expect(undone, kUndoDepth);
      var redone = 0;
      while (game.canRedo) {
        game.redo();
        redone++;
        if (redone > 1000) break;
      }
      expect(redone, kUndoDepth);
      // Sau 260 lần nạp (lần cuối là i=259: lẻ -> b).
      expect(game.beams.length, b.length);
    });

    test('rời màn trả lại bộ nhớ: lịch sử và phân tích được dọn', () async {
      final (game, _) = await _newGame(1);
      addTearDown(game.dispose);
      game.loadPreset(game.level.presetEvidence!.successful, 'm');
      game.toggleAnalysis();
      expect(game.canUndo, isTrue);
      expect(game.stressMap, isNotEmpty);
      game.goTo(AppScreen.map);
      expect(game.canUndo, isFalse);
      expect(game.stressMap, isEmpty);
      expect(game.braceHints, isEmpty);
    });
  });

  group('lưu nháp gộp nhịp', () {
    test('nhiều lần sửa liên tiếp chỉ ghi sau khi yên, nội dung là bản cuối', () async {
      final (game, store) = await _newGame(1);
      addTearDown(game.dispose);
      final ok = game.level.presetEvidence!.successful;
      game.loadPreset(ok.take(2).toList(), 'a');
      game.loadPreset(ok, 'b');
      // Chưa ghi ngay (đang gộp nhịp).
      expect(store.progress(1).savedBeams, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(store.progress(1).savedBeams.length, ok.length);
    });

    test('rời màn / dispose ghi ngay, không mất bản nháp', () async {
      final (game, store) = await _newGame(1);
      final ok = game.level.presetEvidence!.successful;
      game.loadPreset(ok, 'b');
      expect(store.progress(1).savedBeams, isEmpty);
      game.goTo(AppScreen.menu);
      expect(store.progress(1).savedBeams.length, ok.length);

      game.loadPreset(ok.take(3).toList(), 'c');
      game.dispose();
      expect(store.progress(1).savedBeams.length, 3);
    });

    test('mở lại màn với resumeDraft thấy ngay nháp vừa sửa', () async {
      final (game, store) = await _newGame(1);
      addTearDown(game.dispose);
      final ok = game.level.presetEvidence!.successful;
      game.loadPreset(ok, 'b');
      game.play(game.level, showIntro: false, resumeDraft: true);
      game.openLevel(game.levelEntry!);
      expect(store.progress(1).savedBeams.length, ok.length);
      expect(game.beams.length, ok.length);
    });
  });

  group('bộ nhớ đệm theo cầu', () {
    test('runBlockReason / joints / hiddenHintIds không tính lại khi cầu không đổi', () async {
      final (game, _) = await _newGame(1);
      addTearDown(game.dispose);
      game.loadPreset(game.level.presetEvidence!.successful, 'm');
      expect(identical(game.joints, game.joints), isTrue);
      expect(identical(game.hiddenHintIds, game.hiddenHintIds), isTrue);
      expect(game.runBlockReason, game.runBlockReason);
      final before = game.joints;
      game.loadPreset(const [], 'trống');
      expect(identical(game.joints, before), isFalse);
      expect(game.runBlockReason, isNotNull); // cầu rỗng không chạy được
    });
  });

  group('phân tích điểm yếu chạy nền', () {
    setUp(() => BackgroundRunner.enabled = true);
    tearDown(() => BackgroundRunner.enabled = false);

    test('kết quả từ isolate bằng kết quả đồng bộ, không chặn luồng chính', () async {
      final (game, _) = await _newGame(12);
      addTearDown(game.dispose);
      final design = denseDesign(game.level, target: 60);
      game.loadPreset(design, 'dày');
      var notified = 0;
      game.addListener(() => notified++);
      game.toggleAnalysis();
      expect(game.analysisBusy, isTrue, reason: 'phải chạy nền, trả về ngay');
      expect(game.stressMap, isEmpty);
      await _until(() => !game.analysisBusy && game.stressMap.isNotEmpty);
      final want = EditOps.stress(game.level, game.beams);
      expect(game.stressMap.length, want.length);
      for (final e in want.entries) {
        expect(game.stressMap[e.key], e.value);
      }
      expect(notified, greaterThan(0));
      expect(game.analysisMs, greaterThanOrEqualTo(0));
    });

    test('sửa cầu khi đang tính: kết quả cũ dùng tạm, rồi tính lại bản mới', () async {
      final (game, _) = await _newGame(12);
      addTearDown(game.dispose);
      final level = game.level;
      final a = level.presetEvidence!.successful;
      final b = denseDesign(level, target: a.length + 12);
      game.loadPreset(a, 'a');
      game.toggleAnalysis();
      expect(game.analysisBusy, isTrue);
      game.loadPreset(b, 'b'); // sửa ngay khi isolate đang chạy
      final ids = {for (final x in b) x.id};
      await _until(
        () =>
            !game.analysisBusy &&
            game.stressMap.keys.toSet().containsAll(ids) &&
            game.stressMap.length == ids.length,
      );
      expect(game.stressMap.keys.toSet(), ids);
      final want = EditOps.stress(game.level, game.beams);
      for (final e in want.entries) {
        expect(game.stressMap[e.key], e.value);
      }
    });

    test('tắt phân tích hoặc dispose khi đang tính không ném lỗi và bỏ kết quả', () async {
      final (game, _) = await _newGame(12);
      game.loadPreset(denseDesign(game.level, target: 60), 'dày');
      game.toggleAnalysis();
      expect(game.analysisBusy, isTrue);
      game.toggleAnalysis(); // tắt
      await _until(() => !game.analysisBusy);
      expect(game.stressMap, isEmpty, reason: 'kết quả tắt giữa chừng bị bỏ');

      game.toggleAnalysis();
      expect(game.analysisBusy, isTrue);
      game.dispose(); // isolate chạy xong sau dispose: không được notify
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
  });
}
