# Đội xe Viễn Tây (`lib/scene/vehicle_models.dart`, `vehicle_render.dart`)

Xe giờ là mesh sinh bằng code (không còn dùng GLB Kenney mặc định). Ảnh xem trước (do `test/vehicles_test.dart` dựng lại):
`docs/previews/vehicles_fleet_a.png`, `vehicles_fleet_b.png`, `vehicles_locomotive.png`, `vehicles_locomotive_close.png`,
`vehicles_night.png`, `vehicles_smoke.png`, `vehicles_strain.png`.

## Kiểm kê: kiểu xe → mô hình → màn

`VehicleType` (lib/core) chỉ có 5 kiểu; mô hình chọn theo kiểu, và theo TÊN/khối lượng với xe tải (`VehicleLook.resolve`).

| VehicleType | Mô hình (`VehicleModelKind`) | Màn dùng | Ghi chú |
|---|---|---|---|
| sports | `roadster` xe đua mui trần 1920 | 5 | bánh nan hoa 10 nan, lốp dự phòng, ống xả |
| suv | `pickup` bán tải cũ thùng gỗ | 1, 6 | thùng gỗ chở 2 thùng phuy + hòm |
| delivery | `wagonTruck` xe thồ mui bạt (kiểu xe ngựa Conestoga có động cơ) | 2, 7, 9 | khung vòm bạt, bánh gỗ 12 nan, thùng nước, đèn lồng đuôi |
| truck | `hauler` xe tải mũi bulldog, thùng cọc | 3, 8 | thùng phuy; ống xả dựng bên cabin |
| truck, tên có "Thuốc Nổ"/"TNT" | `tntTruck` | (chưa màn nào) | hòm TNT đỏ + cờ cảnh báo |
| truck, tên có "Thuốc" | `medicineTruck` thùng bạt chữ thập đỏ + đèn lồng nóc | 12 | đèn lồng xanh sáng ban đêm |
| truck, tên "Đầu Máy"/"Hơi Nước" hoặc khối lượng ≥ 2.9 | `locomotive` 4-6-0 + tender than + toa hàng + toa sàn | 11 | toa phụ chỉ là thị giác (xem dưới) |
| firetruck | `fireEngine` xe cứu hỏa bơm hơi nước | 4, 10 | nồi hơi đồng, thang, tang vòi, chuông, đèn hiệu nháy |

Màu thân lấy từ `VehicleSpec.color` (làm cũ nhẹ bằng `agedVehiclePaint`); gỗ, sắt, đồng, bạt có màu riêng.

## Khớp mô phỏng

Mô hình dùng gốc `x = 0` ở giữa hai trục, `y = 0` là mặt đường; `kVehicleUnit = 1.75 = SceneGrid.tile`.
Chiều dài cơ sở và bán kính bánh = số trong `solver._buildVehicle` × 1.75 (test `simulation fit` khoá điều này).
Bánh nhỏ hơn (bogie, tender, toa) quay theo `spinRatio = bán kính mô phỏng / bán kính bánh` nên lăn không trượt.
Mốc mặt đường giữ nguyên như bản GLB: đáy bánh = `wy + 0.016` (hằng `kVehicleLift`).

Đầu máy: 3 bánh chủ động tại `±wheelbase/2` và `0` (bánh 1 và 3 là hai bánh mô phỏng), bogie trước 2 bánh nhỏ và
bộ phận chắn bò nhô ra trước ≈ 1.3 đơn vị so với trục trước; tender + 2 toa kéo ra sau cứng theo dốc
(chỉ thị giác, không ảnh hưởng mô phỏng, không có khớp gập). Thanh truyền/thanh nối bánh/đầu trượt tính lại mỗi khung theo góc bánh.

## API

```dart
// parts_gen.dart — chữ ký cũ vẫn chạy; tham số mới đều là named, có mặc định.
renderMotorVehicle(r, cam, vType, vx, vy + 0.042, slope, spin,
    spec: w.level.testVehicle, // BẮT BUỘC để thấy đầu máy / xe thuốc / màu xe; thiếu thì ra xe mặc định của kiểu
    night: lamp,               // 0..1 đèn pha/đèn hậu sáng (vẽ unlit), đèn lồng xe thuốc
    clock: clock,              // giây, đơn điệu; null = đồng hồ tường
    strain: vehicleStrain(maxStressUnderVehicle), // 0..1 rung/võng/kẽo kẹt (chỉ hình ảnh)
    wind: weatherWind,         // u/s, khói trôi theo gió (mặc định 0.3)
    airborne: vf?.airborne ?? false,
    beams: false,              // chóp sáng 3D mờ; mặc định tắt vì quarry_scene đã có chóp đèn 2D
    quality: null,             // null = SceneQualitySettings.current
    rig: null);                // null = VehicleRig.shared (một xe/màn)
```

* `VehicleLook.ofSpec(spec)` / `VehicleLook.resolve(type, name:, weight:)` / `VehicleLook.ofType(type)` chọn mô hình.
* `vehicleModel(kind, detail:)` trả `VehicleModel` (cache): `segments` (thân, tender, toa…), `wheelbase`, `simWheelRadius`,
  `headLamps`, `emitters`, `linkage`. Mỗi `VehicleSegment` có `paint` (tô màu xe), `body` (màu đỉnh), `chassis`
  (khung, không nhún), `decal` (kính, vạch cửa: vẽ với `depthBias`), `headLens`/`tailLens`/`beacon` (kính đèn, `emissive = 1`).
* `vehicleEmitters(look, wx, wy, slope, speed:, night:, strain:, into:)` → `VehicleEmitters` (tái dùng, không cấp phát):
  danh sách `VehicleEmitter{kind, x,y,z (thế giới), dirX,dirY, size, rate (hạt/giây), strength 0..1}`:
  `smoke` (ống khói đầu máy: 4 tiếng phụt/vòng bánh + chạy không), `steam` (xi lanh đầu máy khi xuất phát/quá tải,
  ống nồi hơi xe cứu hỏa), `exhaust`, `dust` (bánh sau), `headlight` (hướng +x theo dốc), `taillight`, `beacon`.
  `VehicleRig.shared.emitters` là bản của khung vừa vẽ (đã có `velX/velY`).
* `VehicleRig`: lò xo thân xe (nhún theo đổi dốc, tăng/giảm tốc, mặt đường gồ ghề, võng khi quá tải), ước lượng tốc độ từ góc bánh,
  và 8/16/28 hạt khói-hơi-bụi tự vẽ theo `SceneQuality` (thấp/vừa/cao). `rig.ownParticles = false` nếu scene muốn tự phát hạt
  từ `emitters`. `rig.reset()` khi chơi lại.
* `vehicleStrain(stressRatio)`: 0 dưới 75 % ứng suất, 1 ở 115 %.
* `vehicleRideHeight`: giữ nguyên `_rideHeight` của quarry_scene (không đổi).
* `GlbVehicleCache.enabled` (mặc định false): bật lại GLB Kenney cũ (phải đặt trước `preloadAll()`); mặc định tắt nên khởi động không phân tích 1.7 MB GLB.

## Cảm giác sống

* Bánh quay đúng tốc độ mô phỏng (`wheelRotation` × tỉ số bán kính); thanh truyền đầu máy đúng pha.
* Thân nhún riêng so với khung/bánh (lò xo giảm chấn), ngả theo đổi dốc và gia tốc.
* Ban đêm: kính đèn pha/đèn hậu vẽ `unlit` sáng; đèn hiệu xe cứu hỏa nháy cả ngày; đèn lồng xe thuốc sáng đêm.
* Bóng: xe là `ShadowCaster.moving`; chất lượng thấp (không có bóng bản đồ) vẽ bóng tiếp xúc mờ dưới xe.
* Quá tải (`strain`): run nhanh + lắc chậm, võng, bụi kẽo kẹt ở bánh, khói đậm hơn.

## Hiệu năng

Tam giác mỗi đoạn xe (cao/thấp): roadster 1308/964, pickup 1232/1004, xe thồ 1478/1190, hauler 1468/1292, TNT 1380/1192,
xe thuốc 1130/954, xe cứu hỏa 1508/1224, đầu máy 2254/1798 (đầu máy là cả đoàn tàu; tender ≈ 1000, mỗi toa ≈ 1000–1150).
Chất lượng thấp vẽ đầu máy + tender (2 đoạn), vừa 3 đoạn, cao đủ 4. Mesh dựng một lần, dùng chung (bánh cache theo thông số);
vòng vẽ không cấp phát ngoài lời gọi `submitMesh` của renderer.

## Đề xuất cho đợt sau (không sửa `lib/core` ở đợt này)

1. `VehicleType.locomotive` (khối lượng 3.0, chiều dài cơ sở ≈ 1.4 để bánh chủ động khớp) — hiện là truck + tên/khối lượng.
2. `VehicleType.wagon` (xe ngựa / xe bò mui bạt, tiếng vó ngựa thay tiếng động cơ) — mô hình đã có hướng đi: dùng lại `wagonTruck`
   bỏ capô, thêm đôi ngựa/bò kéo.
3. `VehicleType.jeep` (xe địa hình mở mui) cho màn 6 "Xe Địa Hình Mở Đường".
4. `VehicleSpec.cargo` (thùng phuy / TNT / thuốc) để chọn tải trọng hiển thị thay vì đoán theo tên.
5. `VehicleFrame` mang thêm toa phụ có khớp gập theo đường (hiện toa cứng theo dốc đầu máy).
