# Ghi chú thiết kế màn chơi (`lib/core/levels.dart`)

Chiến dịch có **10 màn** (tối đa 30 sao), mở tuần tự: màn N+1 mở khi màn N đã qua (`GameViewModel.unlocked`).
Mỗi màn có 3 mốc sao theo ngân sách (`budgetStarLimits` = [ngân sách, trung bình, `thriftyCost`]) và 3 mục tiêu phụ.

## Trường mới (tùy chọn, tương thích ngược) — `Level` trong `models.dart`

| Trường | Ý nghĩa |
|---|---|
| `story` | Lời dẫn của màn (giọng miền Tây). Chưa hiển thị trong UI; `description` cũng chưa hiển thị. |
| `weather` | Mọi màn chiến dịch dùng `day`. |
| `timeOfDay` | Giờ chiếu sáng cố định của màn, từ 7 đến 16 giờ. |

Menu, màn xây, chạy thử và xem lại dùng ánh sáng ban ngày.
Việc đa xe (`convoy` nhiều phần tử) chưa được solver hỗ trợ (chỉ chạy `convoy.first`), nên màn mới không dùng "đoàn tàu nhiều toa"; khối lượng đầu máy thể hiện sức nặng của cả đoàn.

## Đường cong học (thứ tự cơ chế)

| Màn | Tên | Cơ chế mới | Xe (khối lượng) | Biome | Thời tiết / giờ |
|---|---|---|---|---|---|
| 1 | Khe Vực Hẹp | gỗ, đỡ mặt đường, dốc phóng | SUV 0.75 | daylight | day 8.0 |
| 2 | Vách Đá Lệch Tầng | giàn tam giác, bờ lệch | van 1.2 | sunset | day 15.5 |
| 3 | Cầu Treo Qua Sông | cáp từ cột neo cao | tải 1.5 | daylight | day 11.0 |
| 4 | Trụ Đảo Giữa Vực | trụ đảo, thép | cứu hỏa 1.36 | sunset | day 15.0 |
| 5 | Đá Ngầm & Tàu Lớn | gầm thoáng cho tàu | thể thao 1.2 | alpine | day 9.5 |
| 6 | Cầu Treo Qua Kênh | cáp treo giữ thoáng luồng tàu | SUV 1.5 (trễ 2.2s) | alpine | day 7.0 |
| 7 | Xe Hàng Qua Khe | xe nặng lao từ đường dẫn thấp | van 1.2 | daylight | day 13.0 |
| 8 | Tháp Cáp Giữa Sông | cầu dây văng, nhịp 9 ô | tải 1.5 | daylight | day 14.0 |
| 9 | Dốc Xuống Thung | lao dốc, va đầu cầu thấp | van 1.25 | sunset | day 16.0 |
| 10 | Xe Cứu Hỏa Qua Đèo Tuyết | cáp chịu xe rất nặng | cứu hỏa 2.3 | alpine | day 15.0 |

Mục tiêu phụ có sẵn từ trước (mỗi màn đúng 3): thời gian, ứng suất đỉnh, chỉ dùng vật liệu, nối giàn cao, làm sập.

## Chế độ xây và sức chịu tải

Hệ số chịu tải của dầm là 1,25 ở **Có gợi ý**, 1,15 ở **Tiêu chuẩn** và 1,05 ở **Khắt khe**. Các mức này dùng chung ngân sách và luật xây. Kiểm thử dựng từng thanh theo gợi ý và chạy xe trên cả 10 màn ở cả ba chế độ. Cầu mẫu qua nguyên vẹn, còn cầu chỉ có mặt đường vẫn sập.

## Màn 6 — Cầu Treo Qua Kênh

- Cầu cố định bắc qua kênh rộng 4 ô. Giăng cáp từ hai bờ để nâng đỡ mặt đường và giữ khoảng thông thuyền.
- Ngân sách 1100, mốc 3 sao 1020. Lời giải mẫu có bốn đoạn mặt đường và bốn sợi cáp, tổng chi phí 1008.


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
- Thêm `test/level_layout_test.dart`: bất biến làn tàu/trụ/đá/bờ/neo/sao cho cả 10 màn.

## Neo cố định + lưới (đảo lại quyết định neo tự do)

- Đầu thanh chỉ đặt ở giao điểm lưới 0,5 ô hoặc neo cố định (`level.anchors`); neo tự do trên địa hình (`t_x_y`) tắt bằng cờ `Terrain.freeAnchoring = false`. Neo cố định hiện thường trực (hình thoi nhỏ có viền).
- Đã kiểm cả 10 màn với neo cố định + lưới: lời giải mẫu (`presetEvidence.successful`) không dùng `t_*`, mọi đầu thanh nằm trên nút lưới/neo cố định, thắng khi mô phỏng, chi phí mỗi thanh = giá theo độ dài (`test/grid_anchor_test.dart`); `balance_test`, `campaign_levels_test`, `level_layout_test`, `scene_layout_audit_test` vẫn đạt.
- Bản nháp/lời giải đã lưu có `t_*`: khi nạp, đầu thanh được đổi sang neo cố định gần nhất (trong 1 ô), thanh không còn hợp lệ bị bỏ kèm lời nhắn; dữ liệu SQLite gốc không bị sửa.
