# Ghi chú thiết kế màn chơi (`lib/core/levels.dart`)

Chiến dịch có **12 màn** (tối đa 36 sao), mở tuần tự: màn N+1 mở khi màn N đã qua (`GameViewModel.unlocked`).
Mỗi màn có 3 mốc sao theo ngân sách (`budgetStarLimits` = [ngân sách, trung bình, `thriftyCost`]) và 3 mục tiêu phụ.

## Trường mới (tùy chọn, tương thích ngược) — `Level` trong `models.dart`

| Trường | Ý nghĩa |
|---|---|
| `story` | Lời dẫn của màn (giọng miền Tây). Chưa hiển thị trong UI; `description` cũng chưa hiển thị. |
| `weather` | Gợi ý thời tiết: đúng tên `WeatherKind` (`day`, `night`, `rain`, `storm`). `null` = chu kỳ ngẫu nhiên như cũ. |
| `timeOfDay` | Gợi ý giờ trong ngày 0–24 (hằng mốc ở `lib/scene/lighting.dart`: sáng 7.5–10, trưa 12, vàng mật 16.5, hoàng hôn 17.4–18.6, đêm 21+). |

Session làm cảnh nên đọc `level.weather` / `level.timeOfDay` để khởi tạo `LightRig`/`WeatherCycle` khi vào màn (chưa có chỗ nào đọc).
Việc đa xe (`convoy` nhiều phần tử) chưa được solver hỗ trợ (chỉ chạy `convoy.first`), nên màn mới không dùng "đoàn tàu nhiều toa"; khối lượng đầu máy thể hiện sức nặng của cả đoàn.

## Đường cong học (thứ tự cơ chế)

| Màn | Tên | Cơ chế mới | Xe (khối lượng) | Biome | Thời tiết / giờ |
|---|---|---|---|---|---|
| 1 | Khe Vực Hẹp | gỗ, đỡ mặt đường, dốc phóng | SUV 0.75 | daylight | day 8.0 |
| 2 | Vách Đá Lệch Tầng | giàn tam giác, bờ lệch | van 1.2 | sunset | day 15.5 |
| 3 | Cầu Treo Qua Sông | cáp từ cột neo cao | tải 1.5 | daylight | day 11.0 |
| 4 | Trụ Đảo Giữa Vực | trụ đảo, thép | cứu hỏa 1.36 | sunset | day 17.0 |
| 5 | Đá Ngầm & Tàu Lớn | gầm thoáng cho tàu | thể thao 1.2 | alpine | rain 9.5 |
| 6 | Cầu Rút Thủy Lực | khớp tách + pít-tông | bán tải 1.5 (trễ 2.2s) | alpine | day 7.0 |
| 7 | Xe Hàng Qua Khe | xe nặng lao từ đường dẫn thấp | van 1.2 | daylight | day 13.0 |
| 8 | Tháp Cáp Giữa Sông | cầu dây văng, nhịp 9 ô | tải 1.5 | daylight | rain 14.0 |
| 9 | Dốc Xuống Thung | lao dốc, va đầu cầu thấp | van 1.25 | sunset | day 18.0 |
| 10 | Xe Cứu Hỏa Qua Đèo Tuyết | cáp chịu xe rất nặng | cứu hỏa 2.3 | alpine | rain 15.0 |
| 11 | **Vực Tàu Hỏa** | hai tháp neo cao + đầu máy nặng nhất, 3 nhịp | tải/đầu máy 3.0 | sunset | day 17.6 |
| 12 | **Hẻm Bão Đêm** | cầu nâng thủy lực nhịp 6 ô, tàu cột buồm cao | tải 2.2 (trễ 2.2s) | alpine | storm 22.5 |

Mục tiêu phụ có sẵn từ trước (mỗi màn đúng 3): thời gian, ứng suất đỉnh, chỉ dùng vật liệu, nối giàn cao, làm sập. Không đổi số liệu vật lý của 10 màn cũ.

## Màn 11 — Vực Tàu Hỏa

- Ý tưởng: đoàn tàu hơi nước (khối lượng 3.0, nặng nhất), hẻm rộng 10 ô, hai trụ gỗ cũ giữa hẻm. Đầu trụ nhô cao (`tower_3`, `tower_7` ở y=0) để neo cáp; chân trụ (3,3), (7,3) dùng để chống thép/gỗ.
- Bài học: tải rất nặng cần dây **gần thẳng đứng** từ điểm neo cao; chống xiên từ dưới đẩy ngang vào mặt đường (yếu khi nén), nên cả gỗ/thép từ chân trụ đều **không** thắng (test `level11HasNoCheapWoodOrSteelShortcut`).
- Vật liệu: đường, gỗ, cáp, thép. Ngân sách 2700, mốc sao 2450 / 2570 / 2700.
- Lời giải mẫu (`_kModel11`, 2554, **2 sao**, ứng suất đỉnh 0.86, ~8,1 giây): 11 sợi cáp: `tower_3` → 2,3,4,5; `tower_7` → 5,6,7,8,9; `(0,0)`→1; `(10,0)`→9 (độ cao 2).
- Thiết kế 3 sao (**2384**, ứng suất 0.88): bỏ sợi `tower_7`→9,2. Tối thiểu cục bộ: bỏ thêm bất kỳ sợi nào đều sập (tìm bằng thuật toán tham lam ngẫu nhiên 12 lần, đều ra đúng 2384).
- Mục tiêu phụ: ứng suất đỉnh ≤ 88% (mẫu 86%), chỉ dùng đường + cáp (mẫu), nối giàn cao hơn mặt cầu 1 ô (mẫu + 1 chốt gỗ `5,2→5,1`, 2634).
- Cầu rỗng (chỉ mặt đường, 1000) sập ngay khi xe vào nhịp đầu.

## Màn 12 — Hẻm Bão Đêm

- Ý tưởng: đêm bão, tàu "Bão Đêm" cột buồm cao (`minClearanceY` 2.4 so với mặt cầu y=3) vào luồng lúc ~1 giây; cầu nâng hai cánh bằng pít-tông (khớp tách tại (3,3)), hạ lại ~2 giây rồi xe tải thuốc (trễ 2.2s) mới chạy. Nhịp 6 ô (rộng hơn Màn 6 là 4 ô), xe nặng 2.2 (Màn 6: 1.5), ngân sách chặt.
- Bài học: Màn 6 mở rộng — hai chóp cáp tại (1,2) và (5,2) gắn pít-tông từ điểm neo cao (1,1)/(5,1); thêm cáp từ bờ (0,1)/(6,1) để giữ khớp giữa khi xe qua. Không dùng pít-tông thì tàu quật gãy cầu (`level12NeedsTheHydraulicLiftForTheBoat`).
- Ngân sách 2230, mốc sao 1800 / 2010 / 2230.
- Lời giải mẫu (`_kModel12Cable` + `_kModel12Hydraulic`, 2008, **2 sao**, đỉnh 0.89, ~6,9 giây).
- Thiết kế 3 sao (**1668**, đỉnh 0.98): 7 dây + 2 pít-tông (bỏ cáp tại (0,1)/(6,1) và các cáp phụ). Sát giới hạn bền nên khó; tối thiểu cục bộ.
- Mục tiêu phụ: ứng suất ≤ 80% (thiết kế 2106 trong `balance_test.dart` '12 stress'), làm sập ≥ 30% (mặt đường trơn sập 33%), qua trong 7,2 giây (mẫu 6,83).

## Cân bằng & kiểm thử

- `test/balance_test.dart`: thêm màn 11, 12 vào `_optimized` (3 sao), `margins` (ngân sách/mẫu = 1.06 và 1.11), thiết kế mục tiêu phụ.
- `test/campaign_levels_test.dart` (mới): 12 màn tuần tự, tổng 36 sao, mở khóa tuần tự (màn 11 sau màn 10, màn 12 sau màn 11), story/weather/giờ; với màn 11 và 12: mẫu thắng + đủ sao nhặt được, cầu rỗng / thiếu nửa mặt đường / vượt ngân sách / bỏ nửa dây thất bại, 3 sao khả thi nhưng không tầm thường (rẻ hơn mẫu, sát giới hạn, bỏ bất kỳ thanh nào đều hỏng), màn 12 không có pít-tông thì va tàu.
- `test/core_test.dart`: `levels.length == 12`, đường cong độ khó/vật liệu thêm hai phần tử.
- `integration_test/play_through_test.dart`: đã duyệt `Levels.all`; thêm kiểm tra đủ 12 dòng báo cáo và mỗi màn ≥ 1 sao.

## Ý tưởng cho đợt sau (cần `lib/scene/*`, chưa làm)

- Biome mới `canyon_night` (hẻm đá đỏ ban đêm, tia chớp, mưa ngang) cho Màn 12; hiện dùng `alpine` + `weather: storm`.
- Biome `railway` (đường ray, cột điện báo, khói tàu) cho Màn 11; hiện dùng `sunset`.
- Cho `convoy` nhiều toa (solver chạy đủ danh sách xe, trễ `delaySeconds`) → Màn 11 có thể thành "đoàn tàu 3 toa" thật.
- Hiển thị `story` trong màn giới thiệu (`_IntroMission` trong `menu_screens.dart`) và chọn `timeOfDay`/`weather` theo `Level`.
- Màn chọn màn: Màn 11, 12 hiện thuộc "Đèo Tuyết" (`kWorlds` lọc `id > 6`); nên tách thế giới thứ ba ("Hẻm Đá Đỏ về đêm"/"Đường Ray Hoang") khi `map-all` hoàn tất.

## Nhật ký thay đổi màn cũ (không đổi lời giải)

- Mô tả (`description`) viết lại cho rõ cơ chế mới của từng màn; thêm `story` (lời dẫn), `weather`, `timeOfDay` cho cả 10 màn.
- Tên, phụ đề, ngân sách, mốc sao, xe, địa hình, mục tiêu phụ, lời giải mẫu: **giữ nguyên** (toàn bộ test cân bằng cũ vẫn đúng).

## Kiểm toán bố cục (xem `docs/layout-audit.md`)

- Màn 5: khối đá `center_rock` (x 1,8–3,7) trùng làn tàu `boatChallenge.x = 2,5` → đổi thành `reef_rock` x 3,7–4,7 (rộng 1,0). Lời giải mẫu, ngân sách và mốc sao không đổi.
- Thêm `test/level_layout_test.dart`: bất biến làn tàu/trụ/đá/bờ/neo/sao cho cả 12 màn.
