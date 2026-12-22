# Hợp đồng ánh sáng (`lib/scene/lighting.dart`)

Ảnh minh hoạ các mốc giờ: `docs/previews/lighting-times.png` (do `test/lighting_test.dart` dựng lại).

## API

```dart
final rig = LightRig.at(timeOfDay: 17.9, weather: WeatherKind.day,
    biomeSky: SceneStyle.sky(biome), sunAzimuthOffsetDeg: 0);
camera.applyRig(rig);           // Camera3D (math3d.dart): hướng nắng, màu, bán cầu, sương, rim...
final legacy = rig.toWeatherLight();   // cho code cũ (effects, weather_effects)
final mid = LightRig.lerp(a, b, t);    // chuyển cảnh mượt (t 0..1, tự làm easing)
timeOfDay = LightRig.advance(timeOfDay, dtSeconds, dayLengthSeconds: 360);
```

`SunState{toSun (Vec3 đơn vị, TỪ cảnh TỚI nguồn sáng), color, intensity, elevationDeg}`;
`LightRig{timeOfDay, sun, sky[3] ARGB (đỉnh, giữa, chân trời), fogColor, fog,
skyAmbient, groundBounce, warmth, starAlpha, rim}` + trường thêm: `dust, rain, wind, storm, night`.
`sun` là MẶT TRỜI ban ngày, TRĂNG ban đêm (đổi tay ở độ cao −3°, cường độ về 0 đúng lúc đổi nên không giật).
Hằng mốc giờ: `LightRig.dawn 5.5, sunrise 6.2, earlyMorning 7.5, morning 10, noon 12, afternoon 15,
goldenHour 16.5, sunsetGlow 17.4, sunsetPeak 18.0, dusk 18.6, night0 21`.

## Mốc giờ
| Giờ | Cảnh |
|---|---|
| 0–4.6 | đêm, trăng xanh lạnh, sao (starAlpha 1) |
| 5.5 | bình minh hồng‑cam lạnh |
| 6.2 | mặt trời mọc, nắng cam |
| 7.5–10 | sáng sớm → sáng |
| 12 | trưa gắt, nắng cao, bóng ngắn |
| 15 → 16.5 | chiều → vàng mật |
| 17.4–18.0 | HOÀNG HÔN đỏ cam rực (warmth 1, rim 1.5, bụi chân trời, sương cam) |
| 18.6 | xanh tím (blue hour), sao bắt đầu hiện |
| 19.6+ | đêm |

Nắng thấp = nắng vàng/đỏ ấm, vùng bóng nhận ánh trời xanh (skyAmbient) → tương phản ấm‑lạnh;
mặt dưới/hướng đất nhận `groundBounce` (cát ấm).
Thời tiết: `rain` (overcast .85), `storm` (1.0) xám hoá trời, giảm nắng ~72%, thêm sương, bỏ warmth/sao.
`WeatherKind.night` = ép lighting ban đêm bất kể giờ (nhớ chuyển bằng `LightRig.lerp`).

## Renderer (`math3d.dart`)
`Camera3D.applyRig(rig)` đặt: `lx/ly/lz`, `sunR/G/B`, `directLight`, `skyR..`/`groundR..` (bán cầu),
`fogStrength/fogColor`, `wetness`, `warmth`, `dust`, `rimStrength`, `wrapLight`, `aoStrength`, `fogGlow`.
Tinh chỉnh tay: `aoBase/aoHeight` (độ cao mực nước ≈ −3.4 → AO tối dần ở chân vách), `hazeTop`.
Màu mỗi tam giác: bán cầu + Lambert wrap (mềm hơn khi nắng thấp) + AO theo độ cao + rim ngược nắng
(camera nhìn về phía mặt trời) + specular tô màu theo kim loại (`metallic`: nước/vàng đồng) + phản chiếu trời ở góc xiên.
Sương: theo khoảng cách + độ cao (bụi đọng thấp, đỉnh núi ít sương) + sáng lên về phía mặt trời.
Mọi tham số mới nằm trong chữ ký cache chiếu; không cấp phát thêm trong vòng lặp nóng.
Camera cũ không gọi `applyRig` vẫn render giống trước (mặc định = công thức cũ; rim/AO/wrap = 0).

## Session tích hợp cần nối vào `quarry_scene.dart`
1. Giữ `double timeOfDay` (state), tăng bằng `LightRig.advance` theo `_clock`; mỗi lần đổi thời tiết,
   blend `rigFrom`→`rigTo` bằng `LightRig.lerp` với `WeatherLight.transitionSeconds` (thay `WeatherLight.blend`).
   Giờ chạy chậm thì ảnh tĩnh 12 FPS vẫn dùng cache: chỉ cập nhật rig ≤ vài lần/giây (lượng tử hoá `timeOfDay` ~0.02h), vì đổi rig = vô hiệu cache chiếu.
2. Thay khối `cam..ambientTint=...` (dòng ~881) bằng `cam.applyRig(rig)`; vẫn gán `cam.lightning`.
   Thay `setSunDirection(SceneStyle.sun*)` (dòng ~272) — hướng nắng giờ đến từ rig.
3. Vẽ trời bằng `rig.sky`; sao theo `rig.starAlpha`; vầng mặt trời/trăng dùng `rig.sun.toSun` (chiếu lên màn hình) và `rig.sun.color`.
4. `directional_shadows`: đưa `rig.sun.toSun` làm hướng bóng (độ dài bóng tự theo độ cao mặt trời), tint bóng lạnh đã có sẵn nhờ skyAmbient.
5. `rig.toWeatherLight()` cho `effects.dart`/`weather_effects.dart` (rain, wind, night, storm).
6. `sunAzimuthOffsetDeg` để xoay đường đi mặt trời cho hợp góc camera (mặc định nắng trưa từ +z như cũ; hoàng hôn nằm phía −x).
7. Chưa dùng emissive: đèn đạo cụ ban đêm để đợt sau.
