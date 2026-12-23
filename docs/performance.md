# Hiệu năng cảnh 3D và đồ họa thích ứng

Tài liệu cho phần `lib/scene/*` (render cảnh, mức đồ họa, bộ điều tiết khung hình).
Phần logic xem `performance-core.md`, tài nguyên/khởi động xem `performance-assets.md`, UI xem `performance-ui.md`.

## 1. Cảnh được vẽ thế nào và tốn ở đâu

Cảnh 3D được **chiếu và tô màu từng tam giác trên CPU** (`scene/math3d.dart`), sau đó GPU chỉ rasterize
(`DepthRasterizer`). Vì vậy chi phí phụ thuộc số tam giác và độ phức tạp ánh sáng, **không phụ thuộc độ phân giải**.
Khâu tốn nhất là `f-project` (biến đổi + tô màu + tra bóng + sương mù mỗi tam giác, ~0,5–1 µs/tam giác trên Snapdragon 7s Gen 2).
Cảnh tĩnh được vẽ thành `ui.Picture` rồi chỉ vẽ lại ở nhịp thấp (`sceneFps`), nên khi chỉ chỉnh cầu máy gần như rảnh.

### Đã tối ưu (không đổi hình ảnh ở mức Vừa/Cao, trừ ghi chú)
| Thay đổi | Tác dụng |
|---|---|
| Bộ nhớ đệm màu theo từng tam giác (TTL 160–287 ms, so le theo tam giác) | Không tô lại mọi tam giác mỗi khung; cảnh tĩnh/di chuyển chậm gần như miễn phí |
| Cắt chunk (`MeshChunks`, hộp chặt ~192 tam giác) | Bỏ cả cụm ngoài màn hình trước khi xử lý từng tam giác |
| Early-out theo khối khi tra bóng (`occlusion`) | Phần lớn điểm không có vật che trong 3x3 khối → trả 0 ngay (≈-30% thời gian chiếu) |
| Rasterizer bóng hợp nhất, không cấp phát | Bóng vật thể động nhanh hơn ~30% |
| Mesh bóng rút gọn cho vật thể động lớn (xe, tàu: bỏ mặt hướng xuống, giữ ~88% diện tích) | Ít tam giác bóng hơn |
| Bóng chân trụ cầu chỉ tính phần trên mặt nước | Màn 11: -12 ms/khung (trụ cao 14 đơn vị đổ bóng rất dài lúc nắng thấp) |
| Bóng vật thể động vẽ cách một khung ở mức Vừa (`movingShadowStride: 2`) | -50% chi phí bóng động, bóng trễ ≤1 texel |
| Micro-opt `_shadeColor`/`_fogColor` (kẹp số nguyên, không `round().clamp`) | Giảm vài % |
| Nền: `didChangeAppLifecycleState` dừng Ticker/Timer; nhịp cảnh tách khỏi tần số làm tươi | Không tốn pin khi ở nền; 60/90/120 Hz không tăng tải |

Đánh đổi thấy được: ở Vừa bóng của xe/cầu đang di chuyển trễ tối đa 1 khung; Thấp và Rất thấp không còn bóng đổ.

## 2. Bốn mức đồ họa

| Tham số | Rất thấp | Thấp | Vừa | Cao |
|---|---|---|---|---|
| Hệ số độ phân giải GPU khi chạy/kéo (`renderScale`) | 0,65 | 0,85 | 0,9 | 1,0 |
| Hệ số độ phân giải khi đứng yên (`idleRenderScale`, cảnh vẽ ở 5–20 FPS) | 0,85 | 1,0 | 1,25 | 1,4 |
| MSAA khi chạy / khi đứng yên | tắt / tắt | tắt / bật | bật / bật | bật / bật |
| Bóng đổ | tắt | tắt | bật | bật |
| Bóng vật động (`movingShadowStride`) | tắt | tắt | cách 1 khung | mọi khung |
| Số tap lọc bóng | 1 | 1 | 5 | 5 |
| Mưa (tỉ lệ) | 0,2 | 0,4 | 0,7 | 1,0 |
| FPS khi xây (`buildFps`, có mưa) | 15 | 24 | 24 | 45 |
| FPS cảnh khi đứng yên (`sceneFps`) | 5 | 8 | 10 | 20 |
| FPS khi chạy thử/kéo camera (`runFps`) | 30 | 45 | 48 | 60 |
| Hậu kỳ (vignette, tia sáng) | tắt | bật nhẹ | bật | bật + tia |
| Mây (tỉ lệ) | 0,18 | 0,33 | 0,6 | 1,0 |
| Hạt môi trường (bụi/đom đóm/tàn lửa…) | rất ít | ít | vừa | nhiều |
| Cây cỏ / vật cảnh phụ | 3 | 8 | 20 | tất cả |
| Khói xe (`puffs`) | 3 | 8 | 16 | tối đa |
| Chi tiết cầu (`BridgeMeshes.detail`), thị trấn nền | tắt | tắt | bật | bật |

## 3. Tự chọn mức theo thiết bị (`scene/device_profile.dart`)

Lần chạy đầu (người chơi chưa chọn tay) `DeviceProfile.detect()` đọc qua kênh `xc/device` (Android: `MainActivity.java`):
số nhân, RAM tổng, `isLowRamDevice`, API level, SoC (`Build.SOC_MODEL`), tần số làm tươi, độ phân giải.

Điểm = RAM (0–4: <2,8 GB / <3,8 / <5,8 / <7,8 / ≥7,8) + nhân (≤4:0, <8:1, 8:2) + Android (<7:-2, <9:-1, ≥12:+1).

| Điều kiện | Mức mặc định |
|---|---|
| `isLowRamDevice`, RAM <2,8 GB hoặc ≤2 nhân | Rất thấp |
| điểm ≤1 | Rất thấp |
| điểm 2–4 | Thấp |
| SoC nhanh (Snapdragon ≥ SM8250, Dimensity ≥ 9000, Exynos 2200+, Tensor), RAM ≥7 GB, Android 12+, 8 nhân | Cao |
| còn lại | Vừa |

Vì sao không dùng RAM/nhân để chọn Cao: chiếc Xiaomi 2312DRA50G có 12 GB, 8 nhân nhưng là Snapdragon 7s Gen 2 (SM7435) và
Cao chạy chậm hơn cả Vừa ở màn chạy thử. Tần số làm tươi và độ phân giải **không** đổi mức (chỉ `renderScale` giữ chi phí GPU).
Hàm chọn là hàm thuần, có test với máy giả (2 nhân 2 GB, 4 GB, tầm trung 6 GB, 8 GB, 12 GB Snapdragon 7s, cao cấp 120 Hz): `test/device_quality_test.dart`.

## 4. Bộ điều tiết khung hình (`scene/frame_governor.dart`)

* Nguồn dữ liệu: `FrameTiming` (`max(build, raster)` mỗi khung), chỉ tính khi cảnh **đang bận** (chạy thử, kéo/zoom camera, cầu đang rơi).
  Cảnh đứng yên không bị tính (khung chậm có chủ đích).
* Khung bị coi là trễ khi `work > max(33 ms, 1,15 × chu kỳ mục tiêu)` (tức dưới ~30 FPS thật).

| Ngưỡng | Giá trị |
|---|---|
| Cửa sổ quyết định hạ | ≥40 khung bận và ≥2,5 s |
| Hạ một bậc khi | ≥50% khung trong cửa sổ bị trễ |
| Chờ giữa hai lần hạ | 6 s |
| Nâng một bậc khi | 10 s liên tục không trễ và p90 < 0,6 × chu kỳ mục tiêu, và ≥30 s kể từ lần đổi trước |
| Chống dao động | mỗi lần nâng bị hạ lại ngay thì thời gian chờ nâng nhân đôi (tối đa ×16) |
| Máy nóng (Android `thermalStatus`) | nhẹ → trần Vừa; vừa → trần Thấp; nặng → trần Rất thấp |
| Chế độ tiết kiệm pin của hệ điều hành | trần Thấp |
| Khi chạy thử kết thúc (cảnh rảnh >2 s) | trở về mức trần của máy (xây cầu vẫn đẹp); lần chạy sau vào thẳng mức đã học |

* **Mặc định TẮT** (`SceneQualitySettings.adaptive = false`): người dùng báo hình bị vỡ khi bộ điều tiết hạ mức giữa chừng.
  Bật bằng công tắc "Đồ họa: tự giảm khi máy nóng/giật" (UI cần thêm, nên có chú thích khi đang bị hạ).
* Chỉ hoạt động khi mức **đang ở chế độ tự động** (`SceneQualitySettings.isAuto`) và công tắc `SceneQualitySettings.adaptive` bật.
  Người chơi chọn mức bằng tay → không bao giờ tự đổi; nếu giật liên tục ≥10 s chỉ đặt `SceneQualitySettings.suggestion`
  (UI có thể hiện "Nên chọn Thấp"). Chọn lại "Tự động" = `SceneQualitySettings.resetToAuto()`.
* Dev: `--dart-define=XC_NOGOV=true` tắt bộ điều tiết để đo mức cố định. Log chuyển mức: `adb logcat | findstr XCGOV`.

### Tần số làm tươi 60/90/120 Hz
Cảnh được điều khiển bằng nhịp riêng (`_targetFps`: Ticker khi >40 FPS, Timer khi thấp hơn, chặn ở `1/fps − 4 ms`),
không bám vsync. Màn 120 Hz với `runFps 60` vẽ 1/2 vsync, màn 90 Hz vẽ 2/3; UI Flutter vẫn mượt theo màn hình.

### Pin
Đứng yên: 5–20 FPS tùy mức (cảnh đứng yên dùng ảnh `Picture` đã cache). App ở nền: Ticker/Timer dừng hẳn.
Tiết kiệm pin hệ điều hành: trần Thấp. Máy nóng: hạ trần như bảng trên.

## 5. Đo hiệu năng
Xem `tool/README.md` (mục "Đo FPS thật"): harness `--dart-define=XC_PERF=true`, `tool/perf_matrix.ps1`, kịch bản trong `tool/scenarios/`,
kết quả `tool/perf_matrix.csv` (đủ cột) và `tool/perf_log.csv` (tóm tắt).

## 6. Kết quả (Xiaomi 2312DRA50G, Snapdragon 7s Gen 2, 12 GB, profile, pin ~36–38 °C)

CPU % tính trên **một nhân** (800% = 8 nhân), giống `top`. FPS lấy từ số khung thật (`FrameTiming`). Nhịp cảnh đứng yên 10 FPS là có chủ đích.

### Trước → sau, mức Vừa
| Cảnh | FPS | CPU % | build ms | p99 ms |
|---|---|---|---|---|
| Chạy thử màn 1 | 15,8 → 22,3 | 96 → 117 | 54 → 40 | 270 → 169 |
| Chạy thử màn 4 | 15,2 → 21,4 | 99 → 102 | 53 → 40 | 253 → 189 |
| Chạy thử màn 5 | 13,6 → 15,2 | 102 → 107 | 69 → 60 | 243 → 253 |
| Chạy thử màn 11 (tàu) | 7,5 → 10,3 | 104 → 99 | 127 → 93 | 318 → 215 |
| Chạy thử màn 12 | 5,4 → 13,0 | 37 → 73 | 27 → 74 | 344 → 191 |
| Xây 2D màn 1 (nắng) | 10,7 → 10,7 | 40 → 39 | 19 → 22 | 101 → 119 |
| Xây 3D màn 1 | 10,7 → 10,5 | 56 → 49 | 30 → 31 | 127 → 116 |
| Xây 2D màn 4 | 19,4 → 17,1 | 66 → 40 | 10 → 19 | 101 → 130 |
| Xây 2D màn 5 | 18,1 → 16,4 | 62 → 70 | 25 → 28 | 142 → 159 |
| Xây 2D màn 11 (dài) | 10,6 → 10,5 | 44 → 30 | 19 → 18 | 99 → 138 |
| Xây 2D màn 12 | 19,7 → 17,1 | 78 → 70 | 21 → 24 | 132 → 150 |
| Xây màn 1, hoàng hôn + bão | 20,1 → 18,2 | 68 → 44 | 10 → 20 | 104 → 136 |
| Xây màn 1, đêm + mưa | 23,2 → 23,4 | 46 → 48 | 6 → 6 | 74 → 82 |
| Kéo/zoom màn 1 | 24,7 → 23,1 | 107 → 81 | 40 → 42 | 125 → 132 |
| Cài đặt | 13,5 → 16,5 | 95 → 91 | 57 → 40 | 157 → 176 |

Cột `p99` là tổng thời gian khung kể cả chờ vsync, nên các khung vẽ bằng Timer ở nhịp thấp trông "lớn"; dùng build+raster làm ngân sách.

### Theo mức, chạy thử (khóa mức, tắt bộ điều tiết)
| Cảnh | Rất thấp | Thấp | Vừa | Cao |
|---|---|---|---|---|
| Màn 1 chạy (FPS / CPU%) | 31,9 / 71 | 31,6 / 103 | 20,5 / 98 | 20,8 / 107 |
| Màn 5 chạy | 24,7 / 84 | 27,7 / 100 | 15,1 / 110 | 13,2 / 114 |
| Màn 11 chạy (tàu) | 16,6 / 66 | 20,4 / 101 | 10,1 / 109 | 9,2 / 110 |
| Màn 12 chạy, đêm bão | 22,0 / 82 | 23,8 / 98 | 12,9 / 113 | 12,4 / 114 |
| Màn 5 xây, mưa | 14,9 / 47 | 23,2 / 60 | 17,2 / 61 | 17,1 / 94 |

### Bộ điều tiết ở chế độ tự động (mức Vừa → tự hạ)
Màn 11 chạy 25 s: 23,2 FPS thay vì 10,1 (Vừa cố định), sau khi hạ Vừa → Thấp → Rất thấp trong ~10 s. Màn 5: 27,1 FPS (Vừa cố định: 15,1).

### Máy yếu (mô phỏng trên máy này)
Không thể "giảm xung nhịp CPU" từ app; thay vào đó khóa mức Thấp/Rất thấp và đo (bảng trên) cùng test đơn vị chọn mức cho máy 2 nhân/2 GB.
Nhận xét: Rất thấp và Thấp gần bằng nhau trên chip nhanh (chi phí chính là hình học chạy CPU, không giảm khi hạ `renderScale`),
nhưng Rất thấp giảm tải GPU/hạt/hậu kỳ nên có lợi trên máy GPU yếu; chưa có máy yếu thật để xác nhận.

### Mục tiêu chưa đạt
* **Chạy thử ở Vừa ≥45–60 FPS: chưa đạt** (10–22 FPS ở Vừa, 25–34 ở Thấp). Nút cổ chai là phép chiếu/tô màu từng tam giác trên CPU
  (xe + bóng vật thể động). Muốn lên 45 FPS cần giảm số tam giác (LOD cho tàu/xe và cảnh xa) hoặc chuyển tô màu sang GPU.
* CPU khi xây (Vừa): ≤50% khi trời quang ở hầu hết màn (25–49%); 70% ở màn 5/12 2D; mưa/bão 37–55% (đạt ≤70%).

## 7. Mẹo
* Máy nóng/pin yếu → chọn Thấp; trình điều tiết cũng tự làm điều này khi để Tự động.
* Đo luôn bằng bản **profile**, đo lúc pin 35–38 °C, cùng màn/giờ/thời tiết; bỏ qua kịch bản đầu tiên sau khi mở app (khởi động nguội).
* Đừng so `p99` của khung vẽ bằng Timer với ngân sách 16 ms; dùng build+raster.

## 8. Sửa lỗi "đồ họa vỡ" (sau báo cáo của người dùng)
Ảnh người dùng gửi (`tool/screenshots/quality-fix/before-L11-run-user-report.png`) có mép đá, dây cáp, bóng răng cưa kiểu bậc thang.
Nguyên nhân khả dĩ nhất là **bộ điều tiết tự hạ mức** (Vừa → Thấp → Rất thấp: tắt bóng, MSAA, độ phân giải 0,6–0,8) đang bật mặc định.
Đã sửa:
* Bộ điều tiết **tắt mặc định**; chỉ chạy khi người dùng bật và mức đang ở chế độ Tự động.
* Độ phân giải **động**: đứng yên (xây cầu, cảnh vẽ 5–20 FPS) dùng `idleRenderScale` (Vừa 1,25, Cao 1,4, Thấp 1,0) + MSAA bật;
  chỉ khi chạy/kéo camera mới dùng `renderScale` (Vừa 0,9, Cao 1,0). Vẽ đứng yên tự lấy lại độ nét sau khi dừng tay (nhịp vẽ chậm tiếp theo).
* Ảnh sau sửa ở Vừa: `tool/screenshots/quality-fix/after-*.png` (màn 11 chạy hoàng hôn, màn 1, màn 5 mưa, màn 12 bão, menu): mép sắc, không bậc thang.
* Đo lại (Vừa, FPS/CPU%): xây 2D màn 1 14,3/45; xây 3D 11,1/40; mưa màn 5 17,6/69; bão màn 12 19,7/72; kéo/zoom 22,2/100;
  chạy màn 1 27,1/124; màn 5 18,7/122; màn 11 11,4/103; màn 12 bão 14,6/117. Cao: xây màn 1 15,9/71, chạy màn 5 16,1/121.
  Chi phí raster GPU lúc đứng yên tăng (29–49 ms) nhưng cảnh chỉ vẽ 10–24 FPS nên vẫn trong ngân sách.

## 9. Vòng tối ưu chạy thử (Vừa), đo từng bước
Đo trên Xiaomi 2312DRA50G, profile, `XC_PERF`, mức Vừa. FPS / build ms / `f-project` ms.

| Bước | Màn 1 | Màn 5 | Màn 11 |
|---|---|---|---|
| Trước vòng này (độ phân giải động, bóng cách khung) | 27,1 / 33 / 29 | 18,7 / 51 / 45 | 11,4 / 83 / 72 |
| + cache màu cho vật thể động (xe, tàu, mảnh rơi: nhận diện theo mesh + thứ tự nộp, tô lại mỗi ~90–150 ms) | 24,6 / 32 / 21 | 19,4 / 48 / 31 | 13,1 / 72 / 51 |
| + tô lại nền sát bóng động mỗi 60–90 ms thay vì 20–50 ms (`nearShadowTtlMs`, Vừa) | 27,0 / 30 / 18 | 20,1 / 45 / 29 | 14,3 / 66 / 46 |
| Chia chunk mịn hơn (80 tam giác) | 27,0 / 30 / 18 | 21,3 / 43 / 28 | 14,0 / 68 / 47 |

Chia chunk mịn không giảm `tin` (số tam giác vào) nên đã hoàn nguyên (192 tam giác/chunk, tối thiểu 768): thêm chi phí kiểm hộp mà không bỏ thêm tam giác.

Mưa/bão khi xây ở Vừa sau khi hạ `buildFps` 24 → 20: màn 5 mưa 18,0 FPS / CPU 66%, màn 12 bão đêm 18,0 / 61%, màn 1 bão hoàng hôn 11,6 / 43%.
Ảnh kiểm sau thay đổi: `tool/screenshots/quality-fix/mv-L5-run.png`, `mv2-L11-run.png` (tàu tô màu đúng, không thấy lệch sáng tối).

Đánh đổi: ở Vừa, màu của xe/tàu có thể trễ ≤0,15 s khi đi vào/ra vùng bóng; nền ngay cạnh bóng đang di chuyển cập nhật mỗi ~0,07 s;
mưa vẽ 20 khung/s thay vì 24.

Chưa đạt mục tiêu: chạy thử Màn 1 27 FPS (mục tiêu ≥30), Màn 5 20 (gần 45), Màn 11 14 (≥24). `f-project` vẫn là 18–46 ms/khung
(tô màu + biến đổi ~58–78k tam giác vào, ~27–40k ra). Hướng còn lại, cần can thiệp lớn hơn: (1) giảm số tam giác nền xa khi camera theo xe
(LOD địa hình/đạo cụ theo khoảng cách — đổi hình ảnh nên cần duyệt), (2) giảm cập nhật nền xa (chiếu nền tĩnh vào ảnh chụp khi camera chưa đổi quá ngưỡng),
(3) chuyển tô màu sang GPU (đổi shader `depth_scene`), (4) tách luồng (cần tách trạng thái cảnh khỏi UI isolate).

## 10. Bước tiếp theo khi có máy
Hiện **không có điện thoại** nên chưa áp dụng thay đổi nào ảnh hưởng hình ảnh. Mỗi hướng dưới đây cần A/B ảnh (cùng khung, XEM ảnh) và số đo trước/sau.

Quy trình đo chuẩn cho mọi hướng (cùng một bộ kịch bản để so được với mục 6, 8, 9):
```powershell
$env:ADB="$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"; $env:ANDROID_SERIAL="<serial>"
subst X: "D:\App Cuối kì"; cd X:\flutter
.\tool\build_perf.ps1 -Build <số lớn hơn bản đang cài> -Extra XC_NOGOV=true
.\tool\perf_matrix.ps1 -Scenarios tool\scenarios\run3.txt  -Tag <nhãn>   # chạy thử màn 1/5/11
.\tool\perf_matrix.ps1 -Scenarios tool\scenarios\rain3.txt -Tag <nhãn>   # mưa/bão khi xây
.\tool\perf_matrix.ps1 -Scenarios tool\scenarios\qfix.txt  -Tag <nhãn>   # bộ 12 ca chính
bash tool/shots_quality.sh tool/screenshots/quality-fix <tiền tố> tool/scenarios/shots_q.txt   # ảnh A/B
```
So `f-project`, `build_ms`, `fps`, `cpu_pct` trong `tool/perf_matrix.csv`. Offline (không cần máy): `flutter test tool/bench_scene_test.dart`
(JIT, chỉ so tương đối giữa các biến thể trên cùng máy tính; ví dụ hiện tại: không bóng 4,3 ms; có bóng 8,0; bóng động cách khung 7,5; tắt bóng động 5,0).

| # | Hướng | Ý tưởng kỹ thuật | Lợi ích ước tính (chạy thử, Vừa) | Rủi ro hình ảnh | Cách kiểm |
|---|---|---|---|---|---|
| 1 | Chiếu nền tĩnh một lần | Gom địa hình, đạo cụ, cảnh nền (mesh `static`) thành lô; lưu đỉnh đã chiếu + màu khi camera dịch < ngưỡng (≈0,15 đơn vị) và chỉ chiếu lại phần động (xe, cầu, nước, hạt). Khi camera theo xe luôn dịch nên cần chiếu gần đúng: dịch toàn lô theo vi phân camera (affine 2D) cho tới khi vượt ngưỡng, rồi chiếu lại so le theo ô lưới | −40…−60% `f-project` (phần tĩnh ≈ 70% tam giác); Màn 5: 45→~25 ms, ~+8…12 FPS | Trung bình: sai số affine ở rìa ảnh thấy được ở phối cảnh; cần ngưỡng chặt hoặc chỉ dùng ở camera ortho | A/B ảnh khi camera đang pan; test `scene_geometry_test` + so điểm ảnh giữa chiếu đầy đủ và chiếu gần đúng (≤1 px) |
| 2 | LOD theo khoảng cách | Mesh nền/đạo cụ có bản thưa (giảm 50–75% tam giác) chọn theo khoảng cách camera và kích thước chiếu (< ~40 px); cây/đá xa thay bằng bản thấp | −20…−30% tam giác vào; ~+3…6 FPS | Trung bình–cao: nhìn thấy "nhảy" khi đổi LOD, đổi mật độ cảnh | Ảnh A/B ba khoảng cách; trễ LOD (hysteresis) ±10% |
| 3 | Tô màu trên GPU | Truyền pháp tuyến + màu gốc vào shader `depth_scene`, tính Lambert/ambient/sương mù trong fragment/vertex; CPU chỉ biến đổi + cắt + sắp xếp; bóng đọc từ texture bản đồ bóng | −60…−75% `f-project`; có thể chạm 40–60 FPS | Cao: đổi toàn bộ nhìn (bóng mềm, AO, fresnel đang tính CPU), cần dựng lại; phụ thuộc Flutter GPU | Chế độ so sánh hai đường (CPU/GPU) trên cùng khung; chỉ bật khi chênh ≤ vài mã màu |
| 4 | Tách luồng | Chạy chiếu/tô màu trong isolate phụ (mesh dữ liệu đã là `Float32List`, chuyển bằng `TransferableTypedData`); UI nhận danh sách đỉnh đã đóng gói | Chạy song song 2 khung: ~+30…60% FPS nhưng thêm 1 khung độ trễ | Thấp về hình, cao về độ phức tạp: trạng thái cảnh (hạt, camera, vật động) phải tuần tự hoá; GC | Đo độ trễ nhập liệu (kéo camera) và FPS; test `ambient`/`vehicles` |
| 5 | Tắt bóng động ở Vừa khi chạy | `movingShadowStride: 0` chỉ lúc chạy thử (giữ khi xây) | Màn 5: +~30%, Màn 11: +~50% (đo trước đây 13,0→21,5 và 7,5→15,2) | Thấy được: xe/cầu không có bóng lúc chạy | Ảnh A/B; có thể thay bằng bóng giả (vệt tối mềm dưới xe) |
| 6 | Cache bóng động cho cầu | Bóng của cầu không đổi khi chưa có dầm gãy: lưu bản đồ bóng cầu riêng, chỉ vẽ lại bóng xe | −15…−25% chi phí bóng | Thấp | So bản đồ bóng bằng nhau trước/sau |
| 7 | Mưa vào lớp nhỏ | Vẽ vệt mưa vào ảnh chụp 1/2 độ phân giải lặp lại theo `rainScale`, chỉ dịch pha | −10…−15% CPU mưa | Thấp–trung bình (mưa mềm hơn) | Ảnh mưa A/B; đo CPU mưa/bão |

Thứ tự đề xuất khi có máy: (6) → (7) → (1) cho camera ortho → (5) hoặc bóng giả → (2) → (4) → (3). Hai cái đầu rẻ và rủi ro thấp; (1) có lợi lớn nhất mà không đổi nhìn nếu giữ sai số < 1 px.
