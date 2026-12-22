# Cảnh quan (scenery) — ghi chú

Phiên "scenery" thêm lớp cảnh phong phú cho 12 màn. File chính trong `lib/scene/`:

| File | Vai trò |
|---|---|
| `scenery.dart` | `SceneryData(grid, props)`: dựng 1 lần cho mỗi màn (nằm trong `SceneCacheEntry.scenery`); `render(...)` vẽ mesh tĩnh, cây lay, động vật, tàu hơi nước, lốc bụi; `paintBeam` (chùm đèn hải đăng); `dynamicGlows`/`staticGlows`. |
| `scenery_meshes.dart` | Mesh: bò/hươu/thỏ/rắn, bụi cỏ, thông, tàu buồm, cần cẩu, hải đăng, giàn gỗ đường sắt, đầu máy + toa, tín hiệu, đèn. Mesh sáng (`lit`) dùng `emissiveLevel`. |
| `scene_style.dart` | `Level.sceneBiome`: màn 11 → `railway`, màn 12 → `stormport`; các màn khác giữ `biome`. |
| `terrain_gen.dart` | Dải phẳng cho đường ray (L11, z=-7.2) / bến cảng (L12, z=-5.8) + `PropsData.taken` (vùng đã chiếm để cảnh quan tránh). |
| `western_scene.dart` | Khối "extras" theo màn 1–11 (chuồng, lều, tipi, xe ngựa, xương, trạm mỏ…). |
| `sky_postfx.dart` | Phông xa theo biome (đỉnh núi + hàng thông cho alpine/stormport, mesa cho sunset/railway, đồi cho daylight). |
| `side_view.dart` | Nước: sóng bạc đầu khi mưa/bão, vệt phản chiếu mặt trời/trăng. |
| `effects.dart` | Bụi bánh xe, bụi nước + sương khi rơi xuống sông, mảnh vỡ ván. |
| `quarry_scene.dart` | Nối `Level.weather`/`timeOfDay`, âm thanh, đèn pha, halo màu. |

## Thời tiết / giờ theo màn
- `Level.weather` là mặc định của màn; người chơi đổi giờ bằng cài đặt "Giờ trong ngày" thì chu kỳ thắng (trừ `storm`).
- Giờ: `mode.hour ?? level.timeOfDay ?? giờ theo biome`.
- `XC_WEATHER` / `XC_HOUR` (compile-time) ghim cứng để chụp ảnh.

## Âm thanh (`_driveAudio`)
- `AudioService.setAmbience(...)` chỉ gọi khi khoá lượng tử hoá (giờ, gió, lửa, thời tiết, màn) đổi; kiểm tra ≤ 1 lần / 0.3 s.
- `thunder` ở sườn lên của chớp (màn 12 chớp mỗi ~8 s, các màn khác ~19 s).
- `setFire` theo độ gần đống lửa; `sfx.whistle(kind:1)` khi tàu sắp rời ga (màn 11).

## Màn 11 — Vực Tàu Hỏa
Giàn gỗ ở hai trụ, đường ray + tà vẹt + cản cuối, đèn tín hiệu, trạm bơm nước, đầu máy hơi nước + tender + 1 toa (chu kỳ 84 s: vào ga 18 s, đỗ, rời đi, ẩn). Bắt đầu đỗ ở bờ phải để không bị thanh công cụ che.

## Màn 12 — Hẻm Bão Đêm
Bến cảng: sàn cầu tàu, cọc neo, đèn lồng, thùng/hàng, cần cẩu, tàu buồm trên giá, hải đăng có chùm sáng quay, cờ, chớp liên tục, mưa xiên, sóng dữ. Tàu thử thách đi qua kênh là tàu buồm 3 cột thật (`playShip`).

## Chất lượng (`SceneQuality`)
Cây lay: thấp 8 / vừa 20 / cao tất cả; động vật (trừ khi chất lượng Thấp + cảnh phẳng) và lốc bụi (không ở Thấp), khói tàu 6/11 cục; tất cả nằm trong ảnh tĩnh 10 FPS, chỉ mưa/lửa/khói vẽ mỗi khung.

## Ảnh kiểm tra
`tool/screenshots/scenery/prev-*.png` (preview offline: `flutter test test/scenery_preview_test.dart --dart-define=XC_SHOTS=true [--dart-define=XC_ONLY=L11]`) và `dev-*.png` (máy thật).
