# Kiểm thử Xưởng Cầu — quy tắc cho các session AI

Mục tiêu: **một lần đỏ phải là lỗi thật**. Nhiều session sửa mã song song nên `flutter test`
trần dễ đỏ giả (người khác đang sửa dở, tải máy cao, đồng hồ thật). Dùng `tool/check.ps1`.

## Lệnh (chạy ở thư mục `flutter/`)

| Lệnh | Chạy gì | Khi nào |
|---|---|---|
| `powershell -File tool\check.ps1` | `flutter analyze` + `-Fast` | **trước khi báo "xong"** |
| `... check.ps1 -Fast` | logic thuần: `lib/core`, `data`, `validation`, `spec_requirements`, property test | lúc đang sửa |
| `... check.ps1 -Widget` | test dựng widget/UI (vẽ 3D phần mềm) | khi sửa UI |
| `... check.ps1 -Preview` | test xuất ảnh → `build\previews` | khi cần xem ảnh |
| `... check.ps1 -Preview -UpdateDocs` | như trên nhưng ghi vào `docs\previews` | chỉ khi muốn cập nhật ảnh minh chứng |
| `... check.ps1 -Slow` | đo hiệu năng/benchmark | khi tối ưu |
| `... check.ps1 -All` | mọi thứ + analyze | chỉ khi cần (cuối đợt, trước bàn giao) |
| thêm `-Name <một phần tên file>` / `-Test <một phần tên test>` | lọc | chạy test của mình |
| thêm `-Isolated` | chép `lib/test/assets` sang `%LOCALAPPDATA%\xuong_cau_check` rồi chạy ở đó | khi người khác đang sửa mã giữa chừng |

Mỗi lần in: số qua/đỏ, thời gian, danh sách đỏ (dòng lỗi đầu + vị trí), 5 test chậm nhất. Test đỏ được chạy lại
**riêng một lần**: qua → `CHẬP CHỜN` (đừng bỏ qua: điều tra nguyên nhân hoặc báo chủ sở hữu); vẫn đỏ → `ĐỎ THẬT`.
Mã thoát 1 chỉ khi có `ĐỎ THẬT` hoặc analyze có lỗi/cảnh báo. Chi tiết: `tool/README.md`.

## Quy tắc

1. **Trước khi báo xong**: `tool\check.ps1` (analyze + Fast) xanh. Sửa UI/cảnh: thêm `-Widget -Name <file của mình>`.
   Chỉ chạy `-All` khi cần (≈ 3–5 phút, tốn CPU của mọi session khác).
2. **Test của mình chỉ phụ thuộc mã của mình.** Test cần dựng cả app (`XuongCauApp`) là test tích hợp: gắn tag
   `widget` và đừng so khớp pixel/chuỗi thuộc mã người khác. Đỏ vì file của người khác → xem bảng chủ sở hữu, nhắn họ,
   đừng sửa logic của họ.
3. **Không dùng thời gian thật.** Cấm `DateTime.now()`, `Stopwatch`, `Future.delayed`, `sleep` trong test để quyết
   định đúng/sai. Dùng `tester.pump(Duration)` (đồng hồ giả), `fakeAsync`, hoặc tiêm đồng hồ (`SfxService(clock:)`,
   `BuildCameraController.frozen` + `advance(dt)`, `BuildOverlay.debugClock` đã được `resetGlobals` nối vào đồng hồ giả).
   Mã sản phẩm mới cần thời gian thì nhận đồng hồ qua tham số (mặc định = đồng hồ thật), đừng gọi `DateTime.now()` rải rác.
4. **Không `pumpAndSettle` mới** (treo khi có hoạt cảnh lặp). Dùng `pumpFrames` / `pumpUntilFound` (`test/support/test_env.dart`)
   hoặc `pump` với số khung xác định.
5. **Ảnh preview chỉ ghi vào `previewDir()`** (`build\previews`), không bao giờ gõ cứng `docs/previews`. `-UpdateDocs` mới
   chuyển sang `docs/previews`. Test không được ghi vào `lib/`, `assets/`, `test/`.
6. **Trạng thái tĩnh**: `test/flutter_test_config.dart` gọi `resetGlobals()` trước và sau MỖI test
   (`Motion.slowdown=0.01`, `Store.defaultBackend` = bộ nhớ, `BackgroundRunner` tắt, `SceneQualitySettings`, `DayTimeSettings`
   cố định chiều, `GlbVehicleCache`, `DecorCache`, `WesternSplash`, `LevelWipe`, `BuildOverlay.debugClock`,
   `SharedPreferences` mock rỗng, `WeatherCycle.debugPinDefault = day`, `WeatherCycle.debugRandom` hạt giống 7). Test cần giá trị khác thì đặt trong `setUp` của nó. Thêm trạng thái tĩnh mới vào
   sản phẩm → thêm một dòng vào `resetGlobals()`.
7. **Gắn tầng** cho mỗi file test mới: đầu file `@Tags(['fast'])` + `library;` (hoặc `widget`/`preview`/`slow`); test lẻ dùng
   `tags: 'widget'`. File chưa gắn bị `check.ps1` cảnh báo và chỉ chạy ở `-All`. Tầng `fast` không được dựng widget hay
   ghi ảnh.
8. **Đừng "cho qua"**: kỳ vọng phải đủ chặt để một lỗi thật làm đỏ (so số/chuỗi cụ thể, không chỉ `isNotNull`). Không nuốt
   ngoại lệ bằng `while (tester.takeException() != null) {}`; dùng `expect(tester.takeException(), isNull)`.
   Tính chất bất biến (chi phí = tổng cột chi phí, lưu → mở lại y hệt) nằm ở `test/property_test.dart`.
9. **Layout theo pixel**: tăng dung sai chỉ khi biết nguyên nhân (ví dụ phông thay thế) và ghi lý do bên cạnh; không nới lỏng mù quáng.
10. Phát hiện nguồn đỏ chập chờn trong mã sản phẩm (đồng hồ thật, `Random()` không hạt giống, `notifyListeners` lúc vẽ)
    → sửa nhỏ và ghi vào `docs/testing.md` mục "Đã sửa trong mã sản phẩm" bên dưới, hoặc báo chủ sở hữu.

## Test cần điện thoại (tag `device`) — tách riêng

`integration_test/*`, `tool/run_spec_walkthrough.ps1`, `tool/persistence_check.ps1` và mọi kiểm tra bền vững trên máy thật thuộc tầng `device`
(khai báo trong `dart_test.yaml`; file mới trong `test/` cần máy thì gắn `@Tags(['device'])`). Tầng này **không nằm trong `-Fast`, `-Widget`, `-Preview`,
`-Slow` hay `-All`** (`-All` chạy với bộ lọc `!device`; `integration_test/` vốn ngoài `test/`). Chỉ chạy tay khi người dùng cắm máy; không mở
emulator/adb trong các lệnh `check.ps1`. Khi điện thoại bị rút: chỉ `flutter analyze` và `check.ps1`.

## Đỏ do sửa dở (ghi nhận, đừng sửa kỳ vọng của người khác)

| Lúc | Test | Lý do | Chủ |
|---|---|---|---|
| 22/12 tối | `core_equivalence_test` (màn 4/5/6/10/11/12) | `lib/core/geometry.dart` đổi làm tròn chi phí, golden chưa sinh lại | `logic-audit` / `core-perf` |
| đang diễn ra | `build_overlay_test`, `terrain_anchor_test`, `spec_requirements_test`, `build_gameplay_test`, `tutorial_hud_test`, `editing_test` | `gameplay` khôi phục neo cố định, đặt thanh ở giao điểm lưới (`Terrain.freeAnchoring` tắt neo tự do `t_x_y`) | `gameplay` |

Chạy lại sau khi họ báo xong; đừng chỉnh kỳ vọng thay họ.

## Hạ tầng (`test/support/test_env.dart`)

* `resetGlobals()` — đặt lại mọi trạng thái tĩnh (xem trên).
* `previewDir([sub])`, `previewPath(name, [sub])` — nơi ghi ảnh (`build/previews`, hoặc `docs/previews` khi `XC_UPDATE_DOCS=1`;
  `XC_PREVIEW_DIR` ghi đè cả hai).
* `pumpFrames(tester, frames: n)`, `pumpUntilFound(tester, finder)` — thay `pumpAndSettle`.
* `dart_test.yaml` — khai báo tag `fast`, `widget`, `preview`, `slow` và timeout (`2x`, riêng `slow` `3x`).

## Đã sửa trong mã sản phẩm (nhỏ, vì đỏ chập chờn)

* `lib/ui/views/build_overlay.dart`: thêm `BuildOverlay.debugClock` (`@visibleForTesting`). Chạm đúp đặt lại camera so hai cú chạm
  bằng `Stopwatch` thật (< 340 ms); khi vẽ phần mềm chậm/máy bận, hai cú chạm cách 90 ms "giả" thành > 340 ms thật →
  test `hai ngón thu phóng ... chạm đúp` đỏ chập chờn. `resetGlobals()` nối nó vào đồng hồ giả của widget test.
  Hành vi bản chạy thật không đổi (mặc định vẫn dùng `Stopwatch`).
* `lib/scene/weather.dart`: thêm `WeatherCycle.debugPinDefault` (`@visibleForTesting`). `AppShell` tạo `WeatherCycle()` với `Random()` không hạt giống
  và `Timer`; trong widget test, thời gian giả trôi vài giây là mưa/bão có thể bật giữa chừng ở một số lần chạy (ảnh chụp, so pixel đổi theo) →
  `màn 5: nghỉ sạch, kéo chỉ sáng mép đất đá` đỏ chập chờn. `resetGlobals()` ghim `WeatherKind.day` cho chu kỳ mặc định của app; chu kỳ test
  tự tạo với `random:`/`interval:` (weather_test) không bị ảnh hưởng. Bản chạy thật không đổi (mặc định null).

## Chủ sở hữu (file → session; nhắn họ khi đỏ vì file đó)

Theo ghi chú bàn giao trong thư mục ghi chú chung và tên test; **gần đúng**, nếu không chắc hỏi `integrator`.
Mã chung (`quarry_scene.dart`, `game_view_model.dart`, `app_shell.dart`) có nhiều chủ: ai sửa gần nhất.

| Mã nguồn | Session | Test |
|---|---|---|
| `core/solver, structure, lattice, terrain, geometry, models`, `ui/view_models/analysis_job.dart` | `core-perf` | `core_test`, `core_equivalence_test`, `physics_test`, `perf_core_benchmark_test`, `view_model_perf_test` |
| `core/editing.dart`, `ui/views/build_overlay.dart`, `build_controls.dart`, `game_view_model.dart` (xây cầu) | `gameplay` | `editing_test`, `build_gameplay_test`, `build_overlay_test`, `terrain_anchor_test` |
| `core/levels.dart`, cân bằng màn | `levels-new` | `campaign_levels_test`, `balance_test`, `level_layout_test` |
| `core/validation.dart`, yêu cầu đặc tả | `spec-compliance` | `spec_requirements_test` |
| `data/store.dart`, `data/db/*` | `sqlite-store` | `sqlite_store_test`, `store_compatibility_test`, `property_test` (phần lưu trữ) |
| `data/achievements.dart`, tiến trình/hồ sơ, `ui/views/progress_screens.dart` | `progress-meta` | `progression_test`, `progression_ui_test` |
| `data/tutorial_store.dart`, `tutorial_controller.dart`, `tutorial_overlay.dart`, `objectives_hud.dart` | `tutorial-polish` | `tutorial_hud_test` |
| `data/audio_service.dart`, `assets/music`, `assets/sfx` | `audio-western` | `audio_service_test`, `audio_mix_probe_test` |
| `scene/build_camera.dart`, `camera_motion.dart` | `cam-ortho` / `transition-camera` | `build_camera_test`, `camera_motion_test`, `camera_transition_preview_test`, `ortho_preview_test` |
| `scene/ambient_life.dart` | `ambient-life` | `ambient_life_test` |
| `scene/directional_shadows.dart`, `sky_postfx.dart` | `shadow-sky` | `directional_shadows_test`, `sky_postfx_test` |
| `scene/lighting.dart`, `weather*.dart` | `light-core` | `lighting_test`, `light_previews_test`, `weather_test` |
| `scene/scenery*.dart`, `terrain_gen.dart`, `river_map.dart`, `cloud_field.dart` | `scenery-biomes` | `scenery_data_test`, `scenery_preview_test`, `scene_geometry_test`, `cloud_field_test` |
| `scene/vehicle_*.dart`, `parts_gen.dart`, `glb_loader.dart` | `vehicles` | `vehicles_test`, `vehicle_layout_test`, `scene_layout_audit_test` |
| `scene/western_props.dart`, `western_scene.dart` | `western-props` | `props_test` |
| lửa trong cảnh | `scene-fire` | `fire_visible_test` |
| `scene/quality.dart`, `device_profile.dart`, `frame_governor.dart` | `fps-balance` / `perf-scene` | `device_quality_test`, `startup_perf_test` |
| `ui/theme/decor_cache.dart`, đo UI | `ui-perf` | `decor_cache_test`, `ui_perf_test`, `ui_perf_compare_test`, `ui_rebuild_budget_test` |
| `ui/theme/western_*`, giao diện Viễn Tây | `western-ui-theme` / `western-hud` / `hud-fix` | `western_theme_test` |
| `ui/theme/motion.dart`, `screen_transitions.dart` | `transition-screens` | `motion_pace_test`, `transitions_timing_test`, `transitions_filmstrip_test` |
| `ui/views/level_wipe.dart`, `paper_roll.dart`, `result_panel.dart` | `transition-level` | `level_transition_test` |
| `ui/views/menu_screens.dart`, bản đồ màn | `menu-ui` / `map-all` | `level_map_test` |
| ghép toàn app (`main.dart`, `app_shell.dart`) | `integrator` | `widget_test` |
| hạ tầng test (`flutter_test_config.dart`, `support/test_env.dart`, `dart_test.yaml`, `tool/check.ps1`) | session `test-reliability` (file này) | — |

## Nếu thấy đỏ

1. `tool\check.ps1 -Name <file> -Isolated` — loại trừ ảnh hưởng của người khác đang sửa mã.
2. Nhãn `CHẬP CHỜN`: ghi lại (tên test, lần xảy ra) và điều tra; thường là đồng hồ thật, `Random()` không hạt giống,
   tải máy, hoặc trạng thái tĩnh chưa đặt lại. `ĐỎ THẬT`: xem chủ sở hữu ở bảng trên.
3. File preview/`docs/previews` bị ghi đè khi chạy test thường = lỗi hạ tầng, báo lại.
