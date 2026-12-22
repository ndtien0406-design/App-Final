# Chuyển động camera trong cảnh 3D

Phạm vi: camera xây cầu / chạy thử / mở màn / kết thúc. Thời lượng lấy từ
`lib/ui/theme/motion.dart` và nhân `Motion.slowdown`.

## 1. Điểm nhảy cảnh tìm thấy (trước khi sửa)

| # | Tình huống | Trước | Vấn đề |
|---|-----------|-------|--------|
| 1 | Bấm **Chạy thử** | `runTest()` gọi `camera.snapToDefault()` | Zoom/pan của người chơi bị **ép về mặc định ngay** (nhảy), rồi mới trượt 0,8 s |
| 2 | **Về xây dựng** | Cảnh tự trượt `-dt/0.45` (0,45 s) | Quá nhanh; zoom/pan đã mất nên không về "đúng khung trước đó" |
| 3 | Trong lúc về xây dựng | Lưới/neo/ghost của lớp phủ chiếu ngay theo khung xây cuối | Lệch với hình đang chuyển động |
| 4 | **Vào màn** | Cảnh dựng thẳng ở khung xây (từ bản đồ cảnh bị gỡ nên không có gì để nội suy); `arriving` không ai truyền | Không có phân cảnh mở đầu: cửa mở là vào thẳng khung xây |
| 5 | **Preset góc / Về vị trí ban đầu** | `_viewAnim` 0,35 s (yaw/pitch) và `_resetting` 0,35 s (zoom/pan) là **hai hoạt cảnh riêng**, hai ease khác nhau; pinch/kéo không huỷ hoạt cảnh góc | Lệch pha, không đúng 550 ms |
| 6 | **Xe tới đích / cầu sập** | `cameraMode` đổi về `overview` và tâm camera hồi về giữa theo `k = 4/s` | Camera bật lại toàn cảnh đột ngột, không có "dừng khung" trước bảng kết quả |
| 7 | Chuyển 2D phẳng ↔ camera 3D | `_sideBlend`: lát cắt đất/cột nước vẽ **alpha** + dãy núi xa `far/mesa` fade `0..0.4` | Khi chuyển lâu hơn, các tấm mờ lớn như "bức tường trong suốt" hiện lâu |

## 2. Thiết kế mới

* `lib/scene/camera_motion.dart` — `CameraBlend`: tiến độ 0..1 → đích, ease,
  thời lượng theo `motionSeconds(Motion.*)` (đã nhân `slowdown`), **đảo chiều
  mượt** (vận tốc giảm về 0 trong ~0,14 s rồi mới quay đầu, vị trí không nhảy),
  `expedite()` = đi nốt nhanh gấp 4–6 lần (người chơi chạm vào, không nhảy cóc).
* `BuildCameraController` (`lib/scene/build_camera.dart`) giờ **sở hữu** trạng
  thái chuyển động (cảnh chỉ đọc giá trị mỗi khung):
  * `setRunMode(bool)`, `runBlend` (0 = khung xây, 1 = camera chạy thử), 1100 ms,
    `easeInOutSine`.
  * `armIntro({hold})`, `releaseIntro()`, `skipIntro()`, `introBlend`,
    `introProgress`: phân cảnh mở đầu 1800 ms, chỉ phát khi VÀO màn.
  * `beginFinishPush()`, `endFinishPush()`, `finishPush`, `finishFramed`,
    `onFinishFramed`: đẩy chậm vào 1200 ms.
  * `reset()/applyPreset()/setView()`: **một** tween nội suy đồng thời yaw, pitch,
    zoom, pan trong 550 ms.
  * `pinch/panBy/orbit/setView` gọi `_takeOver()`: huỷ tween góc (giữ nguyên tư
    thế hiện tại), rút ngắn phân cảnh mở đầu và việc về khung xây.
  * `isAnimating` gồm cả các hoạt cảnh này nên `QuarrySceneWidget._idleScene()`
    (qua `isInteracting`) luôn vẽ ở `runFps` khi camera đang chuyển động.
  * `frozen` + `advance(dt)` chỉ để test/filmstrip điều khiển thời gian.
* `GameViewModel`: `runTest()` **không còn** `snapToDefault()` (khung xây được giữ);
  `openLevel()` gọi `armIntro`; `releaseCameraIntro()` (cửa saloon mở thì gọi);
  `_finish()` → `beginFinishPush()`, `leaveTest()/runTest()` → `endFinishPush()`;
  `intro = false` (đóng thẻ giới thiệu) hoặc chạm vào cảnh (`pointer.selected /
  dragFrom / cursor != null`) → `skipIntro()`; `onFinishFramed` / `finishFramed`
  là tín hiệu cho bảng kết quả (không bắt buộc nghe).

## 3. Bảng thời lượng

| Chuyển động | Trước | Sau |
|-------------|-------|-----|
| Xây → chạy thử | 0,8 s (+ nhảy zoom/pan) | 1,1 s `Motion.cameraToRun`, đảo chiều được |
| Chạy thử → xây | 0,45 s | 1,1 s, về đúng khung (zoom/pan/góc) cũ |
| Vào màn | không có | 1,8 s `Motion.cameraIntro` (sau khi cửa mở), chạm là bỏ ≤ 0,3 s |
| Preset góc / reset | 0,35 s ×2 hoạt cảnh lệch pha | 0,55 s `Motion.cameraPreset`, 4 tham số cùng pha |
| Kết thúc màn | tâm hồi về giữa 0,25 s | đẩy vào 16 % trong 1,2 s `Motion.cameraFinish` |

## 4. Chỗ đã sửa trong `lib/scene/quarry_scene.dart` (nhỏ, nối với `fps-balance`)

* `_cam` luôn có controller (`_ownCam` dự phòng); `_camBusy`, `_wasCamBusy`.
* `initState`/`didUpdateWidget`: `setRunMode(widget.orbit)`; gỡ listener đúng khi đổi controller.
* `_maybeProjectAnchors` (+ callback hoãn) bỏ qua khi `_camBusy` (neo chiếu lại khi camera đã về khung xây).
* `_updateCameraAndEffects`: `tick(rawDt ≤ 0,12 s)` thay vì dt kẹp 0,05; khối `blend` lấy từ
  `runBlend` / `introBlend` thay cho `_follow[4]` tự đếm; nhánh quét tâm khi mở màn; `zoom *= 1 - 0.16·finishPush`;
  hằng số góc mở đầu (yaw −40°, pitch 24°, khoảng cách ×1,3).
* Lớp phủ dựng (ghost/marks) ẩn khi `_camBusy`.
* Hai hằng số mờ dần: `sideAlpha = 1 - smooth(0, 0.2, blend)` (trước 0.45) và
  `farFade = smooth(0.22, 0.38, runBlend)` (trước 0..0.4) để các tấm alpha lớn không treo lâu.

## 5. Filmstrip (xem bằng mắt)

`docs/previews/transitions/camera_*.png` (10 khung đều theo thời gian, lưới 5×2):
`build_to_run_l1`, `run_to_build_l5`, `intro_l11`, `preset_2d_to_3d_l1`, `finish_push_l1`.
Tạo lại: `flutter test test/camera_transition_preview_test.dart --dart-define=XC_SHOTS=true`
(từng khung đầy đủ nằm ở `tool/screenshots/camera_*_<i>.png`).

## 6. Hạn chế đã biết

* Có **một nhịp "bật"** khi chuyển từ khung phẳng (lát cắt đất + cột nước) sang địa hình 3D thật
  (và ngược lại): đây là hai cách dựng khác nhau, không nội suy được rẻ. Nhịp này nằm ngay đầu/cuối hoạt cảnh.
* Preset 2D → 3D đi qua góc rất nhỏ (~2–12°) trong khoảng 1–2 khung đầu: còn thấy thoáng dải "đáy trống dưới nước"
  (đã giảm bằng đường cong nghiêng-lên nhanh/về-2D-lướt-nhanh). Gốc rễ ở địa hình 3D ở góc thấp (xem `ortho-camera.md`).
* Người chơi kéo xoay camera chạy thử trong lúc đang trượt vẫn nhận ngay (yaw/pitch chạy thử được pha theo `runBlend`),
  không bị khoá.
