# Hiệu năng & bộ nhớ của LOGIC trò chơi (lib/core + GameViewModel)

Phạm vi: `lib/core/*`, `lib/ui/view_models/*`, test/tool đi kèm. Không đụng `lib/scene`, `lib/ui/views`, asset.
Ràng buộc cứng: **kết quả mô phỏng không đổi** (12 lời giải mẫu vẫn thắng, ngưỡng sao/cân bằng giữ nguyên).

## 1. Kết luận ngắn

* Logic vốn đã nhẹ: cầu mẫu chỉ 8–21 thanh, một chuyến mô phỏng đủ 2–14 ms (AOT, máy desktop), mỗi khung 1/60 s
  chỉ ~0.01–0.05 ms. Hiện không có "nút cổ chai" lớn trong sim; các điểm tốn thật sự nằm ở **phân tích cầu dày
  (suggestBraces / unbracedCount / Rules.evaluate)**, **kiểm tra hợp lệ khi kéo**, **tìm thanh đối xứng**,
  **lưu nháp sau mỗi thao tác** và **bộ nhớ undo**.
* Bộ giải là **tích phân hiển (mass-spring, bước cố định 1/480 s)**, không phải hệ tuyến tính → "ma trận thưa / dùng
  lại phân tích nhân tử" không áp dụng được. `StaticStress.estimate` chạy 720 bước nhưng **chưa hội tụ** (drag 12) nên
  cũng *không được* thoát sớm (sẽ đổi kết quả).
* Đã thử và **bỏ**: viết lại `StaticStress` sang `Float64List` (SoA). Khớp từng bit, nhanh 2× trên JIT nhưng **chậm
  12–15 % trên AOT** (trường `double` của object đã được unbox trong AOT) → hoàn nguyên. Chỉ giữ lại hằng số vật
  liệu cache sẵn trong `StructureMember` (~5 %).

## 2. Cách đo

Benchmark dùng chung: `test/support/core_bench.dart` (đo trung vị, p95, max).

| Cách chạy | Ý nghĩa |
|---|---|
| `dart compile exe tool/bench_core.dart -o bench.exe && ./bench.exe` | **AOT**, gần với bản release trên điện thoại (core là Dart thuần). Số liệu chính bên dưới. |
| `flutter test test/perf_core_benchmark_test.dart` | JIT/VM trong `flutter test`, gồm cả benchmark `GameViewModel` (commit/remove/undo/redo/phân tích). Số này bi quan hơn AOT. |

Bao gồm: sim đủ chuyến với lời giải mẫu của 12 màn; khung 1/60; `StaticStress`; phân tích (stress + gợi ý giằng);
`validate` 1 thanh (chiều dài, ngân sách, chui đất…); `EditOps.snap`; `buriedBeams`; `moveJoints` xem trước; 130 lần
thêm + 60 lần xoá thanh liên tục; đối xứng; undo/redo 190 bước; và **cầu dày 90 thanh** (trường hợp xấu nhất).

> Lưu ý nhiễu: máy đo chạy song song với các session khác nên số tuyệt đối dao động ±30 %. Bảng dưới lấy **min của
> trung vị qua 4 lần chạy xen kẽ** bản gốc/bản mới. Điện thoại yếu chậm hơn desktop khoảng 3–6×.

## 3. Kết quả AOT trước → sau (ms/lần, trung vị)

| Phép đo | Trước | Sau | Nhanh hơn |
|---|---:|---:|---:|
| sim đủ chuyến, TỔNG 12 màn | 67.96 | 46.56 | 1.5× |
| sim đủ chuyến, màn 11 (21 thanh) | 13.85 | 9.48 | 1.5× |
| khung 1/60, màn 1 / 11 | 0.014 / 0.027 | 0.006 / 0.019 | 2.3× / 1.4× |
| staticStress TB 12 màn | 0.520 | 0.490 | 1.1× |
| phân tích (stress + giằng) TB 12 màn | 0.610 | 0.490 | 1.2× |
| suggestBraces TB 12 màn | 0.052 | 0.008 | 6.5× |
| unbracedCount TB 12 màn | 0.029 | 0.007 | 4.1× |
| validate 1 thanh | 0.007–0.011 | ≈0.001 | ≥7× |
| buriedBeams cả cầu | 0.092 | 0.009 | 10× |
| moveJoints xem trước (kéo 1 khớp) | 0.038 | 0.011 | 3.5× |
| Terrain.segmentBuried | 0.002 | <0.001 | – |
| **Cầu 90 thanh**: sim đủ chuyến | 17.52 | 12.39 | 1.4× |
| cầu 90 thanh: khung 1/60 | 0.062 | 0.047 | 1.3× |
| cầu 90 thanh: staticStress | 2.01 | 1.85 | 1.1× |
| cầu 90 thanh: phân tích (stress + giằng) | 6.32 | 2.32 | 2.7× |
| cầu 90 thanh: suggestBraces | 4.03 | 0.39 | 10× |
| cầu 90 thanh: unbracedCount | 1.27 | 0.29 | 4.4× |
| cầu 90 thanh: validate 1 thanh | 0.025 | 0.001 | 25× |
| cầu 90 thanh: Lattice.resolve / sync | 0.113 / 0.207 | 0.026 / 0.044 | 4.3× / 4.7× |
| cầu 90 thanh: Rules.evaluate | 3.31 | 0.14 | 23× |
| cầu 90 thanh: tìm đối xứng cả cầu (từng thanh) | 12.18 | 3.70 | 3.3× |
| cầu 90 thanh: đối xứng cả cầu (`withMirrorTwins` hàng loạt, mới) | – | ≈0.3 (JIT) | – |
| cầu 90 thanh: autoTriangulate 1 thanh | 0.295 | 0.219 | 1.3× |

Mô phỏng/StaticStress bị giới hạn bởi tính toán số thực nên chỉ nhanh thêm 1.1–1.9×; phần lớn lợi ích nằm ở
cache + bỏ cấp phát + cắt tỉa chính xác.

### JIT (`flutter test`), GameViewModel — trước → sau (ms/lần, trung bình)

| Thao tác | Trước | Sau |
|---|---:|---:|
| undo (màn 1 / 12) | 0.56 / 0.55 | 0.24 / 0.13 |
| redo (màn 1 / 12) | 0.53 / 0.55 | 0.18 / 0.15 |
| removeBeams (màn 1 / 12) | 0.71 / 0.72 | 0.30 / 0.36 |
| commitConnect (màn 1 / 12) | 0.96 / 0.79 | 0.59 / 0.50 |
| khi tắt chế độ nền: phân tích 70 thanh | 3.7 / 2.8 (chặn UI) | ≈5 (chặn UI, chỉ trong test; app thật chạy nền) |

(Hàng cuối chạy đồng bộ trong test và đo lúc máy bận; ngoài test, phân tích chạy trong isolate nên UI không bị chặn.)
Ngoài ra `saveDesign` 90 thanh ≈ 0.8 ms (JIT) từng được gọi **sau mỗi thao tác**; nay được gộp (debounce).

## 4. Thay đổi đã làm

**Thuật toán / cache (`lib/core`)** — mọi thay đổi giữ nguyên thứ tự duyệt và số học để kết quả trùng bit:

* `solver.dart`: `_Contact` tái sử dụng, scratch field thay cho object tạm; danh sách thanh đường riêng (`_roadMembers`);
  danh sách sao còn lại; vòng `advance` không cấp phát (trả `const []` khi không có sự kiện); reject sớm theo x trước
  khi tính tiếp xúc bánh xe; vòng `anyFell/allReached` không dùng closure; `frame()` dùng list cố định.
* `structure.dart`: cache `stiffness/damping/tensionOnly` thành `final` trong `StructureMember`.
* `lattice.dart` + `terrain.dart`: lớp `LevelGeo` cache theo `Level` (Expando) — neo đầu/cuối, mép đất, `topY(x)`, vùng
  xây; `Lattice.points` dùng lưới băm thay cho so sánh O(n²); `parseGridId` thay RegExp. `segmentBuried` loại nhanh
  (đoạn nằm hẳn giữa hai bờ / hẳn trên mặt đất) rồi vẫn lấy mẫu bước 0.04 y hệt bản gốc.
* `geometry.dart`: `validate` và các hàm giao cắt dùng biến vô hướng, không tạo list/`GridPoint` tạm; thứ tự lỗi giữ nguyên.
* `editing.dart`: `suggestBraces` / `unbracedCount` viết lại bằng chỉ số nguyên + ma trận bit (`_PairSet`), danh sách
  kề đã sắp xếp; `EditOps.withMirrorTwins` giải quyết đối xứng cho cả cầu một lần (thay vòng `findMirror` từng thanh).
* `models.dart`: `Level.compact()` (bỏ chữ/story khi gửi sang isolate), `parseGridId`.

**GameViewModel (chống giật, bộ nhớ)**

* Phân tích toàn cục (stress + gợi ý giằng) chạy nền bằng `compute` (`analysis_job.dart`, `BackgroundRunner`):
  mỗi lần một job, có hàng đợi + debounce khi đang kéo/sửa, bộ đếm thế hệ để huỷ/loại kết quả cũ; kết quả cũ vẫn được
  hiển thị tạm trong lúc chờ. Web (`kIsWeb`) và test (`test/flutter_test_config.dart`) → chạy đồng bộ.
* Lưu nháp có debounce 450 ms (`_queueSave/_flushSave`), **flush khi** rời màn, chọn màn khác, hoàn thành, `dispose`.
* Lịch sử undo giới hạn `kUndoDepth = 200`; snapshot chỉ chứa neo tự do và dùng chung object `Anchor` (intern); xả
  toàn bộ (history, pool, stress, gợi ý, cache) khi rời màn chơi.
* Cache các getter hay dùng trong build (`joints`, `hiddenHintIds`, `revealedAnchorIds`, `runBlockReason`, `totalCost`).
* Audit `dispose`: Timer (debounce lưu, các timer khác) được huỷ, cờ `_disposed` chặn `notifyListeners` sau dispose,
  job nền đang chạy bị bỏ kết quả; không còn listener/subscription rò.

## 5. Chứng minh không đổi kết quả

* `test/golden/core_baseline.json` được tạo từ **code CHƯA sửa** (`GEN_CORE_GOLDEN=1 flutter test test/tool/gen_core_golden_test.dart`):
  quỹ đạo sim (hash + thống kê), stress tĩnh, kết quả validate, địa hình, gợi ý giằng/đối xứng cho 12 màn × 3 bộ bằng
  chứng × hệ số sập {1.0, 0.45} + cầu dày. `test/core_equivalence_test.dart` so khớp với sai số ≤ 1e-9 (thực tế khớp bit).
* So sánh vi sai với bản tham chiếu ngây thơ: `StaticStress` (vòng gốc), `isInside/segmentBuried` (6000 truy vấn/màn),
  `suggestBraces/unbracedCount` (cài đặt gốc trong `test/support/reference_editing.dart` trên cầu con ngẫu nhiên),
  `parseGridId` vs RegExp.
* 12 lời giải mẫu vẫn thắng; `core_test`, `physics_test`, `balance_test`, `campaign_levels_test`, `level_layout_test`,
  `terrain_anchor_test`, `editing_test`, `build_gameplay_test`… xanh với ngưỡng không đổi.
* `test/view_model_perf_test.dart`: độ sâu undo 200, xả khi rời màn, debounce/flush lưu nháp, kết quả nền = đồng bộ,
  sửa/tắt/dispose giữa lúc job chạy.

## 6. Rủi ro / lưu ý

* Lưu nháp trễ ≤ 450 ms: nếu tiến trình bị kill đúng trong khoảng đó, mất thao tác cuối (đã flush khi rời màn/dispose/
  đổi màn/xong màn).
* `compute` tạo isolate mỗi lần phân tích (chi phí spawn trên máy yếu); giảm bằng debounce + một job một lúc. Chưa
  đo trên điện thoại thật (quy định: không build lên máy).
* `test/flutter_test_config.dart` tắt chế độ nền cho **mọi** test (cần thiết để test đồng bộ). Chỉ test `view_model_perf_test`
  bật lại cục bộ.
* `frame().beams/vehicles` nay là list độ dài cố định (không `add`).
* Lịch sử undo chỉ lưu neo tự do; neo cố định luôn lấy từ `Level`.
* Số đo AOT trên desktop và có nhiễu; chỉ dùng để so sánh tương đối trước/sau.
* Chỗ chưa giải quyết được: sim/static stress bị giới hạn bởi số học (đã thử SoA, không lợi trên AOT).
