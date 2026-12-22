// Chụp ảnh minh chứng cho báo cáo (Topic 25) ngay trên điện thoại thật.
//
// Chạy bằng tool/run_spec_walkthrough.ps1, hai lượt:
//   1) SPEC_PHASE=build   : chơi theo từng yêu cầu của đề, chụp ảnh đánh số, rồi
//                           để lại một bản vẽ dở + một màn đã qua trong DB thử.
//   2) SPEC_PHASE=restore : app được tắt hẳn và mở lại, nạp lại cùng DB thử và
//                           chụp ảnh bản nháp / màn đã qua / lời giải rẻ nhất.
//
// An toàn dữ liệu: dùng một tệp SQLite RIÊNG (spec_walkthrough.db) trong thư
// mục databases của app, và KHÔNG chạm DB thật (xuong_cau.db). Không gọi nạp
// dữ liệu mẫu hay xóa dữ liệu chơi của hồ sơ thật.
//
// Ảnh do binding.takeScreenshot chụp; test_driver/spec_screenshots_driver.dart
// ghi thành PNG đánh số vào tool/screenshots/spec/ kèm manifest.md.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/data/audio_service.dart';
import 'package:xuong_cau_flutter/data/db/sqlite_backend.dart';
import 'package:xuong_cau_flutter/data/store.dart';
import 'package:xuong_cau_flutter/main.dart';
import 'package:xuong_cau_flutter/scene/glb_loader.dart';
import 'package:xuong_cau_flutter/scene/quarry_scene.dart' show CameraMode;
import 'package:xuong_cau_flutter/ui/theme/western_theme.dart';
import 'package:xuong_cau_flutter/ui/view_models/game_view_model.dart';
import 'package:xuong_cau_flutter/ui/views/build_overlay.dart';

const String _phase = String.fromEnvironment(
  'SPEC_PHASE',
  defaultValue: 'build',
);
const String _dbFile = 'spec_walkthrough.db';

/// > 0: chế độ dự phòng "screencap". Test KHÔNG gọi takeScreenshot mà in dòng
/// `SPEC_SHOT ...` rồi giữ nguyên khung hình trong ngần ấy ms để
/// tool/run_spec_walkthrough.ps1 -UseScreencap chụp bằng `adb exec-out screencap`.
const int _holdMs = int.fromEnvironment('SPEC_HOLD_MS');

Level get _l1 => Levels.all.first;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('spec walkthrough [$_phase]', (tester) async {
    final walk = _Walk(binding, tester);
    final path = p.join(await getDatabasesPath(), _dbFile);
    if (_phase == 'build') {
      await deleteDatabase(path); // luôn bắt đầu từ hồ sơ thử trống
    }
    await GlbVehicleCache.preloadAll();
    final store = await Store.open(
      backend: await SqliteStoreBackend.open(path: path),
      migrateLegacy: false,
    );
    expect(
      store.backend.name,
      'sqlite',
      reason: 'phải chạy trên SQLite thật của máy',
    );
    final sfx = SfxService();
    final game = GameViewModel(
      store: store,
      sfx: sfx,
      music: MusicService(sfx),
    );
    walk.game = game;

    await tester.pumpWidget(XuongCauApp(game: game));
    if (_holdMs == 0) {
      await binding.convertFlutterSurfaceToImage(); // bắt buộc trên Android
    }
    await walk.pump(900);

    if (_phase == 'restore') {
      await _restorePhase(walk, store, path);
    } else {
      await _buildPhase(walk, store);
    }
    expect(walk.problems, isEmpty, reason: walk.problems.join('\n'));
  });
}

// ---------------------------------------------------------------------------
// Lượt 1: chơi và chụp theo từng yêu cầu
// ---------------------------------------------------------------------------
Future<void> _buildPhase(_Walk w, Store store) async {
  final g = w.game;
  final ev = _l1.presetEvidence!;

  // ---- Khởi động và điều hướng (REQ-G2) ----
  await w.shot('khoi-dong', 'G2', 'App vừa mở: ra màn hình chính, không treo.');
  await w.shot('menu-chinh', 'G2', 'Menu chính: Chơi tiếp, Sổ thành tích, Hồ sơ, Cài đặt.');
  g.goTo(AppScreen.map);
  await w.pump(900);
  w.check(g.screen == AppScreen.map, 'không mở được bản đồ màn');
  await w.shot('ban-do-12-man', 'REQ-1/G2', 'Bản đồ 12 màn, mỗi màn một ải khác nhau.');

  // ---- Vào màn 1 ----
  g.play(_l1, showIntro: false);
  await w.pump(1800);
  await w.tapAt(const Offset(300, 300));
  g.tutorial.skip();
  await w.pump(500);
  w.check(g.screen == AppScreen.play, 'không vào được màn 1');
  await w.shot('man-1-khoi-dau', 'REQ-1', 'Màn 1 (Khe Vực Hẹp): A và B hai bờ, ngân sách \$1180.');

  // ---- REQ-2: chạm hai neo thêm thanh ----
  await w.tapAnchor(0, 2);
  await w.tapAnchor(1, 2);
  w.check(g.beams.length == 1, 'chạm hai neo chưa thêm được thanh');
  await w.shot('them-thanh-cham-hai-neo', 'REQ-2', 'Chạm neo A rồi neo kế bên: thêm một thanh mặt đường (\$100).');
  await w.tapAnchor(1, 2);
  await w.tapAnchor(2, 2);
  await w.shot('hud-chi-phi-ngan-sach', 'REQ-4', 'Thanh thứ hai: HUD Đã dùng/Còn lại đổi ngay (\$200, còn \$980).');

  // Bảng kê vật tư ngay lúc đang xây (chưa Test).
  await w.tapKey('open-materials');
  await w.pump(500);
  await w.shot('bang-ke-vat-tu-truoc-khi-test', 'REQ-7', 'Bảng kê vật tư: từng thanh, giá thanh, phụ phí neo, tổng — mở được trước khi chạy Test.');
  g.panel = null;
  await w.pump(400);

  // ---- REQ-3: lý do từ chối ----
  await w.tapAnchor(1, 2);
  await w.tapAnchor(2, 2);
  w.check(g.beams.length == 2, 'thanh trùng không được thêm');
  await w.shot('tu-choi-thanh-trung', 'REQ-3', 'Chạm lại đúng hai neo đã nối: từ chối, nêu lý do "Đã có thanh ở đây."');
  g.setMessage('');
  await w.pump(300);
  await w.dragAnchor(0, 2, 2.6, 2);
  w.check(g.beams.length == 2, 'thanh quá dài không được thêm');
  await w.shot('tu-choi-thanh-qua-dai', 'REQ-3', 'Kéo từ neo ra quá xa: từ chối, nêu giới hạn độ dài ("Tối đa 1.2 ô.").');
  g.setMessage('');
  g.material = BridgeMaterial.wood;
  await w.pump(300);
  await w.tapAnchor(0, 3);
  await w.tapAt(w.at(-1.0, 1.0));
  await w.pump(300);
  await w.shot('tu-choi-xuyen-dat', 'REQ-3', 'Thanh xuyên đất / vật cản: từ chối, nêu lý do.');
  g.setMessage('');
  g.material = BridgeMaterial.road;

  // ---- REQ-2: chọn thanh để xóa, hoàn tác ----
  final before = g.beams.length;
  await w.tapAt(w.at(1.5, 2.0));
  await w.pump(300);
  await w.shot('chon-thanh-de-xoa', 'REQ-2', 'Chạm giữa thanh để chọn (thanh sáng lên).');
  await w.tapChip('Xóa phần chọn');
  w.check(g.beams.length == before - 1, 'xóa thanh đã chọn không có tác dụng');
  await w.shot('da-xoa-thanh', 'REQ-2/4', 'Đã xóa thanh: HUD cập nhật ngân sách còn lại.');
  await w.tapChip('Hoàn tác');
  w.check(g.beams.length == before, 'Hoàn tác không trả lại thanh');
  await w.shot('hoan-tac', 'REQ-2/4', 'Hoàn tác: thanh quay lại, chi phí và ngân sách cập nhật.');

  // ---- REQ-5/7: ba thiết kế minh chứng ----
  g.loadPreset(ev.disconnected, 'đứt');
  await w.pump(500);
  await w.tapKey('check-bridge');
  await w.shot('test-khong-noi-lien', 'REQ-5/7', 'Minh chứng (i): thiết kế đứt. Nút Kiểm tra nêu điều kiện, đánh dấu đỏ chỗ đứt.');

  g.loadPreset(ev.overBudget, 'vượt');
  await w.pump(500);
  await w.tapKey('check-bridge');
  await w.shot('test-noi-lien-vuot-ngan-sach', 'REQ-5/7', 'Minh chứng (ii): nối liền nhưng vượt ngân sách \$124 (tổng \$1304/\$1180).');
  await w.tapKey('open-materials');
  await w.pump(500);
  await w.shot('bang-ke-vuot-ngan-sach', 'REQ-7', 'Bảng kê của thiết kế vượt ngân sách: cộng cột Chi phí ra \$1304.');
  g.panel = null;
  await w.pump(300);

  g.loadPreset(ev.successful, 'đạt');
  await w.pump(500);
  await w.tapKey('check-bridge');
  w.check(g.validatedRoute.isNotEmpty, 'Kiểm tra không tô sáng đường hợp lệ');
  await w.shot('test-thanh-cong-duong-sang', 'REQ-5/7', 'Minh chứng (iii): đạt trong ngân sách; đường nối hai bờ sáng xanh, giữ nguyên tới khi sửa cầu.');
  await w.tapKey('open-materials');
  await w.pump(500);
  await w.shot('bang-ke-tong-chi-phi', 'REQ-7', 'Bảng kê thiết kế đạt: tổng \$984 khớp HUD, còn \$196.');
  g.panel = null;
  await w.pump(300);

  // ---- REQ-8: xe chạy theo đường đã kiểm chứng, xoay cầu khi chạy ----
  g.runTest();
  await w.pump(2600);
  await w.shot('xe-chay-3d', 'REQ-8', 'Xe chạy theo đường đã kiểm chứng (3D).');
  await w.dragAt(const Offset(420, 220), const Offset(170, -60));
  await w.pump(500);
  await w.shot('xoay-camera-khi-xe-chay', 'REQ-8', 'Kéo một ngón khi xe đang chạy: xoay cầu, xe vẫn chạy.');
  g.cameraMode = CameraMode.follow;
  await w.pump(1200);
  await w.shot('camera-bam-xe', 'REQ-8', 'Góc nhìn "Bám xe"; vẫn kéo xoay được.');
  for (var i = 0; i < 900 && g.outcome == null; i++) {
    await w.pump(100);
  }
  await w.pump(1200);
  w.check(g.outcome?.passed ?? false, 'màn 1 không thắng bằng thiết kế mẫu');
  await w.shot('bang-ket-qua', 'REQ-5/6/7', 'Bảng kết quả sau khi xe qua cầu: sao, tổng chi phí, danh sách thanh.');

  // ---- Lưu lời giải rẻ nhất + bản nháp dở dang ----
  g.panel = null;
  await w.pump(300);
  g.loadPreset(ev.disconnected, 'đứt');
  await w.pump(600);
  await w.shot('ban-nhap-do-dang', 'REQ-6', 'Bản vẽ dở (2 thanh) sẽ được lưu; sau khi tắt hẳn app sẽ khôi phục.');
  g.goTo(AppScreen.menu); // xả bản nháp xuống SQLite
  await w.pump(800);
  await store.flush();
  w.check(store.bestSolution(1).isNotEmpty, 'chưa có lời giải rẻ nhất của màn 1');
  w.check(store.progress(1).savedBeams.length == 2, 'bản nháp chưa được lưu');

  // ---- Màn 2 và 3: khác điểm đầu/cuối, vật cản, ngân sách ----
  for (final n in [2, 3]) {
    final lv = Levels.all[n - 1];
    g.goTo(AppScreen.map);
    await w.pump(700);
    g.play(lv, showIntro: false);
    await w.pump(1800);
    await w.tapAt(const Offset(300, 300));
    g.tutorial.skip();
    await w.pump(500);
    final a = lv.anchors.firstWhere((x) => x.id == lv.startAnchorId);
    final b = lv.anchors.firstWhere((x) => x.id == lv.endAnchorId);
    await w.shot(
      'man-$n',
      'REQ-1',
      '${lv.name}: A(${a.x}, ${a.y}) -> B(${b.x}, ${b.y}), ngân sách \$${lv.budget}, vật cản và vật liệu khác màn 1.',
    );
  }
  g.goTo(AppScreen.menu);
  await w.pump(800);

  // ---- REQ-G3: kiểm tra dữ liệu nhập ----
  g.editing = null;
  g.panel = AppPanel.editor;
  await w.pump(900);
  final nameField = find.byType(EditableText).first;
  await w.tester.enterText(nameField, '');
  await w.pump(300);
  await w.shot('trinh-chinh-ten-rong', 'REQ-G3', 'Trình tạo màn: tên rỗng -> lỗi ngay tại ô, nút Lưu bị khóa.');
  await w.tester.enterText(nameField, 'a' * 55);
  await w.pump(300);
  await w.shot('trinh-chinh-ten-qua-dai', 'REQ-G3', 'Tên quá 40 ký tự -> báo "dài quá 15 ký tự", bộ đếm 55/40.');
  await w.tester.enterText(nameField, 'Cầu 😀 lạ');
  await w.pump(300);
  await w.shot('trinh-chinh-ky-tu-la', 'REQ-G3', 'Ký tự lạ (emoji) -> báo lỗi tại ô.');
  g.panel = null;
  await w.pump(400);

  g.panel = AppPanel.settings;
  await w.pump(900);
  await w.shot('cai-dat', 'REQ-G4', 'Cài đặt: âm thanh, chế độ xây, Tên cậu thợ.');
  final profileField = find.byType(EditableText);
  if (profileField.evaluate().isNotEmpty) {
    await w.tester.ensureVisible(profileField.first);
    await w.pump(200);
    await w.tester.enterText(profileField.first, 'x');
    await w.pump(300);
    await w.shot('cai-dat-ten-cau-tho-loi', 'REQ-G3', 'Tên cậu thợ chỉ 1 ký tự -> báo lỗi tại ô, nút Lưu tên bị khóa.');
    await w.tester.enterText(profileField.first, 'Cậu Ba Mộc');
    await w.pump(300);
    await w.tapText('Lưu tên');
    await w.shot('cai-dat-ten-cau-tho-luu', 'REQ-G3/G4', 'Tên hợp lệ -> "Đã lưu tên" (lưu vào SQLite).');
  }
  g.panel = null;
  await w.pump(500);

  await w.tapSquare('Hồ sơ');
  await w.pump(900);
  await w.shot('ho-so', 'REQ-6/G4', 'Hồ sơ: tên cậu thợ, số màn qua, số sao, lượt chơi.');
  await w.tapText('Thành tích', warn: false);
  await w.pump(700);
  await w.shot('so-thanh-tich', 'REQ-6', 'Sổ thành tích.');

  // Chốt: nhờ dữ liệu này lượt 2 kiểm tra khôi phục.
  await store.flush();
  w.note('Đã lưu: màn 1 qua, lời giải rẻ nhất \$${store.bestSolution(1).fold<int>(0, (a, b) => a + b.cost)}, bản nháp 2 thanh. Tắt app rồi chạy lượt restore.');
}

// ---------------------------------------------------------------------------
// Lượt 2: app mới mở lại, cùng DB thử
// ---------------------------------------------------------------------------
Future<void> _restorePhase(_Walk w, Store store, String path) async {
  final g = w.game;
  w.check(store.progress(1).savedBeams.length == 2, 'bản nháp màn 1 không khôi phục (cần 2 thanh)');
  w.check(store.bestSolution(1).isNotEmpty, 'lời giải rẻ nhất không khôi phục');
  w.check(
    store.bestSolution(1).fold<int>(0, (a, b) => a + b.cost) == 984,
    'tổng chi phí lời giải rẻ nhất khác \$984',
  );
  w.check(store.profileName == 'Cậu Ba Mộc', 'tên cậu thợ không khôi phục');
  w.check(store.progress(1).isCompleted, 'màn 1 đã qua nhưng không khôi phục');

  await w.shot('khoi-phuc-menu', 'REQ-6/G4', 'Sau khi TẮT HẲN và mở lại app: menu vẫn có "Chơi tiếp" (hồ sơ còn nguyên).');
  g.goTo(AppScreen.map);
  await w.pump(900);
  await w.shot('khoi-phuc-ban-do', 'REQ-6/G4', 'Bản đồ sau khi mở lại: màn 1 vẫn đã qua, sao còn nguyên.');

  g.play(_l1, showIntro: false, resumeDraft: true);
  await w.pump(1800);
  await w.tapAt(const Offset(300, 300));
  g.tutorial.skip();
  await w.pump(500);
  w.check(g.beams.length == 2, 'màn 1 không nạp lại bản nháp 2 thanh (có ${g.beams.length})');
  await w.shot('khoi-phuc-ban-nhap', 'REQ-6', 'Bản vẽ dở được khôi phục đúng 2 thanh như lúc thoát.');
  await w.tapKey('open-materials');
  await w.pump(500);
  await w.shot('khoi-phuc-bang-ke', 'REQ-6/7', 'Bảng kê của bản nháp khôi phục: tổng \$200 khớp HUD.');
  g.panel = null;
  await w.pump(300);

  // Lời giải rẻ nhất: nạp ra bản vẽ để xem.
  g.loadPreset(store.bestSolution(1), 'Lời giải rẻ nhất');
  await w.pump(600);
  await w.tapKey('check-bridge');
  await w.shot('khoi-phuc-loi-giai-re-nhat', 'REQ-6', 'Lời giải chi phí thấp nhất của màn 1 (\$984) vẫn còn sau khi mở lại.');

  g.goTo(AppScreen.menu);
  await w.pump(800);
  await w.tapSquare('Hồ sơ');
  await w.pump(900);
  await w.shot('khoi-phuc-ho-so', 'REQ-G4', 'Hồ sơ sau khi mở lại: tên cậu thợ và số liệu còn nguyên.');

  // Dọn tệp thử (không đụng DB thật).
  await store.close();
  await deleteDatabase(path);
  w.note('Đã xóa DB thử $path.');
}

// ---------------------------------------------------------------------------
// Tiện ích
// ---------------------------------------------------------------------------
class _Walk {
  _Walk(this.binding, this.tester);
  final IntegrationTestWidgetsFlutterBinding binding;
  final WidgetTester tester;
  late GameViewModel game;
  final List<String> problems = [];
  final List<Map<String, Object?>> manifest = [];
  int _n = 0;

  /// Bơm khung hình theo thời gian thực.
  Future<void> pump(int ms, {int stepMs = 16}) async {
    await tester.pump();
    for (var t = 0; t < ms; t += stepMs) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  void check(bool ok, String message) {
    if (!ok) {
      problems.add(message);
      // ignore: avoid_print
      print('SPEC_PROBLEM $message');
    }
  }

  void note(String message) {
    // ignore: avoid_print
    print('SPEC_NOTE $message');
  }

  Future<void> shot(String slug, String req, String desc) async {
    await pump(250);
    final n = (++_n).toString().padLeft(2, '0');
    final file = '$_phase-$n-$slug';
    if (_holdMs == 0) await binding.takeScreenshot(file);
    manifest.add({'n': n, 'file': file, 'req': req, 'desc': desc});
    (binding.reportData ??= <String, dynamic>{})['spec_manifest'] = manifest;
    // ignore: avoid_print
    print('SPEC_SHOT $file | $req | $desc');
    if (_holdMs > 0) await pump(_holdMs);
  }

  // ---- Chạm vào cảnh xây ----
  Rect get _scene {
    final f = find.byType(BuildOverlay);
    if (f.evaluate().isEmpty) return Rect.zero;
    return tester.getRect(f.first);
  }

  Offset at(double x, double y) {
    final r = _scene;
    final proj = BuildProjector(
      level: game.base,
      size: r.size,
      camera: game.pointer.camera,
    );
    return r.topLeft + proj.toScreen(x, y);
  }

  Future<void> tapAt(Offset o) async {
    await tester.tapAt(o);
    await pump(220);
  }

  Future<void> tapAnchor(double x, double y) => tapAt(at(x, y));

  Future<void> dragAnchor(double x, double y, double toX, double toY) async {
    final start = at(x, y);
    await tester.dragFrom(start, at(toX, toY) - start);
    await pump(300);
  }

  Future<void> dragAt(Offset from, Offset delta) async {
    await tester.dragFrom(from, delta);
    await pump(300);
  }

  Future<void> tapKey(String key) async {
    final f = find.byKey(ValueKey(key));
    if (f.evaluate().isEmpty) {
      check(false, 'không thấy nút "$key"');
      return;
    }
    await tester.tap(f.first, warnIfMissed: false);
    await pump(450);
  }

  Future<void> tapChip(String iconLabel) async {
    final f = find.byWidgetPredicate(
      (w) => w is WesternChip && w.iconLabel == iconLabel,
    );
    if (f.evaluate().isEmpty) {
      check(false, 'không thấy nút "$iconLabel"');
      return;
    }
    await tester.tap(f.first, warnIfMissed: false);
    await pump(350);
  }

  Future<void> tapText(String text, {bool warn = true}) async {
    final f = find.text(text);
    if (f.evaluate().isEmpty) {
      if (warn) check(false, 'không thấy chữ "$text"');
      return;
    }
    await tester.tap(f.first, warnIfMissed: false);
    await pump(350);
  }

  Future<void> tapSquare(String label) async {
    final f = find.byWidgetPredicate(
      (w) => w is SquareButton && w.label == label,
    );
    if (f.evaluate().isEmpty) {
      check(false, 'không thấy nút vuông "$label"');
      return;
    }
    await tester.tap(f.first, warnIfMissed: false);
    await pump(350);
  }
}
