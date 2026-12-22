# Chuyển màn lớn, bảng trượt, màn khởi động

Mọi thời lượng lấy từ `lib/ui/theme/motion.dart` (nhân `Motion.slowdown`; người chơi chọn
Chậm 1.3 / Vừa 1.0 / Nhanh 0.6 ở Cài đặt → "Nhịp chuyển cảnh", lưu `Store.motionSpeed`,
khóa `motion_speed` trong bảng settings, áp lúc khởi động trong `bootGame`).

| Hiệu ứng | Trước | Sau (nhịp Vừa) |
|---|---|---|
| Rèm menu <-> bản đồ | `AnimatedSwitcher` 360 ms, màn cũ/mới chạy CHỒNG nhau, rèm lộ ~120 ms | hạ `curtainIn` 650 + giữ `curtainHold` 120 + kéo `curtainOut` 650 = 1420 ms, tuần tự |
| Thoát màn chơi về menu/bản đồ | mờ 360 ms | cùng rèm 1420 ms (cảnh + HUD cũ giữ nguyên tới lúc rèm khép) |
| Bảng trượt vào (cài đặt, tạm dừng, vật tư, kịch bản, chỉnh màn, báo cáo) | 240 ms mờ + trượt, nền tối trượt theo bảng | `panel` 480 ms ease-out, nền tối dần cùng nhịp |
| Bảng trượt ra | 240 ms (bảng cũ mờ chồng bảng mới) | `panelOut` 340 ms ease-in, chặn chạm, đổi bảng thì bảng cũ ra hết mới vào |
| Màn khởi động (`WesternSplash`) | giữ 700 ms + mờ 450 ms | giữ `splashMin` 1800 ms + mờ `splashFade` 600 ms; biển gỗ hạ, điện tín, dây tiến độ hiện lần lượt |
| `BootSplash` -> app | thay bằng cái cắt (chớp) | mờ dần `splashFade` 600 ms (`BootHandoff`) |
| Menu chính | biển + 2 hàng, 640 ms tổng | 7 phần tử (biển, Chơi tiếp, 5 nút) trễ `stagger` 80 ms mỗi cái, mỗi cái `appearItem` 520 ms (cả cụm 1000 ms); lần mở app đầu đợi màn khởi động mờ mới bắt đầu |
| Bản đồ | 480 ms | thanh trên + tấm bản đồ trễ 80 ms, bắt đầu đúng lúc rèm kéo lên |

## Cách chạy
* `lib/ui/views/screen_transitions.dart`
  * `ScreenCurtainHost`: một AnimationController duy nhất cho cả lượt rèm; `onSwap` đúng lúc khép kín
    (cha đặt `_shown = game.screen` mới nhất). Chặn chạm (`AbsorbPointer`) suốt lượt; đổi đích giữa chừng
    thì thay màn ĐÍCH mới nhất, đổi lúc rèm đang kéo lên thì chạy thêm một lượt. Vào màn chơi (đã có cửa saloon
    `LevelWipe`) đổi ngay, không rèm.
  * `PanelHost`: giữ bảng đang hiện để chạy được hiệu ứng ra; phát tiến độ qua `PanelPhase`
    (`motion.dart`) cho `WesternScrim`: nền tối dần (một CustomPaint nghe animation, không dựng lại) và tấm bảng
    trượt/mờ/co nhẹ trong `RepaintBoundary` (không saveLayer lớn).
  * `BootHandoff`: giao ca BootSplash -> app.
* `AppShell._shown`: màn đang VẼ (trễ so với `game.screen` trong lúc rèm hạ) để cảnh 3D, lưới và HUD cũ không đổi
  chế độ lộ ra sau tấm rèm.
* `CurtainPainter` (`western_extras.dart`): thân nhung có nếp lay (2 lớp gradient lặp, 1 shader/lớp), thanh đồng +
  tua vàng lắc nhẹ, bóng đổ xuống màn bên dưới, diềm vỏ sò vàng trên đỉnh. Vài lệnh vẽ mỗi khung, nằm trong
  `RepaintBoundary` riêng; màn bên dưới không vẽ lại.

## Kiểm chứng
* `test/transitions_filmstrip_test.dart` (thời lượng thật) ghi `docs/previews/transitions/screens_*.png`
  (8 khung đều thời gian, bước 15% => 0..105%; thanh vàng dưới mỗi khung là tiến độ): `menu_to_map`,
  `map_to_menu`, `menu_to_settings`, `settings_close`, `play_to_menu`, `splash`. Bản lưới 4x2 ở `build/transitions_grid/`.
  Chữ trong ảnh là khối vuông vì font thử nghiệm (Ahem).
* `test/transitions_timing_test.dart` (thời lượng thật, `Motion.slowdown = 1.0`): số mili giây >= `Motion`,
  thứ tự màn cũ -> rèm -> màn mới, chặn chạm, đổi màn/bảng liên tiếp, splash giữ >= `splashMin`, nút hiện lần lượt,
  gỡ cây không rò Ticker.
* `test/motion_pace_test.dart`: hệ số 1.3/1.0/0.6, lưu/khôi phục qua SQLite thật, hàng Cài đặt.
* `test/flutter_test_config.dart` đặt `Motion.slowdown = 0.01` cho mọi test khác. Chú ý: gọi `bootGame()` trong
  test áp nhịp từ Store (Vừa = 1.0) nên test đó phải tự trả về 0.01 (xem `startup_perf_test.dart`).
