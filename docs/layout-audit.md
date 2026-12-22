# Kiểm toán bố cục dữ liệu màn (12 màn)

Kiểm tra tự động: `test/level_layout_test.dart` (mỗi màn một nhóm test). Các bất biến:

| Bất biến | Ý nghĩa |
|---|---|
| `banksAndAnchorsAreSane` | nhịp ≥ 2 ô, bờ không chồng nhau, id neo không trùng, hai neo không chồng (< 0,2 ô), neo nằm trong lưới, chênh cao hai bờ ≤ 1,5 |
| `obstaclesStayInTheGapBelowTheDeckAndOffAnchors` | khối nước/vực/đá nằm hẳn giữa hai bờ, dưới mặt cầu ≥ 0,3 ô, không chứa neo nào, nước/vực không "lơ lửng" quá xa mặt nước thấy được, hai khối đá không đè nhau |
| `vehicleStartsOnItsOwnBank` | xe xuất phát nằm sau đầu cầu, dốc dẫn hợp lệ, khối lượng/tốc độ hợp lý |
| `starCheckpointsLieOnTheDeck` | sao nằm giữa hai bờ, cách mặt cầu ≤ 0,75 ô, không nằm trong khối địa hình |
| `boatLaneIsFreeOfRocksAndPiers` | (màn có tàu) làn cách bờ ≥ 1 ô; không có đá trong ±0,9 ô quanh `boat.x`; không có trụ/neo đất dưới mặt cầu trong ±1,25 ô |
| `sceneColumnsAndRocksStayOffTheShipLane` | cùng ý trên nhưng đo bằng chính `supportColumns(SceneGrid)` và toạ độ cảnh (cột ±0,56 + nửa tàu 0,75) |
| `boatCanActuallyPassUnderAValidSpan` | khoảng thông thuyền cách mặt nước thấy được ≥ 1 ô; có thủy lực: mặt cầu nâng được ≤ 0,8 ô tới khoảng thông thuyền và khớp tách đúng làn tàu; không thủy lực: mặt cầu nằm trên đỉnh cột buồm; lời giải mẫu không va tàu |

Mặt nước thấy được trong cảnh (`SceneGrid.waterY`) không lấy từ `obstacles` mà từ neo thấp nhất: `min(-3,35, y(maxAnchorY) − 0,77)`; test đổi về toạ độ ô để so sánh.

## Vi phạm tìm thấy và đã sửa

| Màn | Vi phạm | Nguyên nhân | Sửa |
|---|---|---|---|
| 5 Đá Ngầm & Tàu Lớn | khối đá `center_rock` (x 1,8–3,7, nhô lên khỏi mặt nước) nằm đúng làn tàu `boatChallenge.x = 2,5`: tàu buồm "đi xuyên đá" ngay dưới nhịp giữa | `Level` lưu địa hình (`obstacles`) và làn tàu (`boatChallenge`) là hai danh sách độc lập, không có luật nào ràng buộc; `Geometry.validate` chỉ dùng obstacle để cấm đặt thanh, và `_blocksBoat` chỉ kiểm tra độ cao dầm, nên dữ liệu trùng vẫn qua mọi test cân bằng. Cảnh vẽ đá (`terrain_gen.dart`) và tàu (`quarry_scene.dart`) từ hai nguồn đó mà không kiểm tra va nhau. | đổi thành `reef_rock` x 3,7–4,7 (rộng 1,0), cách làn ≥ 0,3 ô và cách bờ phải 0,3 ô; nhãn "Đá ngầm nhô cao, nằm ngoài luồng tàu" |

Các màn còn lại (1–4, 6–12) đạt cả bảy bất biến; Màn 6 và 12 không có trụ nào dưới làn tàu (neo `(0,*)`, `(4,*)`, `(1,1)`, `(5,1)` đều nằm ở bờ hoặc trên mặt cầu).

## Kiểm tra lại sau khi đổi hình học (Màn 5)

- Lời giải mẫu Màn 5 (1108, ngân sách 1200, mốc 1110/1150/1200) không đổi: cáp từ `(0,1)`, `(5,1)` chạy phía trên đá, nên `balance_test`, `core_test`, `campaign_levels_test`, `physics_test` vẫn xanh.
- 3 sao vẫn khả thi (mẫu = 3 sao) và mục tiêu phụ không đổi.

## Gợi ý cho cảnh (`scenery-biomes`)

- Tàu `playShip` rộng ~±0,75 đơn vị cảnh quanh `g.x(boat.x)`; mọi vật tĩnh (cột, đá, cầu tàu, giá tàu, cần cẩu) cần cách làn đó ≥ 1,3 đơn vị cảnh trên mặt phẳng cầu (z ≈ 0). Dải trang trí ở z khác (đường ray z = −7,2; bến z = −5,8) không ảnh hưởng.
- Màn 5: đá nay ở bên phải làn (x ô 3,7–4,7).

---

# Kiểm toán bố cục phía cảnh (`lib/scene/*`)

Kiểm tra tự động: `test/scene_layout_audit_test.dart` (một test mỗi màn + 1 test tự kiểm). Nó dựng `SceneGrid`, `PropsData` (đạo cụ miền Tây, kèm vùng chiếm `taken`) và `SceneryData` (lớp cảnh quan: cây lay, thú, cần cẩu, tàu nền, hải đăng, giàn gỗ, tàu hỏa) rồi khẳng định:

| Nhóm | Khẳng định |
|---|---|
| (a)(b) tàu | làn tàu (`boatLaneX`: `g.x(boat.x)` ± nửa thân tàu 0,9 + 0,15) không cắt khối đá nào **như được vẽ** (`rockBlocks`), cột chống giữa sông, không chạm bờ trên toàn tuyến z −11,9…11,9; khoảng thông thuyền ≥ 1 đơn vị trên mặt nước; làn nằm trong nhịp; không đạo cụ/cảnh nào đứng trên làn |
| (c) trên đất liền | mọi đạo cụ/vật cảnh (z ≤ 2,2) nằm ngoài khe nước tại z của nó; thú không đi lang thang xuống nước (tầm di chuyển + 0,6 cách mép bờ); không vật cảnh nào nằm trên đường xe (|z| < 1,35) |
| (c) không đè nhau | khối cảnh vs khối cảnh (hộp chiếm chân), đạo cụ vs khối cảnh (tròn–hộp); không đạo cụ nào nằm trên đường ray (màn 11) hay sàn cầu tàu (màn 12) |
| (d) không lơ lửng/chìm | độ cao khối cảnh so với `bankHeight` ≤ 1,2 (trừ tàu nằm trên giá, `supported`) |
| (e) nhịp sạch | không vật cảnh nào nằm giữa hai bờ (trừ giàn gỗ màn 11 – `spanOk`) |

Test `auditSelfTest` dựng lại cấu hình cũ của Màn 5 (đá x 1,8–3,7 trên làn tàu x 2,5) và khẳng định kiểm tra bắt được nó.

## Nguyên nhân gốc của "đá khối + thuyền buồm trùng nhau"
Dữ liệu màn: `center_rock` (x 1,8–3,7) nằm trong làn `boatChallenge.x = 2,5` của Màn 5. Hai danh sách độc lập, cảnh vẽ cả hai mà không kiểm tra va nhau; tàu đi dọc trục z (−8,7…8,7) nên khi đến z ∈ ±1,4 nó xuyên qua khối đá (z ±1,4). `levels-new` đã sửa dữ liệu (`reef_rock`, xem trên). Phía cảnh thêm lớp bảo vệ: `rockBlocks()` (terrain_gen.dart) tự cắt khối đá theo làn tàu nếu dữ liệu sau này lại trùng.

## Vi phạm phía cảnh đã tìm thấy và sửa

| Màn | Vi phạm | Sửa |
|---|---|---|
| 2 | rắn bò lang thang xuống nước (x = 6,8, tầm 2,0) | `_buildAnimals`: vị trí đặt cách mép bờ ≥ tầm di chuyển + 0,6 |
| 11 | 5 đạo cụ (cọc, thùng, tipi…) đè lên đường ray; cối xay gió đứng ngay trên ray (z −7,9) | `SceneGrid.onBed()` chặn đạo cụ & cảnh quan trên dải ray; `windmillHub` lùi ra z −11,4 ở màn 11/12 |
| 12 | 4 đạo cụ trên sàn cầu tàu, đè lên cần cẩu và tàu trên giá; thông/cây thấp chồng lên nhau và lên tàu | `bedHalf` màn 12 = 3,1 (cả dải cần cẩu/tàu/hải đăng); khối cảnh đặt trước được đăng ký là hộp chiếm chân để thông tránh; thông đặt theo bán kính thật (`0,85 × scale`) |
| 5, 6, 10, 12 | thông chồng lên nhau/lên đạo cụ do vị trí được chọn với bán kính 0,5 trong khi tán thật tới ~1,5 | như trên |
| 11 | giàn gỗ + đoạn ray ngắn bị tính là chồng nhau | đánh dấu `spanOk` (cố ý: ray đặt trên giàn) |

Bố cục đã kiểm tra trên ảnh: `tool/screenshots/layout/` — `build2d-L*.png` (2D xây cầu, dựng offline), `run3d-L*.png` (3D, dựng offline), `dev-*` (máy thật).

## Xe / đoàn tàu đứng chờ (Màn 11 đầu máy thò ra vách)

**Nguyên nhân gốc.** Mô phỏng đặt mọi xe tại `SceneGrid.spawn` (cách neo đầu cầu một đoạn cố định, `vehicleStart`). Điểm đó
là *tâm bánh giữa* của xe, nhưng đầu máy hơi nước + tender + 2 toa dài ≈ 9.35 đơn vị cảnh
(`frontOverhang 2.8 + rearOverhang 6.55`). Màn 11 dùng `VehicleStart.near` (spawn cách mép bờ ≈ 0.8 ô) nên mũi đầu máy
nhô ≈ 2.0 đơn vị qua mép bờ, lơ lửng trên vực trước khi có cầu; các xe ngắn khác (Màn 3, 4, 6, 8, 12) cũng nhô 0.4–0.5.
Không có kiểm tra nào đo khối bao của xe so với mép bờ. Dữ liệu màn không sai (luật mô phỏng giữ nguyên).

**Sửa (chỉ phía cảnh).** `lib/scene/vehicle_park.dart`: `vehicleParkShift` = phần mũi xe vượt mép bờ + 0.2; cảnh vẽ xe lùi lại
đúng đoạn đó (đứng gọn trên bờ) và `vehicleParkBlend` đưa về vị trí mô phỏng trong 1.6 s đầu chạy thử (xe luôn ở sau vị trí
mô phỏng, nên không bao giờ nhô quá mô phỏng). Mô phỏng/vật lý không đổi. Đường ray phẳng, thấp hơn mặt bánh, được thêm dưới
đoàn tàu Màn 11 (`scenery.dart`, đoạn "The road the train runs on is a track too").

**Kiểm tự động.** `test/vehicle_layout_test.dart` (12 màn): mũi xe sau mép bờ; mặt đường dưới toàn bộ chiều dài khớp mặt
đất ở 3 vị trí z (không đất nhô lên, không hố); đoàn tàu cứng cần đường phẳng; không dốc > 0.5; không đạo cụ / vật cảnh
đặc / vùng đi lại của thú nằm trên khối bao xe. Ảnh: `tool/screenshots/vehicle-layout/` (`build2d-L*`, `build3d-L*`, `menu-L*`).
