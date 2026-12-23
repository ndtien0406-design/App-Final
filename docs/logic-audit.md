# Kiểm toán logic game (độc lập)

Phạm vi: `lib/core/*`, `lib/data/store.dart`. Không chạm `lib/scene/*`, không build/cài máy.
Công cụ: fuzz có seed, mô phỏng trực tiếp, SQLite thật (`sqflite_common_ffi`), tìm tối ưu
(`tool/audit_search.dart`). Số liệu cân bằng: `docs/difficulty.md`.

## Test mới (đều gắn `fast`)

| File | Nội dung |
|---|---|
| `test/support/audit_rig.dart` | Giàn kiểm: chạy cầu, phiên dựng ngẫu nhiên (đặt, tách, dời, đối xứng, nhân bản, đổi vật liệu, xoá, tam giác hoá, undo/redo) và bộ bất biến kèm "oracle" hình học độc lập |
| `logic_audit_rules_test` | Fuzz luật dựng, chạy hai cấu hình (phát hành / neo tự do bật) |
| `logic_audit_sim_test` | Tất định, hữu hạn, chống khai thác (nhảy, thanh đơn…), đoàn xe, ứng suất tĩnh |
| `logic_audit_store_test` | Tiến trình, mở khóa, 36 sao, xếp hạng, nhiều chu kỳ lưu/mở, dữ liệu hỏng |
| `logic_audit_balance_test` | Kiểm lại tối ưu đã lưu (`test/golden/audit_optima.json`), thang sao |

## A. Lỗi đã sửa (có test)

1. **Chi phí lệch 1 xu ở giá nửa xu** (`geometry.dart: beamCost`). Cáp 2,375 × 60 = 142,5: kết quả
   142 hay 143 tuỳ toạ độ đầu đến từ số thực hay từ id `j_x_y` đã phân tích → tổng tiền hiển thị
   khác tổng `validate`. Fuzz bắt được (`cost=142 but validate=143`). Nay làm tròn tại 1e-6 rồi
   `roundTiesUp`. Test: `logic_audit_rules_test` (cost-rounding và "mẫu validate cùng chi phí").
2. **`saveProgress` có thể hạ tiến trình** (`store.dart`). Gọi `saveProgress(LevelProgress())` hoặc với
   ít sao hơn có thể bỏ trạng thái hoàn thành / hạ sao (chi phí thì đã min-merge). Nay hợp nhất
   đơn điệu: hoàn thành, sao, chi phí tốt nhất, lời giải tốt nhất chỉ tăng/giảm đúng chiều.
   Test: `logic_audit_store_test` (SQLite và Memory).
3. **Mô phỏng chỉ chạy `convoy.first`** (`solver.dart`). Nay mô phỏng cả đoàn: xe nối đuôi cách
   ≥ `kConvoyGap` = 1,1 s, đỗ không chồng, tất cả phải tới; một xe rơi là thua. Đoàn 1 xe giữ
   nguyên bit (golden không đổi). `StaticStress.estimate` dùng xe nặng nhất của đoàn.
   Dữ liệu 12 màn có đúng 1 xe nên chưa đổi lối chơi nào. Test: nhóm "Đoàn xe nhiều xe".

## B. Đã kiểm, không có lỗi

- Fuzz luật: 72+ phiên × ~1200 thao tác + seed cố định ở hai cấu hình; bất biến: tổng chi phí =
  tổng thanh, ngân sách còn = ngân sách − chi phí, không thanh trùng/dài 0, độ dài ≥ 0,5, khớp
  không nằm trong địa hình/vật cản (oracle lấy mẫu), neo ≤ 6, `validate(a,b)` đối xứng `validate(b,a)`,
  undo/redo chính xác.
- Solver: tất định bit-by-bit qua dt = 1/120…0,25 và lặp lại; không NaN/Inf; 4–17 ms/lần chạy đầy đủ.
- Không có "thua oan": dịch lời giải mẫu ±0,25 cho 0 trường hợp thua mà không có thanh gãy.
- Chống khai thác: cầu rỗng, nửa cầu, chỉ mặt đường, quá ngân sách, một thanh đường dài > 1,2 ô,
  dốc nhảy qua khe — đều thua (`Rules.evaluate` đòi đường liền); xe phải đỗ qua neo cuối, không lơ lửng.
- Lưu trữ: sao tổng 12×3 = 36, ngưỡng sao giảm dần, hạng đơn điệu và đạt được hết, mở khóa tuần tự,
  bản nháp sống sau thắng và mở lại, app bị kill sau flush, lịch sử tối đa 200 dòng (đếm đủ), JSON hỏng
  → mặc định hợp lệ.

## C. Rủi ro còn lại / quan sát

| # | Mức | Mô tả | Đề xuất |
|---|---|---|---|
| 1 | Cao | **Chế độ "Khắt khe" gần như bất khả**: 12/12 lời giải mẫu thua ở `collapseScale` 0,45; tối ưu hóa không tìm ra nghiệm thắng; mà sao thưởng như thường | Nới tới ~0,7–0,8, thưởng thêm, hoặc bỏ (S, 0,5 ngày) |
| 2 | Cao | **`core_equivalence_test` đỏ**: golden `test/golden/core_baseline.json` lệch chi phí (±1–4 trên ~400k, một phần do sửa làm tròn của tôi, phần còn lại do phiên khác tắt neo tự do/bật lưới) | Sinh lại: `GEN_CORE_GOLDEN=1 flutter test test/tool/gen_core_golden_test.dart` sau khi hai bên đã chốt |
| 3 | Trung bình | Ước lượng ứng suất tĩnh (`StaticStress.estimate`) thấp hơn đỉnh mô phỏng 1,3–4,3× → bản đồ nhiệt / `weakest(>0.8)` không bao giờ báo lời giải mẫu. Đã thêm `estimateWorstCase` (quét tải tập trung × 0,78) sai lệch 0,8–1,3× so với mô phỏng, 2–37 ms | Nối vào UI phân tích (M, 0,5–1 ngày; chạm UI nên chưa làm) |
| 4 | Trung bình | Thắng khi có thanh gãy (L12 đoàn 2 xe: 1 gãy vẫn 2★) | Đòi `brokenCount == 0` hoặc trừ sao (S) |
| 5 | Trung bình | Thang sao: L1/L6/L12 quá dễ (dư địa 18/31/30%), L4/L7 quá sát (1,6/2,6%) | Bảng đề xuất trong `difficulty.md` (S, sửa `levels.dart` + notes + test) |
| 6 | Thấp | Màn 11: cảnh vẽ tàu dài 9,35 (93% khe) nhưng mô phỏng chỉ một xe tải 660 khối lượng, trục 0,8 → tải tập trung, không khớp hình. Đoàn "đầu máy + 2 toa" thắng với mẫu hiện có | Đổi dữ liệu `convoy` màn 11 (S) + vẽ theo `convoy` |
| 7 | Thấp | `vehicleStrain` (scene) chỉ là hiệu ứng hình; không nối vào solver | Giữ như vậy, hoặc nối lực thực (scene, ngoài phạm vi) |
| 8 | Thấp | Mã chết: nhánh phóng/nhảy trong solver và `Pathfinding.launchTipX` không tới được vì `runTest` đòi `passed`; `TestResult.canRun` luôn đúng cho cầu không liền và không ai dùng | Xóa hoặc ghi chú (S) |
| 9 | Thấp | Neo địa hình (`t_x_y`), phí bu-lông 30 và giới hạn 6 neo đang **ngủ** vì `freeAnchoring=false`. Có test bật chế độ này (cả hai cấu hình đều xanh) | Quyết định bỏ hẳn hay giữ |
| 10 | Thấp | `validate` vẫn nhận khớp lệch lưới 0,05 dù UI chỉ cho lưới; ID `autoTriangulate` (`'${added.id}-${anchor.id}'`) sẽ trùng nếu gọi hai lần trên cùng một thanh (VM không làm vậy) | Ghi chú / chặn ở `validate` |
| 11 | Thấp | Tùy chỉnh màn (`validation.dart`) không kiểm tính khả thi; codec tùy chỉnh chỉ lấy `convoyRaw.take(1)` | Cảnh báo "chưa chắc có lời giải" hoặc chạy tối ưu nhanh (M) |
| 12 | Thấp | `bestSolution()` có lưu nhưng UI chưa dùng (không có "xem lời giải tốt nhất") | Nối UI nếu muốn (S–M) |

## D. Thứ tự đề xuất

1. Quyết chế độ Khắt khe (rủi ro #1) — ảnh hưởng chấm điểm "có thể thắng".
2. Chốt cấu hình neo/lưới rồi sinh lại golden (#2) — để bộ test lõi xanh.
3. Thang sao L1/L6/L12 (+ L4/L7) (#5).
4. Nối `estimateWorstCase` vào phân tích (#3).
5. Luật thanh gãy (#4), đổi dữ liệu màn 11 (#6), dọn mã chết (#8).

## E. Sự cố trong quá trình kiểm

- Tôi đã **chạy `Stop-Process` lên mọi `flutter_tester`** khi gặp khóa `sqlite3.dll`; có thể đã ngắt vài lượt
  test của phiên khác. Không lặp lại; chỉ dừng tác vụ của chính mình.
