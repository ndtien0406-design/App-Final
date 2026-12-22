# Lưu trữ cục bộ của Xưởng Cầu

Bản Flutter dùng `sqflite` trên Android và iOS. Mỗi bản cài có một tệp `xuong_cau.db` trong thư mục cơ sở dữ liệu của ứng dụng. Test Windows dùng SQLite thật qua `sqflite_common_ffi`. Web lưu một bản chụp JSON bằng SharedPreferences.

![Sơ đồ bảng SQLite ở phiên bản 1](images/sqlite-er.png)

## Lược đồ phiên bản 2

Mỗi hàng trong bảng bên dưới liệt kê toàn bộ cột. Mốc thời gian dùng mili giây Unix. Các cờ dùng 0 và 1. Giá trị chưa từng đo hoặc chưa đạt có thể để `NULL` ở các cột kỷ lục, thời điểm hoàn thành, sao của lượt thất bại và khớp chưa từng lưu.

| Bảng | Cột và ý nghĩa |
| --- | --- |
| `meta` | `key` (PK), `value` (chuỗi). Lưu cờ đã chuyển dữ liệu cũ, ngày tạo kho và tên hồ sơ mẫu. |
| `settings` | `key` (PK), `value` (chuỗi), `updated_at`. Lưu âm thanh, âm lượng, rung, chế độ xây, đồ họa, giờ trong ngày, màn cuối, cấp đã xem và tùy chọn HUD. |
| `level_progress` | `level_id` (PK), `completed` (đã qua), `stars` (0–3), `best_cost` (chi phí thấp nhất), `best_stress` (tỷ lệ ứng suất), `attempts`, `failures`, `completed_at`, `updated_at`. |
| `play_history` | `id` (PK tự tăng), `level_id` (FK), `result` (`pass` hoặc `fail`), `cost`, `stars`, `peak_stress`, `played_at`. Giữ 1.000 lượt mới nhất theo thứ tự ghi, nạp 200 lượt gần nhất vào RAM. |
| `stats` | `counter` (PK), `value` (số nguyên). Đếm cầu đã qua, dầm đã đặt, tổng chi phí thử, số giây chơi, lượt thử, thất bại và màn tự tạo. |
| `achievements` | `id` (PK), `unlocked_at` (lúc mở), `seen` (đã xem). |
| `quests` | PK ghép `level_id` (FK), `objective_id`. `done_at` ghi mốc hoàn thành mục tiêu. Một hàng biểu thị mục tiêu đã đạt. |
| `saved_designs` | `level_id` (PK và FK), `kind` (`draft` hoặc `solution`), `beams_json` (dầm), `split_json` (khớp tách), `beam_count`, `updated_at`. Giữ bản nháp hiện hành cho mỗi màn. |
| `best_solutions` | `level_id` (PK và FK), `beams_json`, `split_json`, `beam_count`, `updated_at`. Lưu riêng cầu thắng có chi phí thấp nhất đã xác nhận. |
| `materials_used` | `material` (PK), `first_used_at`. Ghi vật liệu đã dùng ở lượt qua cầu. |
| `custom_levels` | `id` (PK), `name`, `json` (cấu hình màn), `created_at`, `updated_at`. |
| `tutorial` | `step_id` (PK), `seen`, `updated_at`. Lưu các bước và mẹo đã xem. |

Bốn FK trỏ về `level_progress.level_id` với `ON DELETE CASCADE`. Màn dựng sẵn nằm trong mã game, màn tự tạo nằm trong `custom_levels`, còn `level_progress` thống nhất khóa cho dữ liệu phát sinh từ cả hai. Lịch sử có chỉ mục theo màn và thời điểm, cùng chỉ mục theo thời điểm trên toàn bộ bảng. Thành tích có chỉ mục riêng cho huy hiệu chưa xem. Game hiện lưu tổng số giây chơi trong `stats`. Thời lượng riêng của mỗi lượt và kỷ lục thời gian chưa có nguồn dữ liệu.

## Mở, ghi và chuyển dữ liệu cũ

- `Store.open()` mở DB song song với phần khởi tạo đồ họa, nạp các bảng theo một batch, sau đó trả kho có API đọc đồng bộ.
- Setter cập nhật RAM ngay. Ghi thông thường được gộp 300 ms và chạy tuần tự trong transaction. Khi kết thúc lượt, rời màn, chuyển app vào nền hoặc gọi `close()`, Store xả hàng đợi. Khi vào nền, bản cầu đang chờ debounce của trình xây cũng được nộp trước khi xả.
- Chuyển SharedPreferences tới SQLite trong một transaction kèm cờ `legacy_prefs_migrated`. Giữ nguyên khóa cũ làm bản sao lưu. Chỉ nhập một lần. Có thể giữ tiến trình mà lịch sử theo từng lượt vẫn trống vì bản cũ chỉ có bộ đếm tổng hợp.
- Khi nâng từ v1, giữ nguyên bản cầu hiện có. Chỉ sao chép bản được đánh dấu là lời giải sang `best_solutions` nếu tổng chi phí dầm khớp với kỷ lục. Nếu hình học kỷ lục đã bị ghi đè ở v1, số tiền kỷ lục được giữ và bản cầu sẽ được ghi khi người chơi lập lại hoặc phá kỷ lục.
- Thêm một `SchemaStep` có số tiếp theo để nâng `PRAGMA user_version`. Mở bằng phiên bản app quá cũ sẽ dừng với lỗi và giữ tệp hiện có. Ghi lỗi được thử lại tối đa ba lần trong một lần xả, sau đó mẻ ghi còn trong hàng đợi.
- Transaction đã commit được khôi phục sau khi tiến trình bị dừng. Khi thử force-stop, chờ lần ghi hoàn tất trước lúc dừng app. Hệ điều hành có thể kết thúc tiến trình trong khi một thay đổi còn trong RAM hoặc đang ghi.

## Hồ sơ mẫu

Vào **Cài đặt → Hồ sơ mẫu → Nạp dữ liệu mẫu** và xác nhận. **Cậu thợ Mẫu** gồm 6 màn đã qua với nhiều mức sao, 12 lượt thử gồm 6 thắng và 6 thua, 3 bản cầu, một số mục tiêu phụ và thành tích. Bản cầu lấy từ lời giải có sẵn của game. Chi phí, ứng suất và thời điểm trong lịch sử là dữ liệu minh họa. Hồ sơ có tiến trình thật sẽ khóa nút nạp mẫu.

**Xóa dữ liệu chơi** yêu cầu xác nhận và xóa tiến trình, cầu đã lưu, lịch sử, thành tích và thống kê. Tùy chọn, màn tự tạo và trạng thái hướng dẫn được giữ lại. Chỉ dùng nút xóa với hồ sơ thử hoặc khi người chơi muốn xóa tiến trình của mình.

## Kiểm tra khôi phục

Chạy `flutter test test/sqlite_store_test.dart` ở máy phát triển. Test dùng SQLite thật, bao gồm mở lại tệp, chuyển dữ liệu cũ, nâng phiên bản, khóa ngoại, rollback, hồ sơ mẫu và xả bản nháp khi app vào nền.

Trên Android, chạy test tích hợp bằng DB riêng. Để xác minh việc dừng hẳn tiến trình, mở bản Flutter đã cài, giữ dữ liệu hiện có hoặc dùng một hồ sơ kiểm thử, đổi tùy chọn và chờ dòng `[store] flushed`. Chạy script trong [hướng dẫn kiểm thử](../tool/README.md). Kết quả gồm hai chữ ký trước/sau, startup log và ảnh màn hình sau khi mở lại. Mở Cài đặt và Bản đồ để xác nhận trực quan các giá trị đã lưu.

`StartupTrace` ghi `db-open`, `db-load`, và `db-migrate` khi có nhập dữ liệu. Các mốc `store` và `interactive` của ứng dụng dùng để so thời gian khởi động trên Xiaomi giữa các bản phát hành, với cùng thiết bị và hồ sơ. Phép đo SQLite FFI ở Windows chỉ đo phần mở kho và nạp dữ liệu.

Một lượt chạy full suite trên Windows ghi các mốc từ lúc bắt đầu mở Store như sau.

| Trường hợp | Mở DB | Nạp dữ liệu | Xong chuyển dữ liệu cũ |
| --- | ---: | ---: | ---: |
| Lần đầu với dữ liệu SharedPreferences mẫu | 35 ms | 40 ms | 66 ms |
| Mở lại cùng tệp | 3 ms | 8 ms | Không cần chuyển |
