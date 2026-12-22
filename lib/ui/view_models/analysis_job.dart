// Việc nặng chạy nền: phân tích điểm yếu (ứng suất tĩnh) + gợi ý chống chéo.
//
// Trên điện thoại (Android/iOS/desktop) chạy ở isolate riêng qua `compute` nên
// kéo thả không bị giật; trên web (không có isolate) và trong test thì chạy
// ngay trên luồng chính (đồng bộ, xác định) — xem [BackgroundRunner.enabled].
import 'package:flutter/foundation.dart';

import '../../core/api.dart';

/// Đầu vào gửi sang isolate: chỉ những gì cần để tính.
class AnalysisRequest {
  const AnalysisRequest(this.level, this.beams, this.braceMaterial);

  final Level level;
  final List<Beam> beams;
  final BridgeMaterial braceMaterial;
}

class AnalysisResult {
  const AnalysisResult(this.stress, this.braces, this.micros);

  final Map<String, double> stress;
  final List<BraceSuggestion> braces;

  /// Thời gian tính thật (micro giây) trong isolate.
  final int micros;
}

/// Hàm cấp cao nhất (bắt buộc cho `compute`): tính ứng suất + gợi ý chống chéo.
AnalysisResult computeAnalysis(AnalysisRequest r) {
  final sw = Stopwatch()..start();
  final stress = EditOps.stress(r.level, r.beams);
  final braces = EditOps.suggestBraces(
    r.level,
    r.beams,
    r.braceMaterial,
    () => 'hint',
  );
  return AnalysisResult(stress, braces, sw.elapsedMicroseconds);
}

class BackgroundRunner {
  const BackgroundRunner._();

  /// Bật chạy nền bằng isolate. Mặc định tắt trên web; test đặt false (xem
  /// `test/flutter_test_config.dart`) để kết quả đồng bộ và xác định.
  static bool enabled = !kIsWeb;

  /// Chạy [task] trên isolate nền (hoặc trực tiếp khi [enabled] = false).
  static Future<R> run<A, R>(R Function(A) task, A arg) async {
    if (!enabled) return task(arg);
    return compute<A, R>(task, arg);
  }
}
