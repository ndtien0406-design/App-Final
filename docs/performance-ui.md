# Tối ưu giao diện (UI) — dựng lại, vẽ lại, chất lượng thấp

Phạm vi: `lib/ui/views/*`, `lib/ui/theme/*`, `AchievementHost`, `lib/scene/river_map.dart`.
Không đụng `lib/core`, `lib/ui/view_models`, `assets`, `pubspec`.

## Cách đo

| Công cụ | Làm gì |
|---|---|
| `test/ui_perf_test.dart` | Cửa sổ 120 khung x 16 ms: đếm Element dựng lại (`debugOnRebuildDirtyWidget`), số RenderObject được vẽ (`debugOnProfilePaint`), số lần `CustomPainter.paint` theo loại; vi đo thời gian ghi lệnh vẽ của painter chính; xuất 7 ảnh 2712x1220 vào `build/ui_perf/<UI_LABEL>/`. |
| `test/ui_perf_compare_test.dart` | So PNG trước/sau (độ lệch trung bình, % điểm ảnh lệch > 8/255) + ảnh chênh lệch x4. |
| `test/ui_rebuild_budget_test.dart` | Chốt ngân sách: HUD lúc xe chạy < 25 Element dựng lại / khung. |
| `test/decor_cache_test.dart` | Ảnh cache ≈ vẽ vector (độ lệch < 0.6/255), chất lượng Thấp vẫn ra hình, ngân sách bộ nhớ. |

```powershell
$env:UI_LABEL='after'; flutter test test/ui_perf_test.dart
$env:UI_LABEL='low'; $env:UI_QUALITY='low'; flutter test test/ui_perf_test.dart
$env:UI_BEFORE='before'; $env:UI_AFTER='after'; flutter test test/ui_perf_compare_test.dart
```

Giới hạn: `flutter test` chạy JIT/debug trên máy tính, không có GPU thật, nên số `pumpMs` và µs tuyệt đối
KHÔNG đại diện cho điện thoại; chỉ dùng số lần dựng/vẽ (không phụ thuộc máy) và so sánh tương đối.
Vi đo painter chỉ đo thời gian ghi lệnh (UI thread), không đo raster (GPU) — phần lợi lớn nhất của ảnh cache
nằm ở raster nên con số µs dưới đây đánh giá thấp lợi ích thật (và ở painter lớn, `drawImage` còn trông tệ hơn).

## Kết quả (cửa sổ 120 khung, mức Vừa)

| Màn | Dựng lại (trước → sau) | RenderObject vẽ (trước → sau) | `paint()` của CustomPaint (trước → sau) |
|---|---|---|---|
| Menu chính (đang hiện splash) | 76 → 16 | 360 → 165 | 180 → 150 (còn lại gần hết là cảnh 3D) |
| Bản đồ / sổ thành tích | 0 → 0 | 0 → 0 | 0 → 0 |
| Cài đặt | 0 → 0 | 120 → 120 (cảnh 3D) | 120 → 120 |
| Màn chơi đứng yên | 0 → 0 | 89 → 54 | 89 → 54 |
| **Màn chơi, xe đang chạy** | **13 560 → 1 030** (113 → 8.6 / khung) | **22 680 → 5 695** | **2 160 → 768** |
| Bảng kết quả | 1 → 1 | 135 → 135 | 120 → 120 |

Vi đo `paint()` ghi lệnh (µs / lần, debug): PlankPainter 118 → 29, SkinPainter 188 → 15,
ParchmentPainter 420x300 97 → 32 (800x360: không lợi ở khâu ghi lệnh, lợi ở raster).

Mức Thấp (`UI_QUALITY=low`, cả cảnh 3D thấp): menu 57 lần vẽ CustomPaint, màn chơi đứng yên 6, bảng kết quả 7 trong cửa sổ.

Ảnh (`docs/previews/perf-ui/*_before.png` / `*_after.png`, 2712x1220): độ lệch điểm ảnh trung bình
0.06–0.7/255 (menu 0.71, bản đồ 0.21, cài đặt 0.14, sổ thành tích 0.06, màn chơi 0.33, kết quả 0.15; màn xe đang chạy 1.7).
Phần lệch còn lại là hoạt cảnh 3D theo thời gian (cối xay gió, chim, đom đóm) và viền thẻ lệch dưới 1 điểm ảnh do
lấy mẫu lại; xem `menu_diff_x4.png`.

## Thay đổi

### Dựng lại
- `AppShell` không còn `setState` cho mọi thông báo. Lúc xe chạy, mỗi bước mô phỏng chỉ đổi `frame`:
  so chữ ký (`gameSignature`) các trường UI đọc; không đổi thì bỏ qua. Con trỏ: `cursor` và `anchors` (đổi
  gần mỗi khung khi kéo/xoay camera) không còn dựng lại HUD, chỉ lớp cảnh và lưới nghe chúng.
- Lớp cảnh 3D (`_GameSceneLayer`) tự lắng nghe game + con trỏ, bỏ qua bước mô phỏng thuần khung hình.
- Đồng hồ áp lực (`_StressMeter`), thanh thời gian chạy thử (`_RunTimeline`) tự lắng nghe và chỉ dựng lại khi
  giá trị NHÌN THẤY đổi (phần trăm nguyên, 0.1 s, nhấp nháy 3 Hz) thay vì ~60 lần/giây.
- Tiến độ chuyến xe: thanh + núm vẽ bằng `CustomPainter(repaint: game)` trong `RepaintBoundary` (không dựng
  widget); số % là widget nhỏ riêng.
- Bảng công cụ: `_railWouldCover` (đọc `anchors` mỗi lần dựng HUD) thành `_RailCoverGate`, chỉ dựng lại khi kết
  quả "có che / không" đổi; bỏ `MediaQuery.of` rộng (dùng `sizeOf`/`paddingOf`).
- `AchievementHost._onGame` thoát sớm trong lúc xe chạy; nó không dựng lại cây con (`child` giữ nguyên).

### Vẽ lại / raster
- `lib/ui/theme/decor_cache.dart` (mới): `DecorCache` vẽ một trang trí tĩnh MỘT lần vào `ui.Image` (độ phân giải
  thiết bị, `Picture.toImageSync`, LRU 40 MB, tự tắt nếu nền tảng không hỗ trợ) rồi dùng `drawImage`.
  Áp dụng: `PlankPainter` (gỗ), `ParchmentPainter` (giấy), lớp phủ nếp gấp/vết cháy của `AgedPaperBox`,
  `SkinPainter` khi nút không bị nhấn, icon `WesternIcon`, bản đồ kho báu toàn màn (`river_map.dart`).
- `DashPathCache`: mối khâu `drawDashedRRect` gộp mọi đoạn thành một `Path` tính một lần (trước: `extractPath` +
  `drawPath` cho từng đoạn, mỗi lần vẽ).
- Đồng hồ `BrassGauge`: mặt số tĩnh ở lớp riêng, chỉ kim + trục chạy theo animation.
- Màn khởi động: trời, đất, biển gỗ, điện tín dựng và vẽ một lần (mỗi tầng một `RepaintBoundary`); mỗi khung
  chỉ đổi độ mờ chung, mặt trời (tầng `DuskPart.sun`) và dây tiến độ.
- Nút vô hiệu: `Opacity` + `ColorFiltered` (2 saveLayer) → một `ColorFiltered` ma trận gộp (kết quả trùng).
- `RepaintBoundary` thêm: thẻ áp lực, thanh tiến độ, thanh điều khiển chạy thử, thanh thời gian, thẻ truy nã ở
  menu, từng dòng sổ thành tích (đổi sang `ListView.builder`, dựng lười).

### Máy yếu (`SceneQualitySettings.current == low`)
`DecorDetail.isSimple` (đọc `lib/scene/quality.dart`, không sửa): gỗ bỏ vân + mắt gỗ, bóng 4 lớp → 1 lớp;
giấy bỏ vết ố, sợi giấy, hai nét cháy rộng 22/11 dp (giữ nét viền 3.5 dp); nếp gấp và vết cháy phủ lên giấy bị bỏ;
bản đồ bỏ nếp gấp. Mức Vừa/Cao giữ nguyên hình ảnh. Kết quả luôn nằm trong ảnh cache nên chỉ tốn một lần dựng.
Xem `menu_low.png`, `map_low.png`.

## Rủi ro / việc còn lại
- Ảnh cache hiển thị ở vị trí không nguyên điểm ảnh bị lấy mẫu song tuyến (mềm hơn vector < 1 điểm ảnh ở viền).
  Có thể tắt toàn bộ bằng `DecorCache.enabled = false`.
- Đổi chất lượng trong Cài đặt: trang trí đã vẽ chỉ đổi khi lớp chứa chúng vẽ lại (đóng bảng cài đặt là đủ).
- `gameSignature` liệt kê tay các getter của `GameViewModel`; trường mới thêm vào mà UI khung đọc phải thêm vào
  danh sách (chỉ ảnh hưởng lúc xe đang chạy; ngoài lúc chạy mọi thông báo vẫn dựng lại như cũ).
- `DesertDuskPainter` toàn màn (cảnh nền trong test) và `SaloonDoor`/`Curtain` (chuyển cảnh) chưa cache.
- Chưa đo trên điện thoại. Ca cần `fps-balance` đo (máy thật): (1) menu → bản đồ → màn chơi, GPU/UI thread ms
  trước/sau ở mức Thấp và Vừa; (2) xe chạy thử màn 12, FPS + số khung > 16.7 ms; (3) mở sổ thành tích và cuộn;
  (4) khởi động nguội, thời gian tới khung menu đầu tiên (splash tĩnh); (5) bộ nhớ ảnh (`DecorCache.cachedBytes`).
